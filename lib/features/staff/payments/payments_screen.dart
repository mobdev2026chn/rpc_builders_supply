import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../orders/order_export.dart';
import '../orders/order_models.dart';
import '../orders/order_widgets.dart';
import '../orders/orders_repository.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'order_details_sheet.dart';
import 'payment_calc.dart';
import 'payment_sheets.dart';
import 'payment_widgets.dart';

/// Everything Payment Details needs, loaded together (the queries of the live
/// page `c0e`: orders, customers, active excess payments, RFQs and — for a
/// super admin only — users).
class PaymentsData {
  PaymentsData({
    required this.orders,
    this.excess = const [],
    this.customers = const [],
    this.rfqs = const [],
    this.staffOptions = const [],
  });

  final List<Order> orders;
  final List<ExcessRecord> excess;
  final List<PayCustomer> customers;
  final List<Json> rfqs;

  /// "All Assigned Staff" choices: active, non-vendor users.
  final List<StaffOption> staffOptions;

  List<String> get staffNames => [for (final s in staffOptions) s.value];

  final Map<String, PayCustomer?> _byOrder = {};

  /// Customer behind an order's credit line (customer id, phone or name).
  PayCustomer? customerFor(Order o) => _byOrder.putIfAbsent(o.id, () => creditCustomerFor(o, customers));

  /// Customer the task / note modal records against (id, user, phone, email, name).
  PayCustomer? modalCustomer(Order o) => modalCustomerFor(o, customers);

  static Future<PaymentsData> load(OrdersRepository repo, {required bool superAdmin}) async {
    Future<T> soft<T>(Future<T> f, T fallback) async {
      try {
        return await f;
      } catch (_) {
        return fallback; // Optional data (CRM / RFQ / Users access) must not block payments.
      }
    }

    final orders = repo.orders();
    final excess = soft(repo.excessPayments(), <ExcessRecord>[]);
    final customers = soft(repo.customers(), <PayCustomer>[]);
    final rfqs = soft(repo.rfqs(), <Json>[]);
    final users = superAdmin ? soft(repo.users(), <Json>[]) : Future.value(<Json>[]);
    return PaymentsData(
      orders: await orders,
      excess: await excess,
      customers: await customers,
      rfqs: await rfqs,
      staffOptions: staffOptionsFrom(await users),
    );
  }
}

/// A customer payment task (reminder) or a pending RFQ credit approval
/// shown on the Activities tab.
class PaymentActivity {
  PaymentActivity({
    required this.id,
    required this.customer,
    required this.title,
    required this.description,
    required this.due,
    required this.dateText,
    required this.priority,
    required this.validator,
    required this.assigned,
    required this.totalOutstanding,
    required this.orderRef,
    required this.category,
    this.targetOrder,
    this.rfqId,
    this.rfqNumber = '',
  });

  final String id;
  final PayCustomer customer;
  final String title;
  final String description;
  final DateTime? due;
  final String dateText;
  final String priority;
  final String validator;
  final String assigned;
  final num totalOutstanding;
  final String orderRef;

  /// upcoming / overdue / completed
  final String category;
  final Order? targetOrder;
  final String? rfqId;
  final String rfqNumber;

  bool get isRfq => rfqId != null;

  /// `customer.name` / `customer.mobile` as the web reads them.
  String get customerName => str(customer.raw, const ['name']);
  String get customerMobile => str(customer.raw, const ['mobile']);
}

