import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../data/models/order.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_core_widgets.dart' show CrmKpiCard, KpiGrid;
import '../crm/crm_records_widgets.dart' show showDeletedHistory;
import '../payments/payment_widgets.dart' show PaymentPager;
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_order_details.dart' show showOrderDetails;
import 'order_actions.dart';
import 'order_export.dart';
import 'order_models.dart';
import 'order_widgets.dart';
import 'orders_list_logic.dart';
import 'orders_repository.dart';

export 'order_detail_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Orders list (order-management / orders-list) — web D$e
// ═══════════════════════════════════════════════════════════════════════════

/// Tag colour of an order status (`u3` colours; unknown statuses are amber).
Tone webStatusTone(String status) => switch (webOrderStatus(status)) {
  'pending' => Tone.amber,
  'confirmed' => Tone.blue,
  'move to dispatch' => Tone.purple,
  'dispatched' => Tone.cyan,
  'out for delivery' => Tone.indigo,
  'delivered' => Tone.emerald,
  'cancelled' => Tone.rose,
  _ => Tone.amber,
};

/// Label of an order status (`u3` labels, else the raw status or "Pending").
String webStatusLabel(String status) {
  final s = webOrderStatus(status);
  return webStatusLabels[s] ?? (status.isEmpty ? 'Pending' : status);
}

/// Order Management list (web D$e): role scope, Active / History tabs, search,
/// From–To date, the three amount KPIs, export, deleted history and the row
/// status select / actions.
class StaffOrdersScreen extends StatefulWidget {
  const StaffOrdersScreen({super.key});

  @override
  State<StaffOrdersScreen> createState() => _StaffOrdersScreenState();
}

class _StaffOrdersScreenState extends State<StaffOrdersScreen> {
  List<Order>? _orders;
  List<Json> _vendors = const [];
  Object? _error;
  bool _loading = true;
  String _query = '';
  int _searchKey = 0;
  String _tab = 'active';
  String _history = 'all';
  DateTimeRange? _range;
  int _page = 0;

