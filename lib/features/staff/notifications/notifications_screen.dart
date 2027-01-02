import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/staff_models.dart';
import '../../../data/repositories/staff_repository.dart';
import '../../../state/auth_controller.dart';
import '../../../state/notification_center.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';

bool isOtpNotification(AppNotification n) {
  final approvalType = str(asJson(n.raw['approval']), const ['type']);
  return approvalType == 'idle_lock_otp' || n.recordType == 'idlelockotp' || n.action == 'otp';
}

bool isCreditNotification(AppNotification n) {
  final approvalType = str(asJson(n.raw['approval']), const ['type']);
  return approvalType == 'customer_available_credit' ||
      approvalType == 'rfq_credit_approval' ||
      n.action == 'credit_change_requested' ||
      n.action == 'rfq_credit_approval_requested';
}

bool isLeadRequestNotification(AppNotification n) {
  final approvalType = str(asJson(n.raw['approval']), const ['type']);
  return approvalType == 'long_followup_escalation' || approvalType == 'lead_reactivation';
}

({String message, String? otp}) splitIdleOtpMessage(AppNotification n) {
  final rawMsg = n.message;
  if (!isOtpNotification(n)) return (message: rawMsg, otp: null);
  final approval = asJson(n.raw['approval']);
  var otp = str(approval, const ['otp']).trim();
  if (otp.isEmpty) {
    final m = RegExp(r'Unlock OTP:\s*(\d+)', caseSensitive: false).firstMatch(rawMsg);
    otp = m?.group(1) ?? '';
  }
  if (otp.isEmpty) return (message: rawMsg, otp: null);
  final cleaned = rawMsg.replaceAll(RegExp(r'\s*Unlock OTP:\s*\d+\.?', caseSensitive: false), '').trim();
  return (message: cleaned, otp: otp);
}