/// Builds the Activities list like the live page: one entry per customer
/// reminder (completed once the customer owes nothing, overdue once its due
/// time has passed) plus each pending RFQ credit approval. A super admin sees
/// every customer (optionally one assigned staff member's); others only the
/// customers assigned to them or to colleagues they have Other Access to.
List<PaymentActivity> buildPaymentActivities(
  PaymentsData d, {
  required bool superAdmin,
  required String userId,
  required String userName,
  required String userEmail,
  List<Json> otherAccessUsers = const [],
  String staffFilter = 'all',
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final viewer = PaymentViewer(
    superAdmin: superAdmin,
    id: userId,
    name: userName,
    email: userEmail,
    otherAccessUsers: otherAccessUsers,
  );
  final items = <PaymentActivity>[];
  for (final cust in d.customers) {
    final assigned = customerAssignee(cust);
    final lower = assigned.toLowerCase();
    if (!viewer.sees(cust)) continue;
    if (superAdmin && staffFilter != 'all' && lower != staffFilter.toLowerCase()) continue;

    final custOrders = d.orders.where((o) => activityOrderOf(o, cust)).toList();
    final outstanding = custOrders.fold<num>(0, (s, o) => s + o.payBalance);
    final pendingOrder = custOrders.where((o) => o.payBalance > 0).firstOrNull ?? custOrders.firstOrNull;

    for (final rem in asJsonList(cust.raw['reminders'])) {
      final due = jsTruthy(rem['dueDateTime'])
          ? dateOrNull(rem, const ['dueDateTime'])
          : dateOrNull(rem, const ['date']);
      final title = jsStr(rem, const ['title']);
      final desc = jsStr(rem, const ['description']);
      final specific = custOrders.where((o) {
        final n = o.payNumber;
        return n.isNotEmpty && (title.contains(n) || desc.contains(n));
      }).firstOrNull;
      final target = specific ?? pendingOrder;
      final completed = outstanding <= 0;
      final overdue = !completed && due != null && due.isBefore(at);
      items.add(
        PaymentActivity(
          id: jsStr(rem, const ['_id', 'id']),
          customer: cust,
          title: title.isEmpty ? 'Payment Follow-up' : title,
          description: desc,
          due: due,
          dateText: jsStr(rem, const ['date']),
          priority: jsStr(rem, const ['priority']).isEmpty ? 'Medium' : jsStr(rem, const ['priority']),
          validator: [
            jsStr(rem, const ['taskValidator', 'createdByName']),
            assigned,
            'Staff',
          ].firstWhere((s) => s.isNotEmpty),
          assigned: assigned.isEmpty ? 'Unassigned' : assigned,
          totalOutstanding: outstanding,
          orderRef: target?.payNumber ?? '',
          category: completed
              ? 'completed'
              : overdue
              ? 'overdue'
              : 'upcoming',
          targetOrder: target,
        ),
      );
    }

    final available = cust.availableCredit;
    final mobile = phoneDigits(str(cust.raw, const ['mobile']));
    final email = cust.email.toLowerCase().trim();
    for (final rfq in d.rfqs) {
      final rid = idOf(rfq['customerId']);
      final phone = phoneDigits(jsStr(rfq, const ['phone']));
      final rEmail = jsStr(rfq, const ['email']).toLowerCase().trim();
      final mine =
          (rid.isNotEmpty && (rid == jsStr(cust.raw, const ['_id']) || rid == jsStr(cust.raw, const ['customerId']))) ||
          (phone.isNotEmpty && phone == mobile) ||
          (rEmail.isNotEmpty && rEmail == email);
      if (!mine || rfq['creditApprovalStatus'] != 'pending') continue;
      final number = jsStr(rfq, const ['rfqNumber']);
      final amount = jsNum(jsOr(rfq, const ['totalAmount', 'subtotal']));
      final created = dateOrNull(rfq, const ['createdAt']);
      final rid2 = jsStr(rfq, const ['_id', 'id']);
      items.add(
        PaymentActivity(
          id: 'rfq-approval-$rid2',
          rfqId: rid2,
          rfqNumber: number,
          customer: cust,
          title: 'SuperAdmin Credit Approval Required (RFQ #$number)',
          description:
              'Available Credit: ${inrLocale(available)} · Total Outstanding: ${inrLocale(outstanding)}. '
              'RFQ value: ${inrLocale(amount)}. Awaiting SuperAdmin decision.',
          due: created ?? at,
          dateText: created == null ? '' : DateFormat('yyyy-MM-dd').format(created),
          priority: 'High',
          validator: jsStr(rfq, const ['creditApprovalRequest.requestedBy']).isEmpty
              ? 'Staff'
              : jsStr(rfq, const ['creditApprovalRequest.requestedBy']),
          assigned: assigned.isEmpty ? 'Unassigned' : assigned,
          totalOutstanding: outstanding,
          orderRef: 'RFQ #$number',
          category: 'upcoming',
        ),
      );
    }
  }
  return items;
}

/// Payment Details & Transactions (live page `c0e`).
class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this)..addListener(_onTab);

  PaymentsData? _data;
  Object? _error;
  bool _loading = true;

  String _query = '';
  String _payFilter = 'all';
  DateTimeRange? _range;
  String _activityCategory = 'upcoming';
  String _staffFilter = 'all';
  final _pages = <String, int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    super.dispose();
  }

  void _onTab() {
    if (!_tabs.indexIsChanging) setState(() {});
  }

  bool get _superAdmin => staffPermissions(context, listen: false).isSuperAdmin;

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await PaymentsData.load(OrdersRepository.of(context), superAdmin: _superAdmin);
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_data == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Any filter change goes back to the first page of every list.
  void _filter(VoidCallback change) => setState(() {
    change();
    _pages.clear();
  });

  // ── Derived lists ─────────────────────────────────────────────────────────

  List<Order> _inRange(PaymentsData d) => paymentOrdersInRange(d.orders, _range);
  List<Order> _active(PaymentsData d) => _inRange(d).where((o) => o.payActive).toList();
  List<Order> _completed(PaymentsData d) => _inRange(d).where((o) => o.payCompleted).toList();
  List<ExcessRecord> _excess(PaymentsData d) => filterExcessRecords(d.excess, _query, _range);

  List<PaymentActivity> _activities(PaymentsData d) {
    final user = context.read<AuthController>().user;
    final raw = user?.raw ?? const <String, dynamic>{};
    return buildPaymentActivities(
      d,
      superAdmin: _superAdmin,
      userId: jsStr(raw, const ['_id', 'id']),
      userName: jsStr(raw, const ['fullName', 'name']),
      userEmail: jsStr(raw, const ['email']),
      otherAccessUsers: asJsonList(raw['otherAccessUsers']),
      staffFilter: _staffFilter,
    );
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _openPayment(Order o) async {
    if (o.id.isEmpty) return;
    final changed = await context.push<bool>('/staff/payments/order/${o.id}');
    if (changed == true) _load();
  }

  Future<void> _taskNote(Order o, String mode) async {
    final done = await paymentTaskNoteFlow(context, order: o, customer: _data?.modalCustomer(o), mode: mode);
    if (done) _load();
  }

  Future<void> _settle(ExcessRecord r) async {
    if (await settleExcessFlow(context, r)) _load();
  }

  Future<void> _resolveRfq(PaymentActivity a, String decision) async {
    // The web's Approve / Decline buttons resolve straight away (no confirm).
    final accept = decision == 'accept';
    final done = await runAction(
      context,
      () => OrdersRepository.of(context).resolveRfqCredit(a.rfqId!, decision),
      success: 'RFQ #${a.rfqNumber} credit request was ${accept ? 'approved' : 'declined'} successfully.',
    );
    if (done) _load();
  }

  Future<void> _viewReceipt(String url) async {
    if (looksLikeImage(url)) return showImagePreview(context, url);
    await openFileUrl(context, url);
  }

  /// The Export button: a `payments_{active|completed}_YYYYMMDD_HHmmss.csv`
  /// file of the orders listed on the current tab.
  Future<void> _exportCsv(List<Order> rows) async {
    if (rows.isEmpty) {
      showSnack(context, 'No data available to export for the current filters.');
      return;
    }
    const headers = [
      'Order No',
      'Order Date',
      'Customer',
      'Phone',
      'Location',
      'Product',
      'Total Amount',
      'Paid Amount',
      'Balance Amount',
      'Payment Status',
      'Delivery Status',
    ];
    final data = [
      for (final o in rows)
        [
          o.payRef,
          o.payDate == null ? '' : DateFormat('dd MMM yyyy').format(o.payDate!),
          jsStr(o.raw, const ['customer']),
          jsStr(o.raw, const ['customerPhone']),
          jsStr(o.raw, const ['deliveryLocation']),
          jsStr(o.raw, const ['product']),
          o.payTotal,
          o.payPaid,
          o.payBalance,
          o.payStatus,
          jsStr(o.raw, const ['status']),
        ],
    ];
    final tab = _tabs.index == 0 ? 'active' : 'completed';
    try {
      final saved = await saveCsvFile(
        fileName: 'payments_${tab}_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv',
        headers: headers,
        rows: data,
      );
      if (saved && mounted) {
        showSnack(context, 'Exported ${rows.length} order${rows.length == 1 ? '' : 's'} to CSV.');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final onOrderTab = _tabs.index < 2;
    return RequireAccess(
      module: ModuleKeys.payments,
      title: 'Payment Details',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Payment Details & Transactions')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
            if (d != null && onOrderTab)
              Builder(
                builder: (context) {
                  final rows = filterPaymentOrders(_tabs.index == 0 ? _active(d) : _completed(d), _query, _payFilter);
                  return IconButton(
                    tooltip: 'Export',
                    onPressed: rows.isEmpty ? null : () => _exportCsv(rows),
                    icon: const Icon(Icons.download_rounded),
                  );
                },
              ),
          ],
          bottom: d == null
              ? null
              : TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    CountTab(
                      label: 'Active & In-Progress',
                      count: _active(d).length,
                      icon: Icons.schedule_rounded,
                    ),
                    CountTab(
                      label: 'Completed (Delivered & Paid)',
                      count: _completed(d).length,
                      icon: Icons.check_circle_outline_rounded,
                    ),
                    CountTab(label: 'Excess Amount', count: _excess(d).length, icon: Icons.savings_outlined),
                    CountTab(
                      label: 'Activities',
                      count: _activities(d).where((a) => a.category != 'completed').length,
                      icon: Icons.event_note_outlined,
                    ),
                  ],
                ),
        ),
        body: d == null
            ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
            : Column(
                children: [
                  if (_loading) const LinearProgressIndicator(minHeight: 2),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: PanelSearchField(
                            hint: 'Search order #, customer, phone…',
                            onChanged: (v) => _filter(() => _query = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        DateRangeChip(range: _range, onChanged: (r) => _filter(() => _range = r)),
                      ],
                    ),
                  ),
                  if (_range != null) _rangeBanner(_range!, _inRange(d).length),
                  Expanded(
                    child: TabBarView(
                      controller: _tabs,
                      children: [
                        _ordersTab(d, _active(d), key: 'active'),
                        _ordersTab(d, _completed(d), key: 'completed'),
                        _excessTab(d),
                        _activitiesTab(d),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// "Showing data between 01 Dec 2026 and 11 Dec 2026 · 4 orders in range".
  Widget _rangeBanner(DateTimeRange range, int count) {
    final c = context.panel;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.info.withValues(alpha: c.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.info.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.calendar_month_outlined, size: 16, color: c.info),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: 'Showing data between ${Fmt.date(range.start)} and ${Fmt.date(range.end)} · ',
                children: [
                  TextSpan(text: '$count', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: ' order${count == 1 ? '' : 's'} in range'),
                ],
              ),
              style: AppFonts.panel(size: 12.5, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(List<Widget> children) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 32),
      children: children,
    ),
  );

  /// The four KPI cards shown above every tab.
  Widget _kpis(PaymentsData d) {
    final c = context.panel;
    final k = PaymentKpis(inRange: _inRange(d), excess: _excess(d));
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: KpiTile(
                label: 'Unpaid / Pending Orders',
                value: Fmt.number(k.pendingCount),
                icon: Icons.schedule_rounded,
                color: c.warning,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: KpiTile(
                label: 'Total Balance Due',
                value: inrWhole(k.receivables),
                icon: Icons.currency_rupee_rounded,
                color: c.danger,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: KpiTile(
                label: 'Total Amount Collected',
                value: inrWhole(k.collected),
                icon: Icons.check_circle_outline_rounded,
                color: c.success,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: KpiTile(
                label: 'Active Excess Amount',
                value: inrWhole(k.activeExcess),
                icon: Icons.account_balance_wallet_outlined,
                color: const Color(0xFF7C3AED),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _pager(String key, int total) => PaymentPager(
    page: _pages[key] ?? 0,
    total: total,
    onPage: (p) => setState(() => _pages[key] = p),
  );

  Widget _ordersTab(PaymentsData d, List<Order> source, {required String key}) {
    final rows = filterPaymentOrders(source, _query, _payFilter);
    final shown = PaymentPager.slice(rows, _pages[key] ?? 0);
    return _list([
      _kpis(d),
      ChipFilterBar(
        options: const ['all', 'pending', 'partial', 'paid', 'waiting'],
        selected: _payFilter,
        labelOf: (s) => switch (s) {
          'pending' => 'Pending Only',
          'partial' => 'Partial Only',
          'paid' => 'Paid Only',
          'waiting' => 'Waiting for Approval',
          _ => 'All Payment Status',
        },
        onSelected: (v) => _filter(() => _payFilter = v),
      ),
      const SizedBox(height: 8),
      if (rows.isEmpty)
        const PaymentEmpty(icon: Icons.inbox_outlined, text: 'No data')
      else
        for (final o in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PaymentOrderCard(
              order: o,
              customer: d.customerFor(o),
              onPay: () => _openPayment(o),
              onProducts: () => showOrderDetailsSheet(context, o),
              onTask: () => _taskNote(o, 'task'),
              onNote: () => _taskNote(o, 'note'),
            ),
          ),
      _pager(key, rows.length),
    ]);
  }

  Widget _excessTab(PaymentsData d) {
    final c = context.panel;
    final rows = _excess(d);
    final page = _pages['excess'] ?? 0;
    final shown = PaymentPager.slice(rows, page);
    final offset = PaymentPager.clampPage(page, rows.length, 10) * 10;
    return _list([
      _kpis(d),
      NoticeBanner(
        color: c.success,
        icon: Icons.verified_outlined,
        title: 'Excess Amount Wallet:',
        message:
            'When customers pay more than their order balance, the surplus is stored separately here. Once a record '
            'is completed or refunded, it is automatically removed from this active list!',
      ),
      const SizedBox(height: 10),
      if (rows.isEmpty)
        const PaymentEmpty(
          icon: Icons.check_circle_outline_rounded,
          text: 'No active excess payments found. All overpayments are fully settled or refunded!',
        )
      else
        for (var i = 0; i < shown.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ExcessCard(
              record: shown[i],
              index: offset + i,
              onSettle: () => _settle(shown[i]),
              onReceipt: _viewReceipt,
            ),
          ),
      _pager('excess', rows.length),
    ]);
  }

  Widget _activitiesTab(PaymentsData d) {
    final superAdmin = _superAdmin;
    final all = _activities(d);
    final counts = {
      for (final k in const ['upcoming', 'overdue', 'completed']) k: all.where((a) => a.category == k).length,
    };
    final q = _query.toLowerCase().trim();
    final rows = all.where((a) {
      if (a.category != _activityCategory) return false;
      return q.isEmpty ||
          a.customerName.toLowerCase().contains(q) ||
          a.customerMobile.contains(q) ||
          a.title.toLowerCase().contains(q) ||
          a.orderRef.toLowerCase().contains(q) ||
          a.assigned.toLowerCase().contains(q) ||
          a.description.toLowerCase().contains(q);
    }).toList();
    final shown = PaymentPager.slice(rows, _pages['activities'] ?? 0);
    final c = context.panel;
    return _list([
      _kpis(d),
      ChipFilterBar(
        options: const ['upcoming', 'overdue', 'completed'],
        selected: _activityCategory,
        labelOf: (k) => '${Fmt.label(k)} (${counts[k]})',
        onSelected: (v) => _filter(() => _activityCategory = v),
      ),
      if (superAdmin && d.staffOptions.isNotEmpty) ...[
        const SizedBox(height: 8),
        PanelDropdown<String>(
          label: 'Filter by Assigned Staff',
          icon: Icons.person_search_outlined,
          value: _staffFilter,
          items: ['all', ...{for (final s in d.staffOptions) s.value}],
          itemLabel: (s) => s == 'all'
              ? 'All Assigned Staff'
              : d.staffOptions.firstWhere((o) => o.value == s, orElse: () => (value: s, label: s)).label,
          onChanged: (v) => _filter(() => _staffFilter = v ?? 'all'),
        ),
      ],
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          superAdmin
              ? 'Showing all customer activities. Tasks auto-complete when customer total outstanding is ₹0.'
              : 'Showing payment tasks for customers assigned to you. Tasks complete when balance is ₹0.',
          style: AppFonts.panel(size: 12, color: c.textMuted),
        ),
      ),
      if (rows.isEmpty)
        PaymentEmpty(icon: Icons.event_note_outlined, text: 'No $_activityCategory payment activities found.')
      else
        for (final a in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ActivityCard(
              activity: a,
              superAdmin: superAdmin,
              onOpen: a.targetOrder == null ? null : () => _openPayment(a.targetOrder!),
              onApprove: () => _resolveRfq(a, 'accept'),
              onDecline: () => _resolveRfq(a, 'decline'),
            ),
          ),
      _pager('activities', rows.length),
    ]);
  }
}

/// One order on the Active / Completed tabs: the web row (Order No, Customer,
/// Products, Total, Paid, Balance, Payment, Delivery, Actions) as a card.
class PaymentOrderCard extends StatelessWidget {
  const PaymentOrderCard({
    super.key,
    required this.order,
    required this.customer,
    required this.onPay,
    required this.onProducts,
    required this.onTask,
    required this.onNote,
  });

  final Order order;
  final PayCustomer? customer;
  final VoidCallback onPay;
  final VoidCallback onProducts;
  final VoidCallback onTask;
  final VoidCallback onNote;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order;
    final settled = o.paySettled;
    final credit = customer?.availableCredit;
    final (payLabel, payTone) = payStatusBadge(o.payStatus);
    final (deliveryLabel, deliveryTone) = deliveryBadge(o);
    final phone = jsStr(o.raw, const ['customerPhone']);
    final customerName = jsStr(o.raw, const ['customer']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  o.payRef,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.info),
                ),
              ),
              StatusBadge(
                label: payLabel,
                tone: payTone,
                icon: switch (payLabel) {
                  'Paid' => Icons.check_circle_outline_rounded,
                  'Pending' => Icons.cancel_outlined,
                  _ => Icons.schedule_rounded,
                },
                dense: true,
              ),
              PopupMenuButton<String>(
                tooltip: 'More actions',
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                onSelected: (v) {
                  switch (v) {
                    case 'pay':
                      onPay();
                    case 'task':
                      onTask();
                    case 'note':
                      onNote();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'pay',
                    child: Text(settled ? 'View Payment Details' : 'Record Payment / Installment'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'task', child: Text('Add Payment Task / Reminder')),
                  const PopupMenuItem(value: 'note', child: Text('Add Customer Payment Note')),
                ],
              ),
            ],
          ),
          Text(o.payDateLabel, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.person_outline_rounded, size: 16, color: c.warning),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  customerName.isEmpty ? 'Customer' : customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                ),
              ),
              if (phone.isNotEmpty)
                InkWell(
                  onTap: () => callPhone(phone),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(RpcIcons.call, size: 14, color: c.success),
                        const SizedBox(width: 3),
                        Text(phone, style: AppFonts.panel(size: 12, color: c.success)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (credit != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                credit <= 0 ? '₹0 Credit Avail' : 'Credit: ${inrLocale(credit)}',
                style: AppFonts.panel(
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: credit <= 0 ? c.danger : c.success,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: MiniStat(label: 'Total', value: inrWhole(o.payTotal)),
              ),
              Expanded(
                child: MiniStat(label: 'Paid', value: inrWhole(o.payPaid), color: c.success),
              ),
              Expanded(
                child: MiniStat(
                  label: 'Balance',
                  value: inrWhole(o.payBalance),
                  color: o.payBalance > 0 ? c.warning : c.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Delivery', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              const SizedBox(width: 6),
              StatusBadge(label: deliveryLabel, tone: deliveryTone, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onProducts,
                  icon: Icon(Icons.inventory_2_outlined, size: 16, color: c.warning),
                  label: const Text('Product Details'),
                ),
              ),
              const SizedBox(width: 8),
              settled
                  ? OutlinedButton.icon(
                      onPressed: onPay,
                      icon: const Icon(Icons.visibility_outlined, size: 18),
                      label: const Text('View'),
                    )
                  : FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: c.success),
                      onPressed: onPay,
                      icon: const Icon(Icons.currency_rupee_rounded, size: 18),
                      label: const Text('Pay'),
                    ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One active excess (overpayment) record — the web's Excess Amount row.
class ExcessCard extends StatelessWidget {
  const ExcessCard({
    super.key,
    required this.record,
    required this.index,
    required this.onSettle,
    this.onReceipt,
  });
  final ExcessRecord record;
  final int index;
  final VoidCallback onSettle;
  final ValueChanged<String>? onReceipt;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = record;
    final created = r.createdAt;
    final date = r.paymentDate.isNotEmpty ? r.paymentDate : Fmt.date(created);
    final time = r.paymentTime.isNotEmpty ? r.paymentTime : Fmt.time(created);
    final mode = jsStr(r.raw, const ['paymentMode']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${index + 1}',
                style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textMuted),
              ),
              const SizedBox(width: 8),
              StatusBadge(label: r.orderNumber.isEmpty ? 'Direct Deposit' : r.orderNumber, tone: Tone.blue, dense: true),
              const Spacer(),
              const StatusBadge(label: 'Active Excess', tone: Tone.amber, dense: true),
            ],
          ),
          const SizedBox(height: 4),
          Text('$date · $time', style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary)),
          if (r.totalOrderAmount > 0)
            Text(
              'Order: ${inrWhole(r.totalOrderAmount)}',
              style: AppFonts.panel(size: 11, color: c.textMuted),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.person_outline_rounded, size: 16, color: c.action),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  r.customerName,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                ),
              ),
              if (r.customerPhone.isNotEmpty)
                InkWell(
                  onTap: () => callPhone(r.customerPhone),
                  child: Text(r.customerPhone, style: AppFonts.panel(size: 12, color: c.success)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: MiniStat(label: 'Total Handed Over', value: inrWhole(r.amountPaid)),
              ),
              Expanded(
                child: MiniStat(label: 'Excess Amount', value: '+ ${inrWhole(excessShown(r))}', color: c.success),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              StatusBadge(label: mode.isEmpty ? 'Online' : _capitalize(mode), tone: Tone.cyan, dense: true),
              const SizedBox(width: 8),
              if (r.receipt.isNotEmpty)
                TextButton.icon(
                  onPressed: onReceipt == null ? null : () => onReceipt!(r.receipt),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('View'),
                )
              else
                Text('No Proof', style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.action),
              onPressed: onSettle,
              child: const Text('Complete / Settle'),
            ),
          ),
        ],
      ),
    );
  }

  /// CSS `text-transform: capitalize`.
  static String _capitalize(String s) => s.replaceAllMapped(RegExp(r'(^|\s)(\S)'), (m) => '${m[1]}${m[2]!.toUpperCase()}');
}