  /// Staff vendor ratings by order key ("Vendor Rated (N★)").
  Map<String, num> _rated = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final repo = OrdersRepository.of(context);
    try {
      final list = await repo.orders();
      // Vendors drive the vendor scope and the Rate Vendor menu; a failure must not block the list.
      final vendors = await repo.vendorsForSelection().catchError((_) => <VendorOption>[]);
      if (!mounted) return;
      setState(() {
        _orders = list;
        _vendors = vendors.map((v) => v.raw).toList();
        _rated = VendorOption.staffRatingsByOrder(vendors);
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_orders != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Export as Excel (.xlsx) / CSV (.csv) of the rows of the tab, named
  /// `RPC_Active_Orders_YYYY-MM-DD` or `RPC_Order_History_{all|delivered|cancelled}_YYYY-MM-DD`.
  Future<void> _export(List<ListOrder> rows, {required bool csv}) async {
    final data = [for (final o in rows) o.exportRow];
    final base = 'RPC_${_tab == 'active' ? 'Active_Orders' : 'Order_History_$_history'}';
    try {
      final saved = csv
          ? await saveCsvFile(
              fileName: '${base}_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv',
              headers: webOrderExportHeaders,
              rows: data,
            )
          : await exportXlsx(fileBase: base, headers: webOrderExportHeaders, rows: data, sheetName: 'Data');
      if (saved && mounted) showSnack(context, 'Orders exported as ${csv ? 'CSV' : 'Excel'} successfully!');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _changeStatus(Order o, String target, OrdersListViewer viewer) async {
    if (await changeOrderStatus(context, o, target, viewer)) _load();
  }

  Future<void> _rate(Order o) async {
    if (await rateOrderVendor(context, o)) _load();
  }

  void _reset() {
    setState(() {
      _query = '';
      _searchKey++;
      _range = null;
      _page = 0;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    final viewer = ordersListViewer(context);
    final canUpdate = viewer.isAdmin || p.canUpdate(ModuleKeys.orders, 'orders-list');
    final canDelete = viewer.isAdmin || p.canDelete(ModuleKeys.orders, 'orders-list');
    final canExport =
        p.isSuperAdmin ||
        p.hasPermission(ModuleKeys.orders, submodule: 'orders-list', action: 'export') ||
        p.hasPermission(ModuleKeys.orders, submodule: 'orders-list', page: 'orders-list-view', action: 'export');
    final scoped = viewer.scope((_orders ?? const <Order>[]).map(ListOrder.new).toList(), _vendors);
    final activeCount = scoped.where((o) => o.isActive).length;
    final historyCount = scoped.length - activeCount;
    final deliveredCount = scoped.where((o) => o.status == 'delivered').length;
    final cancelledCount = scoped.where((o) => o.status == 'cancelled').length;
    final rows = tabRows(filterRows(scoped, query: _query, range: _range), tab: _tab, history: _history);
    final totals = listTotals(rows);
    final page = PaymentPager.slice(rows, _page);

    return RequireAccess(
      module: ModuleKeys.orders,
      submodule: 'orders-list',
      title: 'Order Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Order Management')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            if (canDelete)
              IconButton(
                tooltip: 'Deleted Orders History',
                icon: const Icon(Icons.history_rounded),
                onPressed: () => showDeletedHistory(
                  context,
                  entityType: 'order',
                  title: 'Deleted Orders History',
                  module: 'order-management',
                  onRestored: _load,
                ),
              ),
            if (canExport && _orders != null)
              PopupMenuButton<bool>(
                tooltip: 'Export',
                icon: const Icon(Icons.download_rounded),
                onSelected: (csv) => _export(rows, csv: csv),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: false,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.table_chart_outlined),
                      title: Text('Export as Excel (.xlsx)'),
                    ),
                  ),
                  PopupMenuItem(
                    value: true,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.description_outlined),
                      title: Text('Export as CSV (.csv)'),
                    ),
                  ),
                ],
              ),
          ],
        ),
        body: _orders == null
            ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
                  children: [
                    if (viewer.isAdmin || viewer.isDispatch || viewer.isVendorPortal)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (viewer.isAdmin) Pill('Superadmin: All Orders', color: c.info, dense: true),
                          if (viewer.isDispatch)
                            Pill('Dispatch Manager: Move-to-Dispatch Orders', color: const Color(0xFF7C3AED), dense: true),
                          if (viewer.isVendorPortal)
                            Pill('Vendor Portal: Assigned Orders Only', color: c.action, dense: true),
                        ],
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 10),
                      child: Text(viewer.subtitle, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                    ),
                    PanelSearchField(
                      key: ValueKey(_searchKey),
                      hint: 'Search by customer, product, order #, phone...',
                      onChanged: (v) => setState(() {
                        _query = v;
                        _page = 0;
                      }),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: DateRangeChip(
                              range: _range,
                              label: 'From Date – To Date',
                              onChanged: (r) => setState(() {
                                _range = r;
                                _page = 0;
                              }),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _reset,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Reset'),
                        ),
                        Text(
                          '${rows.length} Orders',
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
                        ),
                        if (_loading) ...[
                          const SizedBox(width: 8),
                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    KpiGrid(
                      tiles: [
                        CrmKpiCard(
                          title: 'Total Order Amount',
                          value: '₹${Fmt.number(totals.total)}',
                          subtext: '${rows.length} ${_tab == 'active' ? 'Active' : 'History'} Orders',
                          icon: Icons.currency_rupee_rounded,
                          color: c.info,
                        ),
                        CrmKpiCard(
                          title: 'Total Paid Amount',
                          value: '₹${Fmt.number(totals.paid)}',
                          subtext: totals.total > 0
                              ? '${(totals.paid / totals.total * 100).round()}% Collected'
                              : '100% Settled',
                          icon: Icons.task_alt_rounded,
                          color: c.success,
                        ),
                        CrmKpiCard(
                          title: 'Total Balance Amount',
                          value: '₹${Fmt.number(totals.balance)}',
                          subtext: totals.balance > 0 ? 'Pending Collection' : 'Zero Outstanding',
                          icon: Icons.schedule_rounded,
                          color: c.action,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SegmentTabs(
                      options: {
                        'active': 'Active Orders ($activeCount)',
                        'all': 'All Orders History ($historyCount)',
                      },
                      selected: _tab,
                      onSelected: (v) => setState(() {
                        _tab = v;
                        _page = 0;
                        if (v == 'all') _history = 'all';
                      }),
                    ),
                    if (_tab == 'all')
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: SegmentTabs(
                          options: {
                            'all': 'All History ($historyCount)',
                            'delivered': 'Delivered ($deliveredCount)',
                            'cancelled': 'Cancelled ($cancelledCount)',
                          },
                          selected: _history,
                          onSelected: (v) => setState(() {
                            _history = v;
                            _page = 0;
                          }),
                        ),
                      ),
                    const SizedBox(height: 10),
                    if (rows.isEmpty) const MessageView(icon: Icons.shopping_bag_outlined, title: 'No data'),
                    for (final o in page)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: StaffOrderCard(
                          order: o.order,
                          onTap: () => showOrderDetails(context, o.raw),
                          statusOptions: canUpdate ? viewer.statusOptions(o.rawStatus) : const [],
                          onStatus: (s) => _changeStatus(o.order, s, viewer),
                          ratedStars: _rated[o.reviewKey],
                          onRate: () => _rate(o.order),
                          onDelete: canDelete
                              ? () async {
                                  if (await deleteOrderFlow(context, o.order)) _load();
                                }
                              : null,
                        ),
                      ),
                    PaymentPager(page: _page, total: rows.length, onPage: (v) => setState(() => _page = v)),
                  ],
                ),
              ),
      ),
    );
  }
}