/// Notification centre — the deployed web page: Total / Unread / Read /
/// Pending figures, Notifications / OTP Requests / Credit Requests tabs,
/// search + Category + Status filters, Mark All Read, Clear All, per-row delete,
/// admin approvals and View Lead / RFQ.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  /// The web's Category filter.
  static const categories = {
    'lead': 'Lead',
    'customer': 'Customer',
    'rfq': 'RFQ',
    'order': 'Order',
    'dispatch': 'Dispatch',
    'vendor': 'Vendor',
    'user': 'User',
    'inventory': 'Inventory',
    'auth': 'Auth',
    'security': 'Security',
    'system': 'System',
  };

  /// Action tags (text, colour) of the web list.
  static const actions = {
    'created': ('Created', Color(0xFF16A34A)),
    'updated': ('Updated', Color(0xFF2563EB)),
    'deleted': ('Deleted', Color(0xFFDC2626)),
    'status_changed': ('Status Change', Color(0xFFEA580C)),
    'cancelled': ('Cancelled', Color(0xFFC026D3)),
    'reminder_due': ('Reminder Due', Color(0xFFFA541C)),
    'reminder': ('Reminder', Color(0xFFEA580C)),
    'otp': ('OTP', Color(0xFFD97706)),
  };

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _items = <AppNotification>[];
  final _scroll = ScrollController();
  String _tab = 'lead_requests';
  String _search = '';
  String? _category;

  /// Status filter: 'false' = Unread, 'true' = Read, null = all.
  String? _read;
  int _page = 0;
  int _totalPages = 1;
  int _total = 0;
  int _unread = 0;
  int _pendingLeadRequestCount = 0;
  int _pendingOtpCount = 0;
  int _pendingCreditCount = 0;
  bool _loading = false;
  bool _counted = false;
  Object? _error;
  String? _resolving;

  /// Bumped on every reload so a page from an older query is dropped.
  int _generation = 0;

  StaffRepository get _repo => context.read<StaffRepository>();
  bool get _filtered => _search.isNotEmpty || (_tab == 'general' && _category != null) || _read != null;
  bool get _isSuperAdmin => staffPermissions(context, listen: false).isSuperAdmin;
  bool get _canResolveCredit {
    final user = context.read<AuthController>().user;
    if (user == null) return false;
    if (_isSuperAdmin) return true;
    final role = str(user.raw, const ['roleName', 'role.name', 'role'], user.roleName);
    return role.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '').contains('admin');
  }

  List<AppNotification> get _visibleItems => switch (_tab) {
    'lead_requests' => [for (final n in _items) if (isLeadRequestNotification(n)) n],
    'otp' => [for (final n in _items) if (isOtpNotification(n)) n],
    'credit' => [for (final n in _items) if (isCreditNotification(n)) n],
    _ => [
      for (final n in _items)
        if (!isOtpNotification(n) && !isCreditNotification(n) && !isLeadRequestNotification(n)) n,
    ],
  };

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _load();
    });
    _reload();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _generation++;
    _items.clear();
    _page = 0;
    _totalPages = 1;
    _error = null;
    await Future.wait([_load(force: true), _refreshUnread(), _refreshTabCounts()]);
  }

  Future<void> _refreshTabCounts() async {
    if (!mounted) return;
    final isSuper = _isSuperAdmin;
    final canCredit = _canResolveCredit;
    try {
      final results = await Future.wait([
        _repo.notifications(page: 1, limit: 100, category: 'lead'),
        if (isSuper) _repo.notifications(page: 1, limit: 50, category: 'security'),
        if (canCredit) _repo.notifications(page: 1, limit: 100),
      ]);
      if (!mounted) return;
      var idx = 0;
      final leadItems = results[idx++].items;
      final leadCount = leadItems
          .where((n) => isLeadRequestNotification(n) && str(asJson(n.raw['approval']), const ['status']) == 'pending')
          .length;
      var otpCount = _pendingOtpCount;
      var creditCount = _pendingCreditCount;
      if (isSuper) {
        final otpItems = results[idx++].items;
        otpCount = otpItems.where((n) => isOtpNotification(n) && str(asJson(n.raw['approval']), const ['status']) == 'pending').length;
      }
      if (canCredit) {
        final creditItems = results[idx].items;
        creditCount = creditItems.where((n) => isCreditNotification(n) && str(asJson(n.raw['approval']), const ['status']) == 'pending').length;
      }
      setState(() {
        _pendingLeadRequestCount = leadCount;
        _pendingOtpCount = otpCount;
        _pendingCreditCount = creditCount;
      });
    } catch (_) {}
  }

  /// GET /notifications/unread-count — the Unread and Pending figures.
  Future<void> _refreshUnread() async {
    try {
      final n = await _repo.unreadCount();
      if (!mounted) return;
      setState(() {
        _unread = n;
        _counted = true;
      });
      context.read<NotificationCenter>().setUnread(n);
    } catch (_) {
      // The list still works without the counter.
    }
  }

  Future<void> _load({bool force = false}) async {
    if ((_loading && !force) || (!force && _page >= _totalPages)) return;
    final generation = _generation;
    setState(() => _loading = true);
    try {
      final isFullTab = _tab == 'lead_requests' || _tab == 'credit';
      final next = isFullTab ? 1 : _page + 1;
      // The web page asks for pages of 10 (and 100 for Lead Requests / Credit Requests).
      final res = await _repo.notifications(
        page: next,
        limit: isFullTab ? 100 : 10,
        search: _search,
        category: _tab == 'lead_requests'
            ? 'lead'
            : (_tab == 'otp' ? 'security' : (_tab == 'general' ? _category : null)),
        read: _read == null ? null : _read == 'true',
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _page = next;
        _totalPages = isFullTab ? 1 : (res.totalPages < 1 ? 1 : res.totalPages);
        _total = res.total;
        _items.addAll(res.items);
        if (_tab == 'lead_requests' && _search.isEmpty && _read == null) {
          _pendingLeadRequestCount = res.items
              .where((n) =>
                  isLeadRequestNotification(n) && str(asJson(n.raw['approval']), const ['status']) == 'pending')
              .length;
        }
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = e);
      if (_items.isNotEmpty) showErrorSnack(context, e);
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  void _setFilter(VoidCallback change) {
    setState(change);
    _reload();
  }

  Future<void> _markRead(int index) async {
    final n = _items[index];
    if (n.read) return;
    setState(() => _items[index] = n.markedRead());
    try {
      await _repo.markNotificationRead(n.id);
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to mark as read');
    }
    _refreshUnread();
  }

  Future<void> _markAll() async {
    try {
      final count = await _repo.markAllNotificationsRead();
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _items.length; i++) {
          _items[i] = _items[i].markedRead();
        }
      });
      showSnack(context, '$count notification(s) marked as read');
      _refreshUnread();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to mark all as read');
    }
  }

  Future<void> _clearAll() async {
    final ok = await confirmAction(
      context,
      title: 'Clear All',
      message: 'Clear all notifications? This cannot be undone.',
      confirmLabel: 'Clear All',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      final count = await _repo.clearAllNotifications();
      if (!mounted) return;
      showSnack(context, '$count notification(s) cleared');
      _reload();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to clear notifications');
    }
  }

  Future<void> _delete(int index) async {
    final n = _items[index];
    try {
      await _repo.deleteNotification(n.id);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((x) => x.id == n.id);
        _total = _total > 0 ? _total - 1 : 0;
      });
      if (!n.read) _refreshUnread();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to delete notification');
    }
  }

  Future<void> _resolveCredit(AppNotification n, String decision) async {
    setState(() => _resolving = n.id);
    try {
      final msg = await _repo.resolveNotificationCredit(n.id, decision);
      if (!mounted) return;
      showSnack(
        context,
        msg.isNotEmpty ? msg : 'Credit change request ${decision == 'accept' ? 'approved' : 'declined'}.',
      );
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, '$e'.isNotEmpty ? '$e' : 'Failed to resolve credit change request.');
    } finally {
      if (mounted) setState(() => _resolving = null);
    }
  }

  Future<void> _resolveIdleOtp(AppNotification n, String decision) async {
    final approval = asJson(n.raw['approval']);
    final userId = str(approval, const ['userId'], n.recordId);
    if (userId.isEmpty) return;
    setState(() => _resolving = n.id);
    try {
      final msg = await _repo.resolveIdleLockOtp(userId: userId, notificationId: n.id, decision: decision);
      if (!mounted) return;
      showSnack(
        context,
        msg.isNotEmpty ? msg : 'Employee unlock OTP ${decision == 'accept' ? 'accepted' : 'declined'}.',
      );
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, '$e'.isNotEmpty ? '$e' : 'Failed to resolve employee unlock OTP.');
    } finally {
      if (mounted) setState(() => _resolving = null);
    }
  }

  Future<void> _resolveLeadReactivation(AppNotification n, String decision) async {
    setState(() => _resolving = n.id);
    try {
      final msg = await _repo.resolveLeadReactivation(n.id, decision);
      if (!mounted) return;
      showSnack(
        context,
        msg.isNotEmpty
            ? msg
            : 'Lead reactivation request ${decision == 'accept' ? 'approved and lead activated' : 'declined'}.',
      );
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, '$e'.isNotEmpty ? '$e' : 'Failed to resolve lead reactivation request.');
    } finally {
      if (mounted) setState(() => _resolving = null);
    }
  }

  Future<void> _acceptLeadEscalation(AppNotification n) async {
    final approval = asJson(n.raw['approval']);
    final leadId = str(approval, const ['leadId'], n.recordId);
    if (leadId.isEmpty) {
      showSnack(context, 'Missing lead reference on notification.');
      return;
    }
    setState(() => _resolving = n.id);
    try {
      final msg = await _repo.resolveLeadConversionEscalation(
        leadId: leadId,
        decision: 'accept',
        notificationId: n.id,
      );
      if (!mounted) return;
      showSnack(context, msg.isNotEmpty ? msg : 'Lead re-allocation accepted.');
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, '$e'.isNotEmpty ? '$e' : 'Failed to resolve lead escalation.');
    } finally {
      if (mounted) setState(() => _resolving = null);
    }
  }

  Future<void> _openMakeMoreTimeModal(AppNotification n) async {
    final approval = asJson(n.raw['approval']);
    final leadId = str(approval, const ['leadId'], n.recordId);
    if (leadId.isEmpty) {
      showSnack(context, 'Missing lead reference on notification.');
      return;
    }
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MoreTimeSheet(
        notification: n,
        approval: approval,
        leadId: leadId,
        repo: _repo,
      ),
    );
    if (ok == true && mounted) _reload();
  }

  void _go(int index, String route) {
    _markRead(index);
    context.push(route);
  }

  /// Superadmin, or any role whose name contains "admin" (the web check).
  bool get _isAdmin {
    final user = context.read<AuthController>().user;
    if (user == null) return false;
    if (staffPermissions(context).isSuperAdmin) return true;
    final role = str(user.raw, const ['roleName', 'role.name', 'role'], user.roleName);
    return role.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '').contains('admin');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Scaffold(
      appBar: AppBar(
        title: const LiveTitle(Text('Notifications')),
flexibleSpace: const AppBarSkyline(),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _reload,
            icon: const Icon(Icons.refresh_rounded),
          ),
          if (_unread > 0)
            IconButton(tooltip: 'Mark All Read', onPressed: _markAll, icon: const Icon(Icons.done_all_rounded)),
          if (_total > 0)
            IconButton(
              tooltip: 'Clear All',
              onPressed: _clearAll,
              icon: Icon(Icons.delete_sweep_outlined, color: c.danger),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _header(c)),
            ..._list(c),
          ],
        ),
      ),
    );
  }

  Widget _header(PanelColors c) {
    final loading = !_counted && _items.isEmpty && _loading;
    String fig(int n) => loading ? '—' : '$n';
    final read = _total - _unread;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Stat('Total', fig(_total), Icons.notifications_none_rounded, c.action),
              const SizedBox(width: 8),
              _Stat('Unread', fig(_unread), Icons.mark_email_unread_outlined, c.action, highlight: true),
              const SizedBox(width: 8),
              _Stat('Read', fig(read < 0 ? 0 : read), Icons.check_circle_outline_rounded, c.success),
              const SizedBox(width: 8),
              _Stat('Pending', fig(_unread), Icons.schedule_rounded, c.warning),
            ],
          ),
          const SizedBox(height: 10),
          _tabStrip(c),
          const SizedBox(height: 10),
          PanelSearchField(
            hint: 'Search notifications…',
            onChanged: (v) => _setFilter(() => _search = v),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (_tab == 'general') ...[
                Expanded(
                  child: _FilterMenu(
                    icon: Icons.filter_list_rounded,
                    placeholder: 'Category',
                    value: _category,
                    options: NotificationsScreen.categories,
                    // The same icon and colour as the category's notifications.
                    look: (k) => (_categoryIcon(k), _categoryColor(k)),
                    onChanged: (v) => _setFilter(() => _category = v),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _FilterMenu(
                  icon: Icons.mark_email_read_outlined,
                  placeholder: 'Status',
                  value: _read,
                  options: const {'false': 'Unread', 'true': 'Read'},
                  // As on the Unread / Read figures above.
                  look: (k) => k == 'false'
                      ? (Icons.mark_email_unread_outlined, c.action)
                      : (Icons.check_circle_outline_rounded, c.success),
                  onChanged: (v) => _setFilter(() => _read = v),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tabStrip(PanelColors c) {
    final isSuper = staffPermissions(context).isSuperAdmin;
    final canCredit = _isAdmin;
    final tabs = <(String key, String label, IconData icon, int count, Color? idleIconColor)>[
      ('lead_requests', 'Lead Requests', Icons.group_outlined, _pendingLeadRequestCount, const Color(0xFFEA580C)),
      if (canCredit) ('credit', 'Credit Requests', Icons.monetization_on_outlined, _pendingCreditCount, const Color(0xFFEA580C)),
      if (isSuper) ('otp', 'OTP Requests', Icons.verified_user_outlined, _pendingOtpCount, const Color(0xFFEA580C)),
      ('general', 'Notifications', Icons.notifications_none_rounded, 0, null),
    ];

    Widget buildTab((String key, String label, IconData icon, int count, Color? idleIconColor) t) {
      final active = _tab == t.$1;
      const activeColor = Color(0xFFEA580C);
      final iconColor = active ? activeColor : (t.$5 ?? c.textSecondary);
      final textColor = active ? activeColor : c.textSecondary;
      return InkWell(
        onTap: () {
          if (_tab == t.$1) return;
          _setFilter(() {
            _tab = t.$1;
            if (_tab != 'general') _category = null;
          });
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 9),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? activeColor : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(t.$3, size: 17, color: iconColor),
              const SizedBox(width: 6),
              Text(
                t.$2,
                style: AppFonts.panel(
                  size: 13.5,
                  weight: active ? FontWeight.w700 : FontWeight.w600,
                  color: textColor,
                ),
              ),
              if (t.$4 > 0) ...[
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${t.$4}',
                    style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: tabs.length == 1 ? MainAxisAlignment.start : MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < tabs.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  buildTab(tabs[i]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _list(PanelColors c) {
    if (_items.isEmpty && _loading) {
      return const [SliverFillRemaining(hasScrollBody: false, child: LoadingView())];
    }
    if (_items.isEmpty && _error != null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: PanelCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Failed to load notifications',
                    style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.danger),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Could not connect to the server. Please refresh.',
                    style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: _reload, child: const Text('Retry')),
                ],
              ),
            ),
          ),
        ),
      ];
    }
    if (_items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 60),
            child: MessageView(
              icon: Icons.notifications_off_outlined,
              title: _filtered ? 'No matching notifications' : 'No notifications yet',
              message: _filtered ? 'Try clearing filters' : "You're all caught up!",
            ),
          ),
        ),
      ];
    }
    final visible = _visibleItems;
    if (_items.isNotEmpty && visible.isEmpty && !_loading) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 60),
            child: MessageView(
              icon: Icons.notifications_off_outlined,
              title: _tab == 'lead_requests'
                  ? 'No lead requests'
                  : (_tab == 'otp'
                      ? 'No OTP requests'
                      : (_tab == 'credit' ? 'No credit requests' : 'No matching notifications')),
              message: _filtered ? 'Try clearing filters' : "You're all caught up!",
            ),
          ),
        ),
      ];
    }
    final more = _page < _totalPages;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        sliver: SliverList.separated(
          itemCount: visible.length + (more ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            if (i >= visible.length) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              );
            }
            return _tile(c, visible[i]);
          },
        ),
      ),
    ];
  }

  Widget _tile(PanelColors c, AppNotification n) {
    final i = _items.indexWhere((x) => x.id == n.id);
    final raw = n.raw;
    final otpSplit = splitIdleOtpMessage(n);
    final color = _categoryColor(n.category);
    final approval = asJson(raw['approval']);
    final approvalType = str(approval, const ['type']);
    final approvalStatus = str(approval, const ['status']);
    final isCredit = approvalType == 'customer_available_credit' || approvalType == 'rfq_credit_approval';
    final isIdleOtp = approvalType == 'idle_lock_otp';
    final isEscalation = approvalType == 'long_followup_escalation';
    final isLeadReactivation = approvalType == 'lead_reactivation';
    final isLeadRequest = isEscalation || isLeadReactivation;
    final action = n.action;
    final actionTag = NotificationsScreen.actions[action];
    final by = str(raw, const ['performedBy.formatted', 'performedBy.name', 'performedBy.role']);
    final recordType = str(raw, const ['recordType']);
    final leadId = n.recordId.isNotEmpty ? n.recordId : str(approval, const ['leadId']);
    final rfqId = n.recordId.isNotEmpty ? n.recordId : str(approval, const ['rfqId']);
    final showLead = (recordType == 'Lead' || n.category == 'lead' || action == 'reminder_due' || isLeadRequest) &&
        leadId.isNotEmpty;
    final showRfq = (recordType == 'RFQ' || n.category == 'rfq') && rfqId.isNotEmpty;
    final busy = _resolving == n.id;
    // Like the web list, the row itself does nothing; only its buttons act.
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_categoryIcon(n.category), size: 19, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            n.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(
                              size: 14,
                              weight: n.read ? FontWeight.w500 : FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        if (!n.read)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(left: 6, right: 6),
                            decoration: BoxDecoration(color: c.action, shape: BoxShape.circle),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        if (n.type.isNotEmpty) Pill(n.type, color: _typeColor(n.type), dense: true),
                        if (action.isNotEmpty)
                          Pill(
                            actionTag?.$1 ?? action.toUpperCase(),
                            color: actionTag?.$2 ?? const Color(0xFF64748B),
                            dense: true,
                          ),
                        if ((isCredit || isIdleOtp || isLeadRequest) &&
                            approvalStatus.isNotEmpty &&
                            approvalStatus != 'pending')
                          Pill(
                            _approvalStatusLabel(approval, approvalStatus),
                            color: approvalStatus == 'accepted'
                                ? c.success
                                : approvalStatus == 'declined'
                                ? c.danger
                                : c.info,
                            dense: true,
                          ),
                        // The web renders the category tag in the neutral default colour.
                        if (n.category.isNotEmpty) Pill(n.category, color: const Color(0xFF64748B), dense: true),
                      ],
                    ),
                    if (otpSplit.message.isNotEmpty || otpSplit.otp != null) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (otpSplit.message.isNotEmpty)
                            Text(
                              otpSplit.message,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.35),
                            ),
                          if (otpSplit.otp != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: c.action,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Unlock OTP: ${otpSplit.otp}',
                                style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: Colors.white),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (by.isNotEmpty) ...[
                          Icon(Icons.person_outline_rounded, size: 13, color: c.textSubtle),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              'By: $by',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 11, color: c.textSubtle),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Text(
                          _ago(dateOrNull(raw, const ['timestamp', 'createdAt'])),
                          style: AppFonts.panel(size: 11, color: c.textSubtle),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 2,
              children: [
                if ((_isAdmin && isCredit || staffPermissions(context).isSuperAdmin && isIdleOtp) &&
                    approvalStatus == 'pending') ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, backgroundColor: c.action),
                    onPressed: _resolving != null
                        ? null
                        : () => isIdleOtp ? _resolveIdleOtp(n, 'accept') : _resolveCredit(n, 'accept'),
                    icon: busy
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_circle_outline_rounded, size: 16),
                    label: const Text('Accept'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: c.danger),
                    onPressed: _resolving != null
                        ? null
                        : () => isIdleOtp ? _resolveIdleOtp(n, 'decline') : _resolveCredit(n, 'decline'),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Decline'),
                  ),
                ],
                if (isLeadReactivation &&
                    staffPermissions(context).isSuperAdmin &&
                    approvalStatus == 'pending') ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, backgroundColor: c.action),
                    onPressed: _resolving != null ? null : () => _resolveLeadReactivation(n, 'accept'),
                    icon: busy
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_circle_outline_rounded, size: 16),
                    label: const Text('Approve & Activate'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: c.danger),
                    onPressed: _resolving != null ? null : () => _resolveLeadReactivation(n, 'decline'),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Decline'),
                  ),
                ],
                if (isEscalation && approvalStatus == 'pending') ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, backgroundColor: c.action),
                    onPressed: _resolving != null ? null : () => _acceptLeadEscalation(n),
                    icon: busy
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_circle_outline_rounded, size: 16),
                    label: const Text('Accept'),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: c.textPrimary,
                    ),
                    onPressed: _resolving != null ? null : () => _openMakeMoreTimeModal(n),
                    icon: const Icon(Icons.access_time_rounded, size: 16),
                    label: const Text('Make More Time'),
                  ),
                ],
                if (showLead)
                  TextButton(
                    onPressed: () => _go(
                      i,
                      isLeadRequest ? '/staff/leads/$leadId' : '/staff/leads/$leadId?tab=reminders',
                    ),
                    child: const Text('View Lead'),
                  ),
                // The web opens the Customer RFQ list, not the record.
                if (showRfq) TextButton(onPressed: () => _go(i, '/staff/rfqs'), child: const Text('View RFQ')),
                if (!n.read)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Mark as read',
                    onPressed: () => _markRead(i),
                    icon: Icon(Icons.check_rounded, size: 18, color: c.textSecondary),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Delete',
                  onPressed: () => _delete(i),
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "Just now" / "5m ago" / "3h ago" / "2d ago" (the web's timeAgo).
  static String _ago(DateTime? d) {
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  static Color _typeColor(String type) => switch (type) {
    'success' => const Color(0xFF16A34A),
    'error' => const Color(0xFFDC2626),
    'warning' => const Color(0xFFD97706),
    'info' => const Color(0xFF2563EB),
    _ => const Color(0xFF64748B),
  };

  /// Web Z5: unknown categories use the "system" style (orange).
  static Color _categoryColor(String category) => switch (category) {
    'user' => const Color(0xFF8B5CF6),
    'lead' || 'customer' || 'rfq' || 'order' || 'dispatch' || 'vendor' || 'auth' || 'security' || 'inventory' || 'reminder' =>
      AppNotification.categoryColor(category),
    _ => const Color(0xFFEA580C),
  };

  static IconData _categoryIcon(String category) =>
      category == 'user' ? Icons.person_outline_rounded : AppNotification.categoryIcon(category);

  static String _approvalStatusLabel(Map<String, dynamic> approval, String status) {
    if (status == 'extended') {
      final extraDays = numOr(approval, const ['extraDays']).toInt();
      final extraTime = str(approval, const ['extraTime']);
      if (extraDays > 0 || extraTime.isNotEmpty) {
        final t = extraTime.isNotEmpty ? ' at ${_formatClock12(extraTime)}' : '';
        return 'Extended ($extraDays day(s)$t)';
      }
      return 'Extended';
    }
    return status;
  }
}

({int hour, int minute}) _parseClock24(String raw) {
  final parts = raw.split(':');
  final hh = parts.isNotEmpty ? (int.tryParse(parts[0].trim()) ?? 0) : 0;
  final mm = parts.length > 1 ? (int.tryParse(parts[1].trim()) ?? 0) : 0;
  return (hour: hh.clamp(0, 23), minute: mm.clamp(0, 59));
}

String _formatClock24(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

String _formatClock12(String hhMm) {
  final p = _parseClock24(hhMm);
  final period = p.hour >= 12 ? 'PM' : 'AM';
  final h12 = p.hour % 12 == 0 ? 12 : p.hour % 12;
  return '${h12.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')} $period';
}

