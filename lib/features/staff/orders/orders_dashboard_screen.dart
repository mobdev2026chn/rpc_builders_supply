import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_core_widgets.dart' show CrmKpiCard, KpiGrid, pickOne;
import '../staff_nav.dart';
import '../widgets/chart_kit.dart' show CartesianChart, ChartKind, ChartSeries, ChartTipRow, chartAxisMoney;
import '../widgets/date_preset_filter.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_logic.dart' show cleanNum, firstTruthy, jsNumber, jsString, orStr;
import 'order_widgets.dart';
import 'orders_repository.dart';

/// The dashboard's "Module:" choices (moduleOptions on the web).
const orderDashboardModules = {
  'all': 'All Modules',
  'orders': 'Order Management',
  'dispatch': 'Dispatch Manager',
  'tracking': 'Order Tracking',
};

/// Statuses the Order Tracking view (and its KPI) counts (exact web strings).
const _trackedStatuses = {'Vehicle Assigned', 'Dispatched', 'In Transit', 'Delivery', 'Out for Delivery', 'Delivered'};

/// The date the dashboard filters on (`createdAt || date || orderDate`).
DateTime? orderDashboardDate(Order o) {
  final v = firstTruthy(o.raw, const ['createdAt', 'date', 'orderDate']);
  return v == null ? null : dateOrNull({'d': v}, const ['d']);
}

/// `e.status || 'Pending'` — compared case-sensitively, as the web does.
String dashboardStatus(Order o) {
  final s = firstTruthy(o.raw, const ['status']);
  return s == null ? 'Pending' : jsString(s);
}

/// `Number(e.sellingPrice || e.totalAmount || e.amount || 0)`.
num dashboardAmount(Order o) {
  final n = jsNumber(firstTruthy(o.raw, const ['sellingPrice', 'totalAmount', 'amount']));
  return n.isNaN ? 0 : cleanNum(n);
}

/// `e.soNumber || e.orderNumber || e.orderNo || 'SO-' + last 6 of the id`.
String dashboardSoNumber(Order o) {
  final n = orStr(o.raw, const ['soNumber', 'orderNumber', 'orderNo']);
  if (n.isNotEmpty) return n;
  final id = orStr(o.raw, const ['_id', 'id']);
  return 'SO-${(id.length > 6 ? id.substring(id.length - 6) : id).toUpperCase()}';
}

String _dash(Json raw, List<String> keys) {
  final v = orStr(raw, keys);
  return v.isEmpty ? '—' : v;
}

/// Ratings as the leaderboards read them: `Number(r?.[key]) || Number(r?.overall) ||
/// (typeof r === 'number' ? r : null)`.
num? _rating(Order o, String key) {
  final r = o.raw['customerRating'];
  final j = asJson(r);
  for (final k in [key, 'overall']) {
    final n = jsNumber(j[k]);
    if (!n.isNaN && n != 0) return cleanNum(n);
  }
  return r is num && r != 0 ? r : null;
}

/// Counts used by the dashboard, ported from the web component (s6): [inRange]
/// holds the orders in the date range, [orders] those of the chosen [module]
/// (Dispatch drops cancelled orders, Tracking keeps the transit / delivered ones).
class OrderStats {
  OrderStats(List<Order> all, {DatePresetValue? date, this.module = 'all'})
    : inRange = date == null ? all : all.where((o) => date.contains(orderDashboardDate(o))).toList() {
    orders = switch (module) {
      'dispatch' => inRange.where((o) => dashboardStatus(o) != 'Cancelled').toList(),
      'tracking' => inRange.where((o) => _trackedStatuses.contains(dashboardStatus(o))).toList(),
      _ => inRange,
    };
    for (final o in inRange) {
      final s = dashboardStatus(o);
      if (s != 'Cancelled') dispatchQueue++;
      if (_trackedStatuses.contains(s)) tracked++;
    }
    for (final o in orders) {
      final s = dashboardStatus(o);
      if (s != 'Cancelled') revenue += dashboardAmount(o);
      switch (s) {
        case 'Delivered':
          delivered++;
        case 'Dispatched' || 'In Transit' || 'Delivery' || 'Out for Delivery':
          inTransit++;
        case 'Pending' || 'New' || 'Confirmed' || 'Processing':
          pending++;
        case 'Cancelled':
          cancelled++;
      }
      switch (s) {
        case 'Confirmed' || 'Processing':
          queue++;
        case 'Vehicle Assigned':
          vehicleAssigned++;
        case 'In Transit' || 'Dispatched':
          transitLeg++;
        case 'Delivery' || 'Out for Delivery':
          deliveryLeg++;
      }
    }
  }