/// One row of the Orders list as a card: Order ID (+ RFQ), Customer &
/// Location, Product Details, Payment & Balance, Assigned Vendor, Delivery
/// Proof, Order Status (select when more than one option) and the ⋮ menu.
class StaffOrderCard extends StatelessWidget {
  const StaffOrderCard({
    super.key,
    required this.order,
    required this.onTap,
    this.onDelete,
    this.statusOptions = const [],
    this.onStatus,
    this.onRate,
    this.ratedStars,
  });
  final Order order;

  /// Opens the order details (Order ID, Product Details, View Order Details).
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  /// Options of the Order Status select, current status first (one or none →
  /// read-only status tag).
  final List<String> statusOptions;
  final ValueChanged<String>? onStatus;

  /// "Rate Vendor" for a delivered order not yet rated by staff.
  final VoidCallback? onRate;

  /// Stars already given by staff for this order ("Vendor Rated (N★)").
  final num? ratedStars;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = ListOrder(order);
    final raw = order.raw;
    final delivered = o.rawStatus.toLowerCase().trim() == 'delivered';
    final status = o.status;
    final rated = ratedStars != null && ratedStars != 0;
    final phone = o.phone;
    final label = AppFonts.panel(size: 11.5, color: c.textMuted);
    Widget statusTag(String s, {bool current = false}) =>
        StatusBadge(label: webStatusLabel(current ? o.rawStatus : s), tone: webStatusTone(s), dense: true);
    final Widget statusControl =
        statusOptions.length > 1 && onStatus != null && status != 'delivered' && status != 'cancelled'
        ? PopupMenuButton<String>(
            tooltip: 'Order Status',
            padding: EdgeInsets.zero,
            onSelected: onStatus,
            itemBuilder: (_) => [
              for (final s in statusOptions)
                PopupMenuItem(
                  value: s,
                  height: 40,
                  child: Row(
                    children: [
                      statusTag(s),
                      const Spacer(),
                      if (s == status) Icon(Icons.check_rounded, size: 18, color: c.action),
                    ],
                  ),
                ),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                statusTag(status, current: true),
                Icon(Icons.arrow_drop_down_rounded, size: 20, color: c.textMuted),
              ],
            ),
          )
        : statusTag(status, current: true);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: InkWell(
                  onTap: onTap,
                  child: Text(
                    o.orderIdLabel,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: c.action),
                  ),
                ),
              ),
              if (o.rfqNumber.isNotEmpty) ...[
                const SizedBox(width: 6),
                Pill('RFQ: ${o.rfqNumber}', color: c.action, dense: true),
              ],
              const Spacer(),
              SizedBox(
                width: 30,
                height: 28,
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  onSelected: (v) => switch (v) {
                    'delete' => onDelete?.call(),
                    'rate' => onRate?.call(),
                    _ => onTap(),
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'view', child: Text('View Order Details')),
                    if (delivered && rated)
                      PopupMenuItem(
                        enabled: false,
                        value: 'rated',
                        child: Text('Vendor Rated ($ratedStars★)'),
                      )
                    else if (delivered && onRate != null)
                      const PopupMenuItem(value: 'rate', child: Text('Rate Vendor')),
                    if (onDelete != null) ...[
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete Order', style: TextStyle(color: c.danger)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Customer and phone on one line, the site address under them.
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  o.customer.isEmpty ? 'Customer' : o.customer,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: phone.isEmpty ? null : () => callPhone(phone),
                child: Text(
                  phone.isEmpty ? '—' : phone,
                  style: AppFonts.panel(size: 12, color: c.textSecondary),
                ),
              ),
            ],
          ),
          Text(
            o.deliveryLocation.isEmpty ? 'Site Address' : o.deliveryLocation,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 12, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          if (o.shownBase > 0 && o.totalGst > 0)
            Text(
              'Base: ₹${Fmt.number(o.shownBase)}  GST: ₹${Fmt.number(o.totalGst)}',
              style: AppFonts.panel(size: 11, color: c.textSecondary),
            ),
          Row(
            children: [
              Expanded(child: MiniStat(label: 'Total', value: '₹${Fmt.number(o.shownTotal)}')),
              Expanded(
                child: MiniStat(label: 'Paid', value: '₹${Fmt.number(o.paidAmount)}', color: c.success),
              ),
              Expanded(
                child: MiniStat(
                  label: 'Balance',
                  value: '₹${Fmt.number(o.balanceAmount)}',
                  color: o.balanceAmount > 0 ? c.action : c.success,
                ),
              ),
            ],
          ),
          if (o.creditOut > 0)
            Text(
              'On credit: ₹${Fmt.number(o.creditOut)}',
              style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: const Color(0xFFB45309)),
            ),
          const SizedBox(height: 6),
          // Product Details and the payment badge share one row (the badge
          // moves under the button when large text leaves no room).
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                ProductDetailsButton(onTap: onTap),
                StatusBadge(
                  label: o.paymentBadge,
                  tone: switch (o.paymentBadge) {
                    'FAILED' || 'UNPAID' => Tone.rose,
                    'WAITING' => Tone.orange,
                    'PAID IN FULL' => Tone.emerald,
                    'ON CREDIT' || 'PARTIAL' => Tone.amber,
                    _ => Tone.slate,
                  },
                  dense: true,
                ),
              ],
            ),
          ),
          const Divider(height: 14),
          Row(
            children: [
              Text('Assigned Vendor', style: label),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: o.deliveryVendor.isEmpty
                      ? Text('Pending Dispatch', style: label.copyWith(fontStyle: FontStyle.italic))
                      : Pill(o.deliveryVendor, color: c.info, dense: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text('Delivery Proof', style: label),
              const Spacer(),
              if (o.proofImage.isEmpty)
                const StatusBadge(label: 'Pending', tone: Tone.slate, dense: true)
              else
                ProofThumb(url: o.proofImage, size: 30),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text('Order Status', style: label),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: statusControl,
                  ),
                ),
              ),
            ],
          ),
          if (status == 'cancelled' && str(raw, const ['cancelReason']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Cancelled: ${str(raw, const ['cancelReason'])}', style: label),
            ),
        ],
      ),
    );
  }
}