String _formatShortDateTime(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final dd = d.day.toString().padLeft(2, '0');
  final mon = months[(d.month - 1).clamp(0, 11)];
  final time12 = _formatClock12(_formatClock24(d.hour, d.minute));
  return '$dd $mon ${d.year}, $time12';
}

int getApprovalLimitMinutes(Map<String, dynamic> approval) {
  final explicit = numOr(approval, const ['makeMoreTimeMaxMinutes']).toInt();
  if (explicit > 0) return explicit;
  final totalConv = numOr(approval, const ['totalConversionMinutes']).toInt();
  if (totalConv > 0) return totalConv;
  final dRaw = numOr(approval, const ['conversionDays']).toInt();
  final d = dRaw > 0 ? dRaw : 5;
  final t = str(approval, const ['conversionTime'], '00:00');
  final parts = _parseClock24(t);
  return d * 1440 + parts.hour * 60 + parts.minute;
}

String formatApprovalLimitLabel(Map<String, dynamic> approval) {
  final maxLabel = str(approval, const ['makeMoreTimeMaxLabel']);
  if (maxLabel.isNotEmpty) return maxLabel;
  final dRaw = numOr(approval, const ['conversionDays']).toInt();
  final d = dRaw > 0 ? dRaw : 5;
  final t = str(approval, const ['conversionTime'], '00:00');
  return '$d day(s) at ${_formatClock12(t)}';
}