  final String module;
  final List<Order> inRange;
  late final List<Order> orders;
  num revenue = 0;
  int delivered = 0;
  int inTransit = 0;
  int pending = 0;
  int cancelled = 0;
  int queue = 0;
  int vehicleAssigned = 0;
  int transitLeg = 0;
  int deliveryLeg = 0;

  /// "Dispatch Queue" KPI: every non-cancelled order in the date range.
  int dispatchQueue = 0;

  /// "Order Tracking" KPI: orders in the range at a transit / delivered stage.
  int tracked = 0;

  int get total => orders.length;

  /// Orders and revenue of the shown orders created in the last 7 days,
  /// bucketed by weekday Mon → Sun.
  List<({String day, int orders, num revenue})> weeklyAt(DateTime now) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final counts = List.filled(7, 0);
    final money = List<num>.filled(7, 0);
    final since = now.subtract(const Duration(days: 7));
    for (final o in orders) {
      final d = orderDashboardDate(o)?.toLocal();
      if (d == null || d.isBefore(since)) continue;
      counts[d.weekday - 1]++;
      if (dashboardStatus(o) != 'Cancelled') money[d.weekday - 1] += dashboardAmount(o);
    }
    return [for (var i = 0; i < 7; i++) (day: days[i], orders: counts[i], revenue: money[i])];
  }

  List<({String day, int orders, num revenue})> get weekly => weeklyAt(DateTime.now());

  List<({String name, num avg, int count})> _leaderboard(String? Function(Order) key, num? Function(Order) rating) {
    final sums = <String, List<num>>{};
    for (final o in orders) {
      final k = key(o);
      final r = rating(o);
      if (k == null || k.isEmpty || r == null) continue;
      sums.putIfAbsent(k, () => []).add(r);
    }
    final list = [
      for (final e in sums.entries)
        (
          name: e.key,
          avg: cleanNum(double.parse((e.value.fold<num>(0, (s, v) => s + v) / e.value.length).toStringAsFixed(1))),
          count: e.value.length,
        ),
    ]..sort((a, b) => b.avg.compareTo(a.avg));
    return list.take(5).toList();
  }

  /// Top Rated Products: product (`product || productName || material`) by
  /// the customer's product-quality rating.
  List<({String name, num avg, int count})> get topProducts => _leaderboard((o) {
    final p = _dash(o.raw, const ['product', 'productName', 'material']);
    return p == '—' ? null : p;
  }, (o) => _rating(o, 'productQuality'));

  /// Top Rated Vendors & Logistics: `deliveryVendor || dispatchDetails.vendorName ||
  /// vendorName` by the delivery-time rating.
  List<({String name, num avg, int count})> get topVendors => _leaderboard((o) {
    final v = orStr(o.raw, const ['deliveryVendor', 'dispatchDetails.vendorName']);
    if (v.isNotEmpty) return v;
    final n = orStr(o.raw, const ['vendorName']);
    return n.isEmpty || n == '—' ? null : n;
  }, (o) => _rating(o, 'deliveryTime'));
}