/// A payment task / RFQ credit approval on the Activities tab.
class ActivityCard extends StatelessWidget {
  const ActivityCard({
    super.key,
    required this.activity,
    required this.superAdmin,
    required this.onOpen,
    required this.onApprove,
    required this.onDecline,
  });

  final PaymentActivity activity;
  final bool superAdmin;
  final VoidCallback? onOpen;
  final VoidCallback onApprove;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = activity;
    final (catLabel, catTone, catIcon) = switch (a.category) {
      'completed' => ('Completed', Tone.emerald, Icons.check_circle_outline_rounded),
      'overdue' => ('Overdue', Tone.rose, Icons.warning_amber_rounded),
      _ => ('Upcoming', Tone.orange, Icons.schedule_rounded),
    };
    final priorityTone = switch (a.priority) {
      'High' => Tone.rose,
      'Medium' => Tone.orange,
      _ => Tone.blue,
    };
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  a.due != null ? Fmt.dateTime(a.due) : (a.dateText.isEmpty ? '—' : a.dateText),
                  style: AppFonts.panel(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: a.category == 'overdue' ? c.danger : c.textPrimary,
                  ),
                ),
              ),
              StatusBadge(label: catLabel, tone: catTone, icon: catIcon, dense: true),
              const SizedBox(width: 6),
              StatusBadge(label: a.priority, tone: priorityTone, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.person_outline_rounded, size: 16, color: c.info),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  a.customerName,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                ),
              ),
              if (a.customerMobile.isNotEmpty)
                InkWell(
                  onTap: () => callPhone(a.customerMobile),
                  child: Text(a.customerMobile, style: AppFonts.panel(size: 11.5, color: c.success)),
                ),
            ],
          ),
          if (a.orderRef.isNotEmpty)
            Text.rich(
              TextSpan(
                text: 'Order: ',
                children: [
                  TextSpan(text: a.orderRef, style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
              style: AppFonts.panel(size: 11, color: c.textMuted),
            ),
          const SizedBox(height: 8),
          Text(
            a.title,
            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
          ),
          if (a.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(a.description, style: AppFonts.panel(size: 12, color: c.textMuted)),
            ),
          const SizedBox(height: 4),
          Text(
            a.totalOutstanding > 0
                ? 'Total Outstanding: ${inrWhole(a.totalOutstanding)}'
                : 'Balance: ₹0 (Fully Settled)',
            style: AppFonts.panel(
              size: 12,
              weight: FontWeight.w700,
              color: a.totalOutstanding > 0 ? c.action : c.success,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              StatusBadge(label: a.assigned, tone: Tone.blue, dense: true),
              if (a.validator.isNotEmpty && a.validator != a.assigned) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'By: ${a.validator}',
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11, color: c.textMuted),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: _actions(context)),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final c = context.panel;
    final a = activity;
    if (a.isRfq) {
      if (!superAdmin) {
        return const StatusBadge(label: 'Pending Admin', tone: Tone.orange, icon: Icons.schedule_rounded);
      }
      return Wrap(
        spacing: 8,
        children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: c.success),
            onPressed: onApprove,
            icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
            label: const Text('Approve'),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: c.danger),
            onPressed: onDecline,
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text('Decline'),
          ),
        ],
      );
    }
    if (a.category == 'completed') {
      return Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const StatusBadge(
            label: 'Settled (₹0)',
            tone: Tone.emerald,
            icon: Icons.check_circle_outline_rounded,
          ),
          if (a.targetOrder != null)
            OutlinedButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('View'),
            ),
        ],
      );
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: c.action),
      onPressed: onOpen,
      icon: const Icon(Icons.currency_rupee_rounded, size: 18),
      label: const Text('Update Payment'),
    );
  }
}