class _MoreTimeSheet extends StatefulWidget {
  const _MoreTimeSheet({
    required this.notification,
    required this.approval,
    required this.leadId,
    required this.repo,
  });

  final AppNotification notification;
  final Map<String, dynamic> approval;
  final String leadId;
  final StaffRepository repo;

  @override
  State<_MoreTimeSheet> createState() => _MoreTimeSheetState();
}

class _MoreTimeSheetState extends State<_MoreTimeSheet> {
  late final TextEditingController _daysCtrl;
  late TimeOfDay _time;
  bool _submitting = false;
  String? _error;

  int get _limitMins => getApprovalLimitMinutes(widget.approval);
  bool get _isExplicitCap => numOr(widget.approval, const ['makeMoreTimeMaxMinutes']).toInt() > 0;
  int get _maxDays => _limitMins ~/ 1440;
  String get _limitLabel => formatApprovalLimitLabel(widget.approval);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final initDt = _limitMins > 1440
        ? now.add(const Duration(hours: 1))
        : now.add(const Duration(minutes: 30));
    _daysCtrl = TextEditingController(text: _limitMins > 1440 ? '1' : '0');
    _time = TimeOfDay(hour: initDt.hour, minute: initDt.minute);
  }

  @override
  void dispose() {
    _daysCtrl.dispose();
    super.dispose();
  }

  int get _daysVal => (int.tryParse(_daysCtrl.text.trim()) ?? 0).clamp(0, 999);

  DateTime _targetDeadline(DateTime now) =>
      DateTime(now.year, now.month, now.day, _time.hour, _time.minute).add(Duration(days: _daysVal));

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null && mounted) {
      setState(() {
        _time = picked;
        _error = null;
      });
    }
  }

  Future<void> _submit() async {
    final now = DateTime.now();
    final target = _targetDeadline(now);
    final extraMins = target.difference(now).inMinutes;
    if (extraMins <= 0) {
      const msg = 'Selected extra days and time must be in the future.';
      setState(() => _error = msg);
      showSnack(context, msg);
      return;
    }
    final exceeds = _isExplicitCap ? extraMins > _limitMins : extraMins >= _limitMins;
    if (exceeds) {
      final msg = 'Extra time must be within the configured limit ($_limitLabel).';
      setState(() => _error = msg);
      showSnack(context, msg);
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final timeStr = _formatClock24(_time.hour, _time.minute);
      final msg = await widget.repo.resolveLeadConversionEscalation(
        leadId: widget.leadId,
        decision: 'make_more_time',
        extraDays: _daysVal,
        extraTime: timeStr,
        notificationId: widget.notification.id,
      );
      if (!mounted) return;
      showSnack(context, msg.isNotEmpty ? msg : 'Extra conversion time granted.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final err = '$e'.isNotEmpty ? '$e' : 'Failed to extend conversion time.';
      setState(() => _error = err);
      showSnack(context, err);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final now = DateTime.now();
    final target = _targetDeadline(now);
    final extraMins = target.difference(now).inMinutes;
    final tooEarly = extraMins <= 0;
    final exceeds = _isExplicitCap ? extraMins > _limitMins : extraMins >= _limitMins;
    final timeStr = _formatClock24(_time.hour, _time.minute);
    final assigneeName = str(
      widget.approval,
      const ['assigneeName', 'salesExecutiveName', 'employeeName'],
      str(widget.notification.raw, const ['performedBy.formatted', 'performedBy.name'], 'Sales Executive'),
    );
    final leadStage = str(widget.approval, const ['leadStage', 'stage'], 'Long Follow-up');

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.borderSubtle,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Make More Time — Lead Conversion Extension',
              style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.info.withValues(alpha: c.isDark ? 0.16 : 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.info.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sales Executive: $assigneeName • Stage: $leadStage',
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Maximum allowed extension: $_limitLabel',
                    style: AppFonts.panel(size: 12, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Extra Days (0 - $_maxDays)',
                        style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _daysCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (_) => setState(() => _error = null),
                        decoration: InputDecoration(
                          isDense: true,
                          suffixText: 'Days',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Time (AM / PM)',
                        style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: _submitting ? null : _pickTime,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: c.borderSubtle),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.access_time_rounded, size: 16, color: c.textSecondary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _formatClock12(timeStr),
                                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                children: [
                  TextSpan(
                    text: 'New Deadline: $_daysVal day(s) at ${_formatClock12(timeStr)} '
                        '(${_formatShortDateTime(target)})',
                  ),
                  if (tooEarly)
                    TextSpan(
                      text: ' — must be in the future',
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.danger),
                    )
                  else if (exceeds)
                    TextSpan(
                      text: ' — must not exceed $_limitLabel',
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.danger),
                    ),
                ],
              ),
            ),
            if (_error != null && _error!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_error!, style: AppFonts.panel(size: 12, color: c.danger)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: c.action),
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Grant Extra Time'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.icon, this.color, {this.highlight = false});
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Expanded(
      child: PanelCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11, color: c.textMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: AppFonts.panel(
                  size: 18,
                  weight: FontWeight.w800,
                  color: highlight ? color : c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A clearable select ("Category" / "Status") as a compact menu button.
/// Every option shows its icon; the button shows the chosen option's icon.
class _FilterMenu extends StatelessWidget {
  const _FilterMenu({
    required this.icon,
    required this.placeholder,
    required this.value,
    required this.options,
    required this.look,
    required this.onChanged,
  });
  final IconData icon;
  final String placeholder;
  final String? value;
  final Map<String, String> options;

  /// The icon and colour of an option.
  final (IconData, Color) Function(String key) look;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = value != null;
    final shown = active ? look(value!) : null;
    Widget option(IconData icon, Color color, String label, {bool selected = false}) => Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: AppFonts.panel(
              size: 14,
              weight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.action : c.textPrimary,
            ),
          ),
        ),
        if (selected) Icon(Icons.check_rounded, size: 18, color: c.action),
      ],
    );
    return PopupMenuButton<String>(
      tooltip: placeholder,
      onSelected: (v) => onChanged(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        if (active)
          PopupMenuItem(
            value: '',
            child: option(Icons.filter_alt_off_outlined, c.textMuted, 'All (clear $placeholder)'),
          ),
        for (final e in options.entries)
          PopupMenuItem(
            value: e.key,
            child: option(look(e.key).$1, look(e.key).$2, e.value, selected: e.key == value),
          ),
      ],
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? c.action.withValues(alpha: 0.08) : c.bgCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? c.action : c.border),
        ),
        child: Row(
          children: [
            Icon(shown?.$1 ?? icon, size: 16, color: shown?.$2 ?? c.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                active ? options[value] ?? value! : placeholder,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(
                  size: 13,
                  weight: FontWeight.w600,
                  color: active ? c.action : c.textSecondary,
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}