/// Tag colour of a status in Recent Sales Orders (the web's antd tag colours).
Color dashboardStatusColor(String status) => switch (status) {
  'Delivered' => const Color(0xFF52C41A),
  'Dispatched' || 'In Transit' || 'Delivery' || 'Out for Delivery' => const Color(0xFF1677FF),
  'Confirmed' || 'New' || 'Processing' => const Color(0xFF1677FF),
  'Pending' => const Color(0xFFFAAD14),
  'Cancelled' => const Color(0xFFFF4D4F),
  _ => const Color(0xFF64748B),
};

/// Order Management Dashboard — OrderManagementDashboard.jsx. Every figure is
/// computed on the device from GET /orders for the chosen date range (Today
/// by default) and module, as the web page does.
class OrdersDashboardScreen extends StatefulWidget {
  const OrdersDashboardScreen({super.key});

  @override
  State<OrdersDashboardScreen> createState() => _OrdersDashboardScreenState();
}

class _OrdersDashboardScreenState extends State<OrdersDashboardScreen> {
  DatePresetValue _date = DatePresetValue.today;
  String _module = 'all';

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.orders,
      submodule: 'orders-dashboard',
      title: 'Orders Dashboard',
      child: AsyncBuilder<List<Order>>(
        load: () => OrdersRepository.of(context).orders(),
        frame: (child) => Scaffold(
          appBar: EmbeddedDashboard.of(context) ? null : AppBar(
            title: const LiveTitle(Text('Order Management Dashboard')),
            flexibleSpace: const AppBarSkyline(),
          ),
          body: child,
        ),
        builder: (context, orders, reload) => Scaffold(
          appBar: EmbeddedDashboard.of(context) ? null : AppBar(
            title: const LiveTitle(Text('Order Management Dashboard')),
            flexibleSpace: const AppBarSkyline(),
          ),
          body: RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
              children: [
                _DashboardBody(
                  stats: OrderStats(orders, date: _date, module: _module),
                  date: _date,
                  onDate: (v) => setState(() => _date = v),
                  onModule: (v) => setState(() => _module = v),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardBody extends StatelessWidget {
  const _DashboardBody({
    required this.stats,
    required this.date,
    required this.onDate,
    required this.onModule,
  });
  final OrderStats stats;
  final DatePresetValue date;
  final ValueChanged<DatePresetValue> onDate;
  final ValueChanged<String> onModule;

  static const _purple = Color(0xFF7C3AED);

  Widget _caption(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(text, style: AppFonts.panel(size: 12, color: context.panel.textMuted)),
  );

  /// The KPI row: five tiles for All Modules, four for a single module.
  List<Widget> _kpis(BuildContext context) {
    final c = context.panel;
    final s = stats;
    final m = s.module;
    Widget card(String title, String value, String subtext, IconData icon, Color color, String route) =>
        CrmKpiCard(
          title: title,
          value: value,
          subtext: subtext,
          icon: icon,
          color: color,
          onTap: () => context.push(route),
        );
    if (m == 'all') {
      return [
        card(
          'Total Orders',
          Fmt.number(s.total),
          'Total customer POs',
          Icons.shopping_cart_outlined,
          c.action,
          '/staff/orders',
        ),
        card(
          'Dispatch Queue',
          Fmt.number(s.dispatchQueue),
          'Active orders for dispatch',
          Icons.local_shipping_outlined,
          c.primary,
          '/staff/orders/dispatch',
        ),
        card(
          'Order Tracking',
          Fmt.number(s.tracked),
          'Tracked & in-transit shipments',
          Icons.local_shipping_outlined,
          c.warning,
          '/staff/orders/tracking',
        ),
        card(
          'Delivered',
          Fmt.number(s.delivered),
          'Completed deliveries',
          Icons.task_alt_rounded,
          _purple,
          '/staff/orders/tracking',
        ),
        card(
          'Order Value',
          Fmt.inr(s.revenue),
          'Net confirmed sales value',
          Icons.currency_rupee_rounded,
          c.success,
          '/staff/orders',
        ),
      ];
    }
    final tracking = m == 'tracking';
    final dispatch = m == 'dispatch';
    return [
      card(
        dispatch ? 'Dispatch Queue' : (tracking ? 'Tracked Shipments' : 'Total Booked Orders'),
        Fmt.number(s.total),
        dispatch
            ? 'Active orders for dispatch'
            : (tracking ? 'Orders with active/completed transit' : 'Total customer POs created'),
        tracking ? Icons.local_shipping_outlined : Icons.shopping_cart_outlined,
        c.action,
        tracking ? '/staff/orders/tracking' : '/staff/orders',
      ),
      card(
        'Order Value',
        Fmt.inr(s.revenue),
        'Net confirmed sales value',
        Icons.currency_rupee_rounded,
        c.success,
        '/staff/orders',
      ),
      card(
        'In Transit',
        Fmt.number(s.inTransit),
        'Vehicles on the road',
        Icons.local_shipping_outlined,
        c.primary,
        tracking ? '/staff/orders/tracking' : '/staff/orders/dispatch',
      ),
      if (dispatch)
        card(
          'Pending Dispatch',
          Fmt.number(s.pending),
          'Awaiting stock or vehicle',
          Icons.schedule_rounded,
          c.warning,
          '/staff/orders/dispatch',
        )
      else
        card(
          'Delivered',
          Fmt.number(s.delivered),
          'Completed deliveries',
          Icons.task_alt_rounded,
          _purple,
          tracking ? '/staff/orders/tracking' : '/staff/orders/dispatch',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = stats;
    final total = s.total;
    final statusSlices = [
      ChartSlice('Delivered', s.delivered, const Color(0xFF10B981)),
      ChartSlice('In Transit', s.inTransit, const Color(0xFFEA580C)),
      ChartSlice('Pending', s.pending, const Color(0xFFF59E0B)),
      ChartSlice('Cancelled', s.cancelled, const Color(0xFFEF4444)),
    ].where((e) => e.value > 0).toList();
    final sliceTotal = statusSlices.fold<num>(0, (sum, e) => sum + e.value);
    final dispatchRows = [
      ('Dispatch Queue', s.queue, const Color(0xFF94A3B8)),
      ('Vehicle Assigned', s.vehicleAssigned, const Color(0xFFF59E0B)),
      ('In Transit', s.transitLeg, const Color(0xFF163B8A)),
      ('Delivery', s.deliveryLeg, const Color(0xFF0284C7)),
      ('Delivered', s.delivered, const Color(0xFF10B981)),
    ].where((e) => e.$2 > 0).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Monitor sales order booking, fulfillment pipeline, fleet dispatch and live transit status.',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 12),
        // The "Date:" / "Module:" filters, side by side on one line.
        DashboardFilterBar(
          filters: [
            DashboardFilter(
              icon: Icons.calendar_month_outlined,
              label: 'Date',
              value: date.label,
              active: date.preset != DatePreset.today,
              onTap: () async {
                final picked = await showDatePresetSheet(context, date);
                if (picked != null && picked != date) onDate(picked);
              },
            ),
            DashboardFilter(
              icon: Icons.apps_rounded,
              label: 'Module',
              value: orderDashboardModules[s.module] ?? 'All Modules',
              active: s.module != 'all',
              onTap: () async {
                final picked = await pickOne<String>(
                  context,
                  title: 'Module',
                  options: orderDashboardModules.keys.toList(),
                  selected: s.module,
                  labelOf: (k) => orderDashboardModules[k]!,
                );
                if (picked != null && picked != s.module) onModule(picked);
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        KpiGrid(tiles: _kpis(context)),
        PanelSectionTitle(
          'Order Status Distribution',
          trailing: Pill('$total Orders', color: c.action, dense: true),
        ),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _caption(context, 'Current order fulfillment status'),
              if (statusSlices.isEmpty)
                Text('No order status data available', style: AppFonts.panel(size: 13, color: c.textMuted))
              else
                Row(
                  children: [
                    DonutChart(size: 130, slices: statusSlices),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        children: [
                          for (final e in statusSlices)
                            LegendRow(
                              color: e.color,
                              label: e.label,
                              value: '${e.value} (${(e.value / sliceTotal * 100).round()}%)',
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const PanelSectionTitle('Weekly Orders & Revenue'),
        PanelCard(child: _WeeklyChart(data: s.weekly)),
        PanelSectionTitle(
          'Dispatch Status Distribution',
          trailing: Pill('$total Records', color: c.info, dense: true),
        ),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _caption(context, 'Current dispatch pipeline'),
              if (dispatchRows.isEmpty)
                Text('No dispatch data available', style: AppFonts.panel(size: 13, color: c.textMuted))
              else
                for (final (label, v, color) in dispatchRows)
                  ProgressRow(
                    label: label,
                    value: v,
                    total: math.max(total, 1),
                    color: color,
                    valueText: Fmt.number(v),
                  ),
            ],
          ),
        ),
        const PanelSectionTitle('Fulfillment Pipeline'),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _caption(context, 'Order fulfillment progress by stage'),
              ProgressRow(
                label: 'Delivered',
                value: s.delivered,
                total: total,
                color: const Color(0xFF10B981),
                icon: Icons.task_alt_rounded,
              ),
              ProgressRow(
                label: 'In Transit / Dispatched',
                value: s.inTransit,
                total: total,
                color: const Color(0xFFEA580C),
                icon: Icons.local_shipping_outlined,
              ),
              ProgressRow(
                label: 'Pending Processing',
                value: s.pending,
                total: total,
                color: const Color(0xFFF59E0B),
                icon: Icons.schedule_rounded,
              ),
              ProgressRow(
                label: 'Cancelled',
                value: s.cancelled,
                total: total,
                color: const Color(0xFFEF4444),
                icon: Icons.error_outline_rounded,
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Fulfillment Rate',
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          Text(
                            'Orders successfully delivered and POD confirmed',
                            style: AppFonts.panel(size: 11.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${total == 0 ? 0 : (s.delivered / total * 100).round()}%',
                      style: AppFonts.panel(size: 24, weight: FontWeight.w800, color: c.success),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        PanelSectionTitle(
          'Recent Sales Orders',
          trailing: TextButton(
            onPressed: () => context.push('/staff/orders'),
            child: const Text('View All →'),
          ),
        ),
        if (s.orders.isEmpty)
          PanelCard(
            child: Text('No sales orders found', style: AppFonts.panel(size: 13, color: c.textMuted)),
          )
        else
          PanelCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Latest customer orders booked and scheduled for delivery',
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                for (final o in s.orders.take(5))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      dashboardSoNumber(o),
                      style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    subtitle: Text(
                      '${_dash(o.raw, const ['customer', 'customerName', 'clientName'])} • '
                      '${_dash(o.raw, const ['product', 'productName', 'material'])} '
                      '(${_dash(o.raw, const ['quantity', 'qty'])})',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '₹${Fmt.number(dashboardAmount(o))}',
                          style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Pill(dashboardStatus(o), color: dashboardStatusColor(dashboardStatus(o)), dense: true),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        PanelSectionTitle(
          'Top Rated Products',
          trailing: Pill('Quality Leaderboard', color: c.action, dense: true),
        ),
        _Leaderboard(
          rows: s.topProducts,
          subtitle: 'Ranked by customer product quality ratings (1-5 stars)',
          empty: 'No product ratings yet',
          caption: 'customer rating',
          color: c.action,
        ),
        PanelSectionTitle(
          'Top Rated Vendors & Logistics',
          trailing: Pill('Delivery Leaderboard', color: c.info, dense: true),
        ),
        _Leaderboard(
          rows: s.topVendors,
          subtitle: 'Ranked by delivery speed & fulfillment ratings',
          empty: 'No vendor delivery ratings yet',
          caption: 'verified deliveries',
          color: c.info,
        ),
        const SizedBox(height: 12),
        for (final (title, sub, icon, route) in [
          ('Sales Orders', 'Book, edit & approve SOs', Icons.shopping_bag_outlined, '/staff/orders'),
          (
            'Dispatch Manager',
            'Assign vehicles & drivers',
            Icons.local_shipping_outlined,
            '/staff/orders/dispatch',
          ),
          ('Order Tracking', 'Live 7-stage order status', Icons.explore_outlined, '/staff/orders/tracking'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PanelCard(
              onTap: () => context.push(route),
              child: Row(
                children: [
                  Icon(icon, color: c.action),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Text(sub, style: AppFonts.panel(size: 12, color: c.textMuted)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.textSubtle),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Weekly Orders & Revenue. The web plots both on two value axes; here a
/// toggle picks one — Orders as columns on a whole-number axis, or Revenue
/// as an area on a ₹ axis — and a day's tooltip (tap, drag or hover) lists
/// both, in the web's order: "₹62,000 Revenue (₹)", "4 Orders".
class _WeeklyChart extends StatefulWidget {
  const _WeeklyChart({required this.data});
  final List<({String day, int orders, num revenue})> data;

  @override
  State<_WeeklyChart> createState() => _WeeklyChartState();
}

class _WeeklyChartState extends State<_WeeklyChart> {
  static const _revenueColor = Color(0xFFEA580C);
  static const _ordersColor = Color(0xFF163B8A);

  bool _revenue = false;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final data = widget.data;
    Widget choice(String label, Color color, bool revenue) => ChoiceChip(
      avatar: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      showCheckmark: false,
      label: Text(label),
      selected: _revenue == revenue,
      onSelected: (_) => setState(() => _revenue = revenue),
      visualDensity: VisualDensity.compact,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Last 7 days performance', style: AppFonts.panel(size: 12, color: c.textMuted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [choice('Orders', _ordersColor, false), choice('Revenue (₹)', _revenueColor, true)],
        ),
        const SizedBox(height: 10),
        CartesianChart(
          // A fresh chart per choice, so the new series grows in.
          key: ValueKey(_revenue),
          labels: [for (final d in data) d.day],
          kind: _revenue ? ChartKind.area : ChartKind.bars,
          height: 190,
          series: [
            if (_revenue)
              ChartSeries('Revenue (₹)', [for (final d in data) d.revenue], _revenueColor)
            else
              ChartSeries('Orders', [for (final d in data) d.orders], _ordersColor),
          ],
          // The count over each column, as before; none over an empty day.
          valueFormat: (v) => v == 0 ? '' : '$v',
          axisFormat: _revenue ? chartAxisMoney : null,
          showValues: !_revenue,
          tooltipRows: (i) => [
            ChartTipRow('₹${Fmt.number(data[i].revenue)}', name: 'Revenue (₹)', color: _revenueColor),
            ChartTipRow('${data[i].orders}', name: 'Orders', color: _ordersColor),
          ],
        ),
      ],
    );
  }
}

class _Leaderboard extends StatelessWidget {
  const _Leaderboard({
    required this.rows,
    required this.subtitle,
    required this.empty,
    required this.caption,
    required this.color,
  });
  final List<({String name, num avg, int count})> rows;
  final String subtitle;
  final String empty;
  final String caption;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final sub = Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted));
    if (rows.isEmpty) {
      return PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sub,
            const SizedBox(height: 10),
            Text(empty, style: AppFonts.panel(size: 13, color: c.textMuted)),
          ],
        ),
      );
    }
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sub,
          for (var i = 0; i < rows.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 14,
                backgroundColor: i == 0
                    ? color
                    : (i == 1 ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                child: Text(
                  '${i + 1}',
                  style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: Colors.white),
                ),
              ),
              title: Text(rows[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${rows[i].count} $caption${rows[i].count == 1 || caption.endsWith('s') ? '' : 's'}',
              ),
              // web: products use a gold tag, vendors a blue one.
              trailing: Pill('★ ${rows[i].avg}', color: caption == 'customer rating' ? const Color(0xFFCA8A04) : c.info),
            ),
        ],
      ),
    );
  }
}
