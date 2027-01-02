import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/app_user.dart';
import '../../../data/repositories/staff_repository.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../accounts/accounts_dashboard_screen.dart';
import '../crm/crm_dashboard_screen.dart';
import '../demo_scope.dart';
import '../hr/employee_punch_card.dart' show DashboardPunchCard;
import '../hr/hr_dashboard_screen.dart';
import '../inventory/inventory_dashboard_screen.dart';
import '../orders/orders_dashboard_screen.dart';
import '../permissions.dart';
import '../planning/planning_overview_screen.dart';
import '../staff_nav.dart';
import '../users/users_dashboard_screen.dart';
import '../vehicles/vehicle_dashboard_screen.dart';
import '../vendors/vendor_dashboard_screen.dart';
import '../website/website_dashboard_screen.dart';
import '../widgets/chart_kit.dart'
    show CartesianChart, ChartKind, ChartSeries, ChartSlice, ChartTip, ChartTipRow, InteractiveDonut;
import '../widgets/staff_widgets.dart';

// Staff landing screen — a copy of the web panel's /admin/dashboard as
// deployed: greeting, date-range filter and dashboard picker; the Overview
// (module cards, charts, top clients, recent activity) from
// GET /dashboard/overview, and each module's own dashboard under the picker.

/// Web dashboard palette (AdminDashboard.jsx → `C`).
class _C {
  static const brand = Color(0xFFEA580C);
  static const blue = Color(0xFF2563EB);
  static const green = Color(0xFF059669);
  static const violet = Color(0xFF7C3AED);
  static const cyan = Color(0xFF0891B2);
  static const pink = Color(0xFFDB2777);
  static const red = Color(0xFFDC2626);
  static const amber = Color(0xFFD97706);
  static const indigo = Color(0xFF4F46E5);
  static const purple = Color(0xFF9333EA);
  static const sky = Color(0xFF0284C7);
}

/// AdminDashboard.jsx → CHART_COLORS.
const _chartColors = [_C.brand, _C.blue, _C.green, Color(0xFFF59E0B), _C.violet, Color(0xFFEC4899), _C.cyan, _C.indigo];

/// Colours of the Overview's module cards, in card order.
const _cardColors = [
  _C.brand,
  _C.blue,
  _C.green,
  _C.violet,
  _C.cyan,
  _C.pink,
  _C.amber,
  _C.indigo,
  _C.purple,
  _C.sky,
  Color(0xFF14B8A6),
  _C.red,
];

/// AdminDashboard.jsx → SOURCE_COLORS.
const _sourceColors = <String, Color>{
  'website': Color(0xFF3B82F6),
  'referel': Color(0xFF10B981),
  'referral': Color(0xFF10B981),
  'indiamart': Color(0xFFF97316),
  'indiamart lead': Color(0xFFF97316),
  'facebook': Color(0xFF6366F1),
  'facebook lead': Color(0xFF6366F1),
  'direct': Color(0xFF8B5CF6),
  'direct lead': Color(0xFF8B5CF6),
  'instagram': Color(0xFFEC4899),
  'google': Color(0xFFEAB308),
  'walkin': Color(0xFF14B8A6),
  'whatsapp': Color(0xFF22C55E),
};

/// AdminDashboard.jsx → SOURCE_LABELS.
const _sourceLabels = <String, String>{
  'website': 'Website',
  'referel': 'Referral',
  'referral': 'Referral',
  'indiamart': 'IndiaMART',
  'indiamart lead': 'IndiaMART',
  'facebook': 'Facebook',
  'facebook lead': 'Facebook',
  'direct': 'Direct',
  'direct lead': 'Direct',
  'instagram': 'Instagram',
  'google': 'Google',
  'walkin': 'Walk-in',
  'whatsapp': 'WhatsApp',
};

/// formatSourceLabel — "indiamart" → "IndiaMART", "walkin" → "Walk-in".
String _sourceLabel(String raw) {
  final k = raw.toLowerCase().trim();
  return _sourceLabels[k] ?? (k.isEmpty ? raw : '${k[0].toUpperCase()}${k.substring(1)}');
}

/// formatCurrency — "₹1,23,456".
String _money(num? v) => Fmt.inr(v ?? 0);

/// formatCompactCurrency — "₹2.15 Cr", "₹1.25 L", "₹3.4 k", "₹950".
String _compactMoney(num? v) {
  final n = (v ?? 0).toDouble();
  if (n >= 10000000) return '₹${(n / 10000000).toStringAsFixed(2)} Cr';
  if (n >= 100000) return '₹${(n / 100000).toStringAsFixed(2)} L';
  if (n >= 1000) return '₹${(n / 1000).toStringAsFixed(1)} k';
  return _money(n);
}

String _percent(num v) => '${_raw(v)}%';

/// A figure as the web writes a plain number into the page (String(n)): no
/// thousands separators, decimals only when it has them.
String _raw(num v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// dayjs(date).fromNow() — "a few seconds ago", "26 minutes ago", "3 days ago".
String _fromNow(DateTime? d) {
  if (d == null) return '';
  final secs = DateTime.now().difference(d).inMilliseconds.abs() / 1000;
  if (secs.round() <= 44) return 'a few seconds ago';
  if (secs.round() <= 89) return 'a minute ago';
  final minutes = (secs / 60).round();
  if (minutes <= 44) return '$minutes minutes ago';
  if (minutes <= 89) return 'an hour ago';
  final hours = (secs / 3600).round();
  if (hours <= 21) return '$hours hours ago';
  if (hours <= 35) return 'a day ago';
  final days = (secs / 86400).round();
  if (days <= 25) return '$days days ago';
  if (days <= 45) return 'a month ago';
  final months = (secs / (86400 * 30.4375)).round();
  if (months <= 10) return '$months months ago';
  if (months <= 17) return 'a year ago';
  return '${(secs / (86400 * 365.25)).round()} years ago';
}

/// "#10b981" → colour (the backend sends some chart colours).
Color? _hex(Object? value) {
  if (value is! String) return null;
  final h = value.trim().replaceFirst('#', '');
  final n = h.length == 6 ? int.tryParse(h, radix: 16) : null;
  return n == null ? null : Color(0xFF000000 | n);
}

/// Opens a dashboard link; a module outside the demo scope opens its
/// "Coming soon" page.
void _open(BuildContext context, String route) {
  final target = DemoScope.redirectFor(route) ?? route;
  markStaffNavRoute(target);
  context.push(target);
}

// ─── Date range (the web's date filter: Today / Last Week / … / Custom) ────

enum _Preset { today, lastWeek, thisMonth, thisYear, custom }

const _presetLabels = {
  _Preset.today: 'Today',
  _Preset.lastWeek: 'Last Week',
  _Preset.thisMonth: 'This Month',
  _Preset.thisYear: 'This Year',
  _Preset.custom: 'Custom',
};

DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

/// The dates a preset covers, as on the web (Last Week = the last 7 days).
DateTimeRange _presetRange(_Preset preset, [DateTimeRange? custom]) {
  final now = DateTime.now();
  final end = _endOfDay(now);
  return switch (preset) {
    _Preset.lastWeek => DateTimeRange(start: _startOfDay(now.subtract(const Duration(days: 6))), end: end),
    _Preset.thisMonth => DateTimeRange(start: DateTime(now.year, now.month), end: end),
    _Preset.thisYear => DateTimeRange(start: DateTime(now.year), end: end),
    _Preset.custom when custom != null => DateTimeRange(start: _startOfDay(custom.start), end: _endOfDay(custom.end)),
    _ => DateTimeRange(start: _startOfDay(now), end: end),
  };
}

/// "Today (11 Dec 2026)" / "This Month: 01 Dec 2026 – 11 Dec 2026".
String _rangeLabel(_Preset preset, DateTimeRange range) {
  final f = DateFormat('dd MMM yyyy');
  return preset == _Preset.today
      ? 'Today (${f.format(range.start)})'
      : '${_presetLabels[preset]}: ${f.format(range.start)} – ${f.format(range.end)}';
}

// ─── Dashboard picker ───────────────────────────────────────────────────────

/// (label, module key, icon) — one entry of the web's dashboard picker.
typedef _View = (String, String?, IconData);

/// The web picker's entries, in its order. Each shows only to users with
/// access to its module.
const List<_View> _views = [
  ('Overview', null, Icons.space_dashboard_outlined),
  ('CRM & Sales', ModuleKeys.crm, Icons.person_add_alt_outlined),
  ('Order Management', ModuleKeys.orders, Icons.local_shipping_outlined),
  ('Vendor Management', ModuleKeys.vendors, Icons.storefront_outlined),
  ('Website Management', ModuleKeys.website, Icons.shopping_bag_outlined),
  ('Inventory Management', ModuleKeys.inventory, Icons.grid_view_outlined),
  ('Vehicle Management', ModuleKeys.vehicles, Icons.directions_car_outlined),
  ('HR Management', ModuleKeys.hr, Icons.badge_outlined),
  ('Account Management', ModuleKeys.accounts, Icons.account_balance_wallet_outlined),
  ('Documents', ModuleKeys.documents, Icons.folder_open_outlined),
  ('Architect & Planning', ModuleKeys.planning, Icons.architecture_outlined),
  ('Lab Management', ModuleKeys.lab, Icons.science_outlined),
  ('User Management', ModuleKeys.userRoles, Icons.groups_outlined),
];

/// The module's own dashboard that the web shows for a picker entry, or null
/// for the entries drawn here (Overview, Documents, Lab Management).
Widget? _moduleDashboard(String view) => switch (view) {
  'CRM & Sales' => const CrmDashboardScreen(),
  'Order Management' => const OrdersDashboardScreen(),
  'Vendor Management' => const VendorDashboardScreen(),
  'Website Management' => const WebsiteDashboardScreen(),
  'HR Management' => const HrDashboardScreen(),
  'Account Management' => const AccountsDashboardScreen(),
  'Inventory Management' => const InventoryDashboardScreen(),
  'Architect & Planning' => const PlanningOverviewScreen(),
  'Vehicle Management' => const VehicleDashboardScreen(),
  'User Management' => const UsersDashboardScreen(),
  _ => null,
};

/// False for a picker entry whose module is outside the demo scope.
bool _viewLive(_View view) => view.$2 == null || DemoScope.isLive(view.$2!);

class StaffHomeScreen extends StatefulWidget {
  const StaffHomeScreen({super.key});

  @override
  State<StaffHomeScreen> createState() => _StaffHomeScreenState();
}

class _StaffHomeScreenState extends State<StaffHomeScreen> {
  String _view = 'Overview';
  _Preset _preset = _Preset.today;
  DateTimeRange? _custom;
  Json? _data;
  Object? _error;
  bool _fetching = false;

  /// A newly picked date range is loading: the figures dim under a progress bar.
  bool _switching = false;
  int _request = 0;
  Timer? _poll;

  /// Keeps the punch card's state (clock, today's record) as the view changes.
  final _punchCard = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
    // Same polling interval as the web dashboard.
    _poll = Timer.periodic(const Duration(seconds: 45), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  DateTimeRange get _range => _presetRange(_preset, _custom);

  Future<void> _load({bool silent = false}) async {
    // A background refresh never overlaps another load; a user's load does,
    // and the older answer is then ignored.
    if (silent && _fetching) return;
    final request = ++_request;
    setState(() => _fetching = true);
    final repo = context.read<StaffRepository>();
    final range = _range;
    try {
      final data = await repo.dashboardOverview(
        startDate: range.start.toUtc().toIso8601String(),
        endDate: range.end.toUtc().toIso8601String(),
      );
      if (!mounted || request != _request) return;
      setState(() {
        _data = data;
        _error = null;
        _switching = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      if (_data == null) {
        setState(() => _error = e);
      } else {
        // Keep showing the figures we have.
        setState(() => _switching = false);
        if (!silent) showErrorSnack(context, e);
      }
    } finally {
      if (mounted && request == _request) setState(() => _fetching = false);
    }
  }

  Future<void> _pickRange() async {
    final picked = await showModalBottomSheet<(_Preset, DateTimeRange?)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RangeSheet(preset: _preset, custom: _custom),
    );
    if (picked == null || !mounted) return;
    if (picked.$1 == _preset && picked.$1 != _Preset.custom) return;
    setState(() {
      _preset = picked.$1;
      _custom = picked.$2;
      _switching = true;
    });
    _load();
  }

  /// Modules the server says this user may see (`allowedModules`).
  Set<String> get _allowedModules {
    final list = _data?['allowedModules'];
    return {if (list is List) ...list.map((m) => '$m')};
  }

  /// The picker entries this user may open — as on the web: Overview, plus
  /// every module the role (or `allowedModules`) grants. Modules hidden from
  /// the menu ([hiddenMenuModules]) are left out here too.
  List<_View> _visibleViews(Permissions p) {
    final allowed = _allowedModules;
    return [
      for (final v in _views)
        if (v.$2 == null ||
            (!hiddenMenuModules.contains(v.$2) &&
                (p.isSuperAdmin || p.hasAccess(v.$2!) || allowed.contains(v.$2))))
          v,
    ];
  }

  Future<void> _pickView(List<_View> views, String current) async {
    final picked = await _pickFromSheet<String>(
      context,
      title: 'Dashboard',
      current: current,
      options: [for (final v in views) (v.$1, v.$1, v.$3)],
      soon: (label) => !_viewLive(views.firstWhere((v) => v.$1 == label)),
    );
    if (picked != null) setState(() => _view = picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final user = context.watch<AuthController>().user ?? AppUser.signedOut(SessionType.staff);
    return LiveNotificationToasts(
      child: Scaffold(
        drawer: const StaffDrawer(),
        appBar: AppBar(
          title: const LiveTitle(Text('Dashboard')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            const ThemeToggleButton(),
            const NotificationBell(),
            Padding(
              padding: const EdgeInsets.only(right: 12, left: 4),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => context.push('/staff/profile'),
                child: const StaffAvatar(size: 32),
              ),
            ),
          ],
        ),
        body: _body(p, user),
      ),
    );
  }

  Widget _body(Permissions p, AppUser user) {
    final views = _visibleViews(p);
    final view = views.firstWhere((v) => v.$1 == _view, orElse: () => views.first);
    final onView = views.length > 1 ? () => _pickView(views, view.$1) : null;

    // A module's own dashboard, under the picker as on the web. It leaves out
    // its own app bar here (EmbeddedDashboard): the Dashboard's bar is the
    // only one, and the picker names the module.
    final screen = _moduleDashboard(view.$1);
    if (screen != null && _viewLive(view)) {
      // The punch card sits under the picker, as under the web's header, and
      // scrolls away with it; HR's own dashboard already shows the card.
      return NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _ViewButton(view: view, onTap: onView),
                  ),
                  if (view.$2 != ModuleKeys.hr)
                    DashboardPunchCard(key: _punchCard, padding: const EdgeInsets.only(top: 12)),
                ],
              ),
            ),
          ),
        ],
        body: EmbeddedDashboard(
          child: KeyedSubtree(key: ValueKey(view.$1), child: screen),
        ),
      );
    }

    final data = _data;
    if (data == null) {
      final Widget status;
      if (_error != null) {
        status = MessageView(
          icon: Icons.error_outline_rounded,
          iconColor: context.panel.danger,
          title: "Couldn't load dashboard data",
          message: "The server didn't respond. Check your connection and try again.",
          actionLabel: 'Retry',
          onAction: _load,
        );
      } else {
        // "Loading <designation> data…" for the Overview, else the view's name.
        final designation = p.normalizedDesignation.isNotEmpty
            ? p.normalizedDesignation
            : (p.isSuperAdmin ? 'SuperAdmin' : 'Sales and Purchase');
        status = LoadingView(message: 'Loading ${view.$1 == 'Overview' ? designation : view.$1} data…');
      }
      // The punch card does not wait for the figures, as on the web.
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: DashboardPunchCard(key: _punchCard, padding: const EdgeInsets.fromLTRB(14, 14, 14, 0)),
          ),
          SliverFillRemaining(hasScrollBody: false, child: status),
        ],
      );
    }
    final c = context.panel;
    final blocks = _blocks(data, view, p);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        // Pull down to refresh works even when a short view fits the screen.
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
        children: [
          _Header(
            name: user.fullName,
            // The date filter drives the figures drawn here.
            rangeLabel: screen == null ? _rangeLabel(_preset, _range) : null,
            onRange: _pickRange,
            view: view,
            onView: onView,
          ),
          // A slim progress bar while a newly picked range loads.
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _switching
                ? Padding(
                    key: const ValueKey('loading'),
                    padding: const EdgeInsets.fromLTRB(0, 7, 0, 6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        color: c.action,
                        backgroundColor: c.action.withValues(alpha: 0.15),
                      ),
                    ),
                  )
                : const SizedBox(key: ValueKey('idle'), height: 16),
          ),
          // The web's EmployeePunchCard, between the header and the figures.
          DashboardPunchCard(key: _punchCard),
          // The figures dim while new ones load; a new view fades and slides
          // in block by block.
          AnimatedOpacity(
            opacity: _switching ? 0.35 : 1,
            duration: const Duration(milliseconds: 250),
            child: IgnorePointer(
              ignoring: _switching,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (current, previous) =>
                    Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
                child: Column(
                  key: ValueKey(view.$1),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, block) in blocks.indexed)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                        child: _Reveal(
                          delay: Duration(milliseconds: 90 * i),
                          child: block,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _blocks(Json d, _View view, Permissions p) {
    // TEMPORARY demo scope: this module is not open yet.
    if (!_viewLive(view)) {
      return [_Panel(title: view.$1, empty: 'Coming soon — available in an upcoming update')];
    }
    return switch (view.$1) {
      'Documents' => _documents(d),
      'Lab Management' => _lab(d),
      _ => _overview(d, p),
    };
  }

  // ─── Overview ───────────────────────────────────────────────────────────────

  List<Widget> _overview(Json d, Permissions p) {
    final s = asJson(d['overviewSummary'] ?? d['superAdminSummary']);
    final sp = asJson(d['salesPurchase']);
    final ch = asJson(sp['charts']);
    final revenue = asJsonList(s['monthlyRevenueTrend'] ?? ch['monthlyRevenueTrend']);
    final leads = asJsonList(s['monthlyLeadsTrend'] ?? ch['monthlyLeadsTrend']);
    final sources = [...asJsonList(s['leadsBySource'] ?? ch['leadsBySource'])]
      ..sort((a, b) => numOr(b, const ['value', 'leads']).compareTo(numOr(a, const ['value', 'leads'])));
    final orderStatus = asJsonList(ch['ordersByStatus']);
    final topCustomers = asJsonList(s['topCustomers'] ?? asJson(sp['tables'])['topCustomers']);
    final activity = asJsonList(s['recentActivity']);

    // One card per module the user may open, as on the web.
    final allowed = _allowedModules;
    num kpi(String section, String key) => numOr(asJson(asJson(d[section])['kpis']), [key]);
    final cards = <(String, String, num, String, IconData, String)>[
      (
        ModuleKeys.crm,
        'CRM & Sales',
        kpi('salesPurchase', 'totalLeads'),
        'Leads',
        Icons.person_add_alt_outlined,
        '/staff/crm',
      ),
      (
        ModuleKeys.orders,
        'Order Management',
        kpi('salesPurchase', 'totalOrders'),
        'Orders',
        Icons.shopping_cart_outlined,
        '/staff/orders/dashboard',
      ),
      (
        ModuleKeys.vendors,
        'Vendor Management',
        kpi('vendor', 'totalVendors'),
        'Vendors',
        Icons.storefront_outlined,
        '/staff/vendors',
      ),
      (
        ModuleKeys.website,
        'Website Management',
        kpi('website', 'totalProducts'),
        'Products',
        Icons.shopping_bag_outlined,
        '/staff/website/products',
      ),
      (
        ModuleKeys.inventory,
        'Inventory Management',
        kpi('inventory', 'totalItems'),
        'Items',
        Icons.grid_view_outlined,
        '/staff/inventory',
      ),
      (
        ModuleKeys.vehicles,
        'Vehicle Management',
        kpi('vehicles', 'totalVehicles'),
        'Vehicles',
        Icons.directions_car_outlined,
        '/staff/vehicles',
      ),
      (ModuleKeys.hr, 'HR Management', kpi('hr', 'totalEmployees'), 'Employees', Icons.groups_outlined, '/staff/hr'),
      (
        ModuleKeys.accounts,
        'Account Management',
        kpi('accounts', 'paidOrdersCount'),
        'Paid invoices',
        Icons.account_balance_wallet_outlined,
        '/staff/accounts/manage',
      ),
      (
        ModuleKeys.documents,
        'Documents',
        kpi('reports', 'totalDocuments'),
        'Documents',
        Icons.folder_open_outlined,
        '/staff/documents',
      ),
      (
        ModuleKeys.planning,
        'Architect & Planning',
        kpi('planning', 'totalPlanningLeads'),
        'Planning leads',
        Icons.architecture_outlined,
        '/staff/planning/leads',
      ),
      (
        ModuleKeys.lab,
        'Lab Management',
        kpi('lab', 'totalTestsScheduled'),
        'Tests scheduled',
        Icons.science_outlined,
        '/staff/lab',
      ),
      (
        ModuleKeys.userRoles,
        'User Management',
        kpi('userManagement', 'totalUsers'),
        'Staff users',
        Icons.shield_outlined,
        '/staff/users',
      ),
    ]
        // Modules hidden from the menu (hiddenMenuModules) get no card either.
        .where((card) => !hiddenMenuModules.contains(card.$1))
        .where((card) => p.isSuperAdmin || p.hasAccess(card.$1) || allowed.contains(card.$1))
        .toList();

    return [
      if (cards.isNotEmpty)
        _KpiGrid(
          kpis: [
            for (final (i, (module, title, value, subtitle, icon, route)) in cards.indexed)
              _Kpi(
                title,
                value,
                subtitle: subtitle,
                icon: icon,
                color: _cardColors[i % _cardColors.length],
                route: route,
                soon: !DemoScope.isLive(module),
              ),
          ],
        ),
      _Panel(
        title: 'Revenue & collections',
        subtitle: 'Invoiced vs collected, last 6 months',
        legend: const [('Invoiced', _C.brand), ('Collected', _C.green)],
        empty: revenue.isEmpty ? 'No monthly order records yet' : null,
        child: _AreaChart(
          labels: [
            for (final r in revenue) str(r, const ['month']),
          ],
          series: [
            (
              'Invoiced',
              [
                for (final r in revenue) numOr(r, const ['revenue']).toDouble(),
              ],
              _C.brand,
            ),
            (
              'Collected',
              [
                for (final r in revenue) numOr(r, const ['collected']).toDouble(),
              ],
              _C.green,
            ),
          ],
        ),
      ),
      _Panel(
        title: 'Lead intake',
        subtitle: 'New leads per month',
        empty: leads.isEmpty ? 'No lead records yet' : null,
        child: _BarChart(
          labels: [
            for (final l in leads) str(l, const ['month']),
          ],
          values: [
            for (final l in leads) numOr(l, const ['leads', 'value']).toDouble(),
          ],
          color: _C.blue,
        ),
      ),
      _Panel(
        title: 'Orders by status',
        subtitle: 'Active and fulfilled sales orders',
        link: ('View orders', '/staff/orders'),
        empty: orderStatus.isEmpty ? 'No order status records' : null,
        child: _Donut(data: orderStatus),
      ),
      _Panel(
        title: 'Lead sources',
        subtitle: 'Where inquiries come from',
        link: ('View leads', '/staff/leads'),
        empty: sources.isEmpty ? 'No lead source records' : null,
        child: _HBars(data: sources, multiColor: true, labelOf: _sourceLabel, unit: 'inquiries'),
      ),
      _Panel(
        title: 'Top clients',
        subtitle: 'Ranked by total order value',
        link: ('View all', '/staff/customers'),
        flush: true,
        child: _Records(rows: topCustomers, empty: 'No customer orders yet', builder: _clientRow),
      ),
      _Panel(
        title: 'Recent activity',
        subtitle: 'Orders, leads and dispatches',
        empty: activity.isEmpty ? 'No recent activity' : null,
        flush: true,
        child: _Records(
          rows: activity,
          maxHeight: 304,
          scrollableAfter: 4,
          builder: (a) => _ActivityRow(item: a),
        ),
      ),
    ];
  }

  // ─── Documents ──────────────────────────────────────────────────────────────

  List<Widget> _documents(Json d) {
    final r = asJson(d['reports']);
    final k = asJson(r['kpis']);
    final byCategory = asJsonList(asJson(r['charts'])['documentsByCategory']);
    return [
      _KpiGrid(
        kpis: [
          _Kpi(
            'Hub documents',
            numOr(k, const ['totalDocuments']),
            subtitle: 'Organized records',
            icon: Icons.folder_open_outlined,
            color: _C.sky,
            route: '/staff/documents',
          ),
          _Kpi(
            'Staff reports',
            numOr(k, const ['totalStaffReports']),
            subtitle: 'Department audit logs',
            icon: Icons.description_outlined,
            color: _C.green,
            route: '/staff/documents',
          ),
          _Kpi(
            'Fleet directory',
            numOr(k, const ['totalVehicles']),
            subtitle: '${_raw(numOr(k, const ['activeVehicles']))} active',
            icon: Icons.directions_car_outlined,
            color: _C.brand,
            route: '/staff/vehicles/dashboard',
          ),
          _Kpi(
            'Active fleet',
            numOr(k, const ['activeVehicles']),
            subtitle: 'Operational vehicles',
            icon: Icons.check_circle_outline_rounded,
            color: _C.green,
            route: '/staff/vehicles',
          ),
        ],
      ),
      _Panel(
        title: 'Documents by category',
        empty: byCategory.isEmpty ? 'No categorised documents yet' : null,
        child: _HBars(data: byCategory, color: _C.sky, unit: 'documents'),
      ),
      _Panel(
        title: 'Recent documents',
        flush: true,
        child: _Records(
          rows: asJsonList(asJson(r['tables'])['recentDocuments']),
          builder: (doc) => _RecordTile(
            title: str(doc, const ['title'], '—'),
            lines: [
              [
                str(doc, const ['documentType']),
                Fmt.date(dateOrNull(doc, const ['createdAt'])),
              ].where((x) => x.isNotEmpty).join(' · '),
            ],
            tags: [
              _Tag(str(doc, const ['category'], 'General'), 'blue'),
            ],
          ),
        ),
      ),
    ];
  }

  // ─── Lab Management ─────────────────────────────────────────────────────────

  List<Widget> _lab(Json d) {
    final k = asJson(asJson(d['lab'])['kpis']);
    final passRate = numOr(k, const ['qualityPassRate']);
    return [
      _KpiGrid(
        kpis: [
          _Kpi(
            'Laboratory tasks',
            numOr(k, const ['totalTestsScheduled']),
            subtitle: 'Work orders scheduled',
            icon: Icons.science_outlined,
            color: _C.red,
            route: '/staff/lab',
          ),
          _Kpi(
            'Tests completed',
            numOr(k, const ['testsCompleted']),
            subtitle: 'Analysis completed',
            icon: Icons.check_circle_outline_rounded,
            color: _C.green,
            route: '/staff/lab',
          ),
          _Kpi(
            'Pending tasks',
            numOr(k, const ['pendingAnalysis']),
            subtitle: 'Currently in lab',
            icon: Icons.schedule_rounded,
            color: _C.amber,
            route: '/staff/lab',
          ),
          _Kpi(
            'Compliance rate',
            passRate == 0 ? 100 : passRate,
            format: _percent,
            subtitle: 'Batch verification',
            icon: Icons.verified_user_outlined,
            color: _C.blue,
            route: '/staff/lab',
          ),
        ],
      ),
      const _Panel(title: 'Quality control queue', empty: 'No inspection tasks are queued right now'),
    ];
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// List rows (the web's tables)
// ═══════════════════════════════════════════════════════════════════════════

Widget _clientRow(Json r) {
  final name = str(r, const ['name'], 'Customer');
  final orders = numOr(r, const ['ordersCount']);
  return _RecordTile(
    leading: _Initials((name.length > 2 ? name.substring(0, 2) : name).toUpperCase()),
    title: name,
    tags: [_Tag('${_raw(orders == 0 ? 1 : orders)} orders')],
    meta: _money(numOr(r, const ['totalSpent'])),
  );
}

/// One row of the "Recent activity" feed (formatActivityItem on the web).
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.item});
  final Json item;

  static (IconData, Color) _moduleStyle(String module) => switch (module) {
    'CRM Leads' => (Icons.person_add_alt_outlined, _C.blue),
    'Dispatch' => (Icons.local_shipping_outlined, _C.cyan),
    _ => (Icons.shopping_cart_outlined, _C.brand),
  };

  (String, String) _text() {
    final a = item;
    var title = str(a, const ['title'], 'Activity Update');
    var desc = str(a, const ['description']);
    final customer = str(a, const ['customerName']);
    if (customer.isNotEmpty && customer != 'New Lead') {
      final code = str(a, const ['leadId', 'orderNumber']);
      title = '$customer${code.isEmpty ? '' : ' · #$code'}';
    } else if (title.contains('Lead #-:')) {
      final cleaned = title.replaceFirst(RegExp(r'Lead\s*#[-—]:\s*', caseSensitive: false), '').trim();
      title = cleaned.isNotEmpty && cleaned.toLowerCase() != 'new lead'
          ? cleaned
          : str(a, const ['name'], 'New Lead Inquiry');
    }
    if (desc.isEmpty || desc == 'Inquiry') {
      final source = str(a, const ['source']);
      desc = [
        source.isEmpty ? 'New Inquiry' : '${source[0].toUpperCase()}${source.substring(1)} Inquiry',
        str(a, const ['location', 'district']),
        str(a, const ['phone', 'mobile']),
      ].where((x) => x.isNotEmpty).join(' • ');
    }
    return (title, desc);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final (icon, color) = _moduleStyle(str(item, const ['module']));
    final (title, desc) = _text();
    final badge = str(item, const ['badge']);
    final amount = numOrNull(item, const ['amount']);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                ),
                Text(
                  desc,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (badge.isNotEmpty) _Tag(badge, str(item, const ['badgeColor'], 'default')),
              const SizedBox(height: 4),
              Text(
                _fromNow(dateOrNull(item, const ['timestamp'])),
                style: AppFonts.panel(size: 10.5, color: c.textSubtle),
              ),
              if (amount != null)
                Text(
                  _money(amount),
                  style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// antd `<Tag color=…>` → a pill in the same colour.
class _Tag extends StatelessWidget {
  const _Tag(this.label, [this.color = 'default']);
  final String label;
  final String color;

  static Color? _antd(String color) => switch (color) {
    'green' || 'success' => const Color(0xFF16A34A),
    'blue' || 'processing' => _C.blue,
    'red' || 'error' => _C.red,
    'orange' || 'warning' => _C.brand,
    'purple' => _C.violet,
    'cyan' => _C.cyan,
    'gold' => _C.amber,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => Pill(label, color: _antd(color) ?? context.panel.textMuted, dense: true);
}

class _Initials extends StatelessWidget {
  const _Initials(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return CircleAvatar(
      radius: 16,
      backgroundColor: c.actionLight,
      child: Text(
        text,
        style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: c.action),
      ),
    );
  }
}

/// A list of rows inside a panel, or its empty message.
class _Records extends StatelessWidget {
  const _Records({
    required this.rows,
    required this.builder,
    this.empty = 'No records yet',
    this.maxHeight,
    this.scrollableAfter = 4,
  });
  final List<Json> rows;
  final Widget Function(Json row) builder;
  final String empty;
  final double? maxHeight;
  final int scrollableAfter;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _Empty(text: empty);
    final c = context.panel;
    if (maxHeight != null) {
      return _ScrollableRecords(
        rows: rows,
        builder: builder,
        maxHeight: maxHeight!,
        showScrollbar: rows.length > scrollableAfter,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, indent: 16, endIndent: 16, color: c.borderSubtle),
          builder(rows[i]),
        ],
      ],
    );
  }
}

class _ScrollableRecords extends StatefulWidget {
  const _ScrollableRecords({
    required this.rows,
    required this.builder,
    required this.maxHeight,
    required this.showScrollbar,
  });

  final List<Json> rows;
  final Widget Function(Json row) builder;
  final double maxHeight;
  final bool showScrollbar;

  @override
  State<_ScrollableRecords> createState() => _ScrollableRecordsState();
}

class _ScrollableRecordsState extends State<_ScrollableRecords> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      child: Scrollbar(
        controller: _controller,
        thumbVisibility: widget.showScrollbar,
        child: ListView.separated(
          controller: _controller,
          shrinkWrap: true,
          primary: false,
          padding: EdgeInsets.zero,
          itemCount: widget.rows.length,
          separatorBuilder: (_, _) => Divider(height: 1, indent: 16, endIndent: 16, color: c.borderSubtle),
          itemBuilder: (_, i) => widget.builder(widget.rows[i]),
        ),
      ),
    );
  }
}

/// A table row on the web, as a list row: bold key, detail lines, tags and
/// an amount.
class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.title, this.lines = const [], this.meta, this.tags = const [], this.leading});

  final String title;
  final List<String> lines;
  final String? meta;
  final List<Widget> tags;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final shown = lines.where((l) => l.trim().isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 10)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                for (final line in shown)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12.5, color: c.textMuted),
                    ),
                  ),
                if (tags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(spacing: 6, runSpacing: 4, children: tags),
                  ),
              ],
            ),
          ),
          if (meta != null) ...[
            const SizedBox(width: 10),
            Text(
              meta!,
              style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ],
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Header — greeting, live indicator, date filter and dashboard picker
// (pull down to refresh)
// ═══════════════════════════════════════════════════════════════════════════

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.rangeLabel,
    required this.onRange,
    required this.view,
    required this.onView,
  });

  final String name;

  /// The date filter's label; null hides the filter.
  final String? rangeLabel;
  final VoidCallback onRange;
  final _View view;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final hour = DateTime.now().hour;
    final greet = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    final trimmedName = name.trim();
    final greeting = trimmedName.isEmpty ? '$greet 👋' : '$greet, $trimmedName 👋';
    final range = rangeLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            greeting,
            maxLines: 1,
            softWrap: false,
            style: AppFonts.panel(size: 24, weight: FontWeight.w800, color: c.textPrimary, height: 1.2),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              'Live',
              style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: const Color(0xFF16A34A)),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                DateFormat('EEEE, dd MMMM yyyy').format(DateTime.now()),
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 13.5, color: c.textMuted),
              ),
            ),
          ],
        ),
        if (range != null || onView != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (range != null)
                _HeaderButton(
                  icon: Icons.calendar_today_outlined,
                  label: range,
                  trailing: Icons.keyboard_arrow_down_rounded,
                  background: c.isDark ? c.primary : const Color(0xFF1E3A8A),
                  foreground: Colors.white,
                  onTap: onRange,
                ),
              if (onView != null) _ViewButton(view: view, onTap: onView),
            ],
          ),
        ],
      ],
    );
  }
}

/// The dashboard picker button ("Overview ▾").
class _ViewButton extends StatelessWidget {
  const _ViewButton({required this.view, required this.onTap});
  final _View view;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return _HeaderButton(
      icon: view.$3,
      label: view.$1,
      trailing: onTap == null ? null : Icons.keyboard_arrow_down_rounded,
      background: c.bgCard,
      foreground: c.textPrimary,
      border: c.border,
      iconColor: c.primary,
      onTap: onTap,
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.trailing,
    this.border,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final IconData? trailing;
  final Color background;
  final Color foreground;
  final Color? border;
  final Color? iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: border == null ? null : Border.all(color: border!),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // A new choice pops its icon in and rolls its label up while
              // the button eases to its new width.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: Icon(icon, key: ValueKey(icon), size: 17, color: iconColor ?? foreground),
              ),
              const SizedBox(width: 7),
              // A long label (a custom date range) shortens rather than overflows.
              Flexible(
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    layoutBuilder: (current, previous) =>
                        Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
                    transitionBuilder: (child, animation) {
                      // The new label comes up from below; the old one leaves upwards.
                      final incoming = child.key == ValueKey(label);
                      return ClipRect(
                        child: SlideTransition(
                          position: Tween(
                            begin: Offset(0, incoming ? 0.9 : -0.9),
                            end: Offset.zero,
                          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                          child: FadeTransition(opacity: animation, child: child),
                        ),
                      );
                    },
                    child: Text(
                      label,
                      key: ValueKey(label),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: foreground),
                    ),
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 4),
                Icon(trailing, size: 18, color: foreground.withValues(alpha: 0.8)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> _pickFromSheet<T>(
  BuildContext context, {
  required String title,
  required T current,
  required List<(T, String, IconData)> options,
  bool Function(T value)? soon,
}) {
  return showModalBottomSheet<T>(
    context: context,
    builder: (ctx) {
      final c = ctx.panel;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final (value, label, icon) in options)
                    ListTile(
                      leading: Icon(icon, color: value == current ? c.action : c.textMuted),
                      title: Text(
                        label,
                        style: AppFonts.panel(
                          size: 14.5,
                          weight: value == current ? FontWeight.w700 : FontWeight.w500,
                          color: value == current ? c.action : c.textPrimary,
                        ),
                      ),
                      trailing: value == current
                          ? Icon(Icons.check_rounded, color: c.action)
                          : (soon?.call(value) ?? false)
                          ? Pill('Soon', color: c.action, dense: true)
                          : null,
                      onTap: () => Navigator.pop(ctx, value),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// The web's date filter: the presets with the dates each covers, and for
/// Custom a From / To pair applied together. Pops (preset, custom range).
class _RangeSheet extends StatefulWidget {
  const _RangeSheet({required this.preset, required this.custom});
  final _Preset preset;
  final DateTimeRange? custom;

  @override
  State<_RangeSheet> createState() => _RangeSheetState();
}

class _RangeSheetState extends State<_RangeSheet> {
  late _Preset _picked = widget.preset;
  late DateTime? _from = widget.preset == _Preset.custom ? widget.custom?.start : null;
  late DateTime? _to = widget.preset == _Preset.custom ? widget.custom?.end : null;

  static final _short = DateFormat('dd MMM');
  static final _field = DateFormat('dd-MM-yyyy');

  bool get _canApply => _from != null && _to != null && !_startOfDay(_to!).isBefore(_startOfDay(_from!));

  /// Picks the From or To date; no future dates, and To not before From.
  Future<void> _pickDate({required bool from}) async {
    final today = DateTime.now();
    final first = from ? DateTime(2000) : (_from ?? DateTime(2000));
    var initial = (from ? _from : _to) ?? today;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(today)) initial = today;
    final picked = await showDatePicker(context: context, firstDate: first, lastDate: today, initialDate: initial);
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _from = picked;
        if (_to != null && _to!.isBefore(picked)) _to = null;
      } else {
        _to = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget dateField(String label, DateTime? value, {required bool from}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: () => _pickDate(from: from),
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            label: Text(value == null ? 'Select date' : _field.format(value)),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
          ),
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                'Date range',
                style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            for (final preset in _Preset.values)
              Builder(
                builder: (context) {
                  final on = preset == _picked;
                  final range = preset == _Preset.custom ? null : _presetRange(preset);
                  return ListTile(
                    leading: Icon(
                      preset == _Preset.custom ? Icons.date_range_outlined : Icons.calendar_today_outlined,
                      color: on ? c.action : c.textMuted,
                    ),
                    title: Text(
                      _presetLabels[preset]!,
                      style: AppFonts.panel(
                        size: 14.5,
                        weight: on ? FontWeight.w700 : FontWeight.w500,
                        color: on ? c.action : c.textPrimary,
                      ),
                    ),
                    trailing: range == null
                        ? null
                        : Text(
                            preset == _Preset.today
                                ? _short.format(range.start)
                                : '${_short.format(range.start)} – ${_short.format(range.end)}',
                            style: AppFonts.panel(size: 12.5, color: c.textMuted),
                          ),
                    onTap: () => preset == _Preset.custom
                        ? setState(() => _picked = preset)
                        : Navigator.pop(context, (preset, null)),
                  );
                },
              ),
            if (_picked == _Preset.custom)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        dateField('From Date', _from, from: true),
                        const SizedBox(width: 12),
                        dateField('To Date', _to, from: false),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _canApply
                              ? () => Navigator.pop(context, (_Preset.custom, DateTimeRange(start: _from!, end: _to!)))
                              : null,
                          child: const Text('Apply'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else
              const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// KPI tiles — title, icon, figure and a footer line, like the web's `Kpi`
// ═══════════════════════════════════════════════════════════════════════════

class _Kpi {
  const _Kpi(
    this.title,
    this.value, {
    this.format,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.route,
    this.soon = false,
  });

  final String title;
  final num value;

  /// How [value] is written (whole numbers by default).
  final String Function(num value)? format;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String? route;

  /// The module is outside the demo scope: "Coming soon" in place of the figure.
  final bool soon;
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.kpis});
  final List<_Kpi> kpis;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth > 600 ? 3 : 2;
        const gap = 10.0;
        // Rows of equal-height tiles, like the web grid.
        return Column(
          children: [
            for (var start = 0; start < kpis.length; start += cols) ...[
              if (start > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = start; i < start + cols; i++) ...[
                      if (i > start) const SizedBox(width: gap),
                      Expanded(child: i < kpis.length ? _KpiCard(kpi: kpis[i]) : const SizedBox()),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.kpi});
  final _Kpi kpi;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final route = kpi.route;
    Widget figure(String text) => Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: AppFonts.panel(size: 22, weight: FontWeight.w800, color: c.textPrimary, height: 1.15),
    );
    return Material(
      color: c.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.borderCard),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: route == null ? null : () => _open(context, route),
        child: Stack(
          children: [
            // The soft glow in the corner of the web tile.
            Positioned(
              top: -30,
              right: -30,
              child: Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [kpi.color.withValues(alpha: 0.18), kpi.color.withValues(alpha: 0)],
                    stops: const [0, 0.7],
                  ),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(height: 3, color: kpi.color.withValues(alpha: kpi.soon ? 0.35 : 0.85)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              kpi.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textMuted),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: kpi.color.withValues(alpha: c.isDark ? 0.2 : 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(kpi.icon, size: 15, color: kpi.color),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (kpi.soon)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Pill('Coming soon', color: c.action, dense: true),
                        )
                      else
                        _CountUp(value: kpi.value, builder: (v) => figure((kpi.format ?? _raw)(v))),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              kpi.soon ? 'In an upcoming update' : kpi.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 12, color: c.textMuted),
                            ),
                          ),
                          if (route != null) Icon(Icons.arrow_forward_rounded, size: 14, color: c.textSubtle),
                        ],
                      ),
                    ],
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

// ═══════════════════════════════════════════════════════════════════════════
// Panels and charts
// ═══════════════════════════════════════════════════════════════════════════

/// The web's `Panel`: title, subtitle, a link on the right, and its body or
/// the empty message. [flush] bodies (lists) run edge to edge.
class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    this.subtitle,
    this.link,
    this.legend = const [],
    this.empty,
    this.flush = false,
    this.child,
  });

  final String title;
  final String? subtitle;

  /// (label, route).
  final (String, String)? link;
  final List<(String, Color)> legend;
  final String? empty;
  final bool flush;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final link = this.link;
    return Material(
      color: c.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.borderCard),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppFonts.panel(size: 16.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      if (subtitle != null) Text(subtitle!, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                    ],
                  ),
                ),
                if (link != null)
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _open(context, link.$2),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        link.$1,
                        style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.primary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (legend.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Wrap(
                spacing: 14,
                children: [
                  for (final (label, color) in legend)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          label,
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          if (empty != null)
            _Empty(text: empty!)
          else
            Padding(
              padding: flush ? const EdgeInsets.only(top: 6, bottom: 4) : const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: child ?? const SizedBox(),
            ),
        ],
      ),
    );
  }
}

/// The web's empty state (antd `Empty`): a faint tray and the message.
class _Empty extends StatelessWidget {
  const _Empty({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 24),
      child: Column(
        children: [
          Icon(Icons.inbox_outlined, size: 40, color: c.textSubtle.withValues(alpha: 0.55)),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 13, color: c.textMuted),
          ),
        ],
      ),
    );
  }
}

/// The web's `DonutPanel`: a ring of the shares and a legend with each value
/// and its percentage. Tapping (or hovering) a slice or its legend row lifts
/// the slice and shows its value, name and share in the ring.
class _Donut extends StatefulWidget {
  const _Donut({required this.data});
  final List<Json> data;

  @override
  State<_Donut> createState() => _DonutState();
}

class _DonutState extends State<_Donut> {
  int? _selected;

  void _select(int? i) {
    if (i != _selected) setState(() => _selected = i);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final data = widget.data;
    final values = [
      for (final d in data) numOr(d, const ['value']).toDouble(),
    ];
    final colors = [
      for (var i = 0; i < data.length; i++) _hex(data[i]['color']) ?? _chartColors[i % _chartColors.length],
    ];
    final names = [
      for (final d in data) str(d, const ['name'], '—'),
    ];
    final total = values.fold<double>(0, (a, b) => a + b);
    return Column(
      children: [
        // A ring about as thick as the web's (inner radius ~2/3 of the outer).
        InteractiveDonut(
          size: 180,
          thickness: 27,
          valueFormat: _raw,
          slices: [
            for (var i = 0; i < data.length; i++) ChartSlice(names[i], values[i], colors[i]),
          ],
          selected: _selected,
          onSelected: _select,
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < data.length; i++)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _select(i),
            onHover: (on) => _select(on ? i : (_selected == i ? null : _selected)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: _selected == i ? c.bgMuted : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      names[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 13.5, color: c.textSecondary),
                    ),
                  ),
                  Text(
                    _raw(values[i]),
                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  SizedBox(
                    width: 46,
                    child: Text(
                      total > 0 ? '${(values[i] / total * 100).round()}%' : '0%',
                      textAlign: TextAlign.right,
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Horizontal bars with the label on the left and the count on the right —
/// the web's category `BarPanel` (lead sources, categories).
/// [multiColor] colours each bar like the web (its own colour, the lead
/// source colour, else the chart palette). Tapping (or hovering) a row shows
/// the web tooltip — the label, then "9 inquiries" — and the row's share.
class _HBars extends StatelessWidget {
  const _HBars({required this.data, this.color = _C.blue, this.multiColor = false, this.labelOf, this.unit = ''});
  final List<Json> data;
  final Color color;
  final bool multiColor;
  final String Function(String raw)? labelOf;

  /// What a bar counts, for its tooltip ("9 inquiries").
  final String unit;

  @override
  Widget build(BuildContext context) {
    final values = [
      for (final d in data) numOr(d, const ['value', 'leads', 'count']).toDouble(),
    ];
    final maxV = values.fold<double>(0, math.max);
    final total = values.fold<double>(0, (a, b) => a + b);
    Color colorAt(int i) {
      if (!multiColor) return color;
      final key = str(data[i], const ['name']).toLowerCase().trim();
      return _hex(data[i]['color']) ?? _sourceColors[key] ?? _chartColors[i % _chartColors.length];
    }

    String labelAt(int i) => (labelOf ?? (s) => s)(str(data[i], const ['name'], '—'));

    return Column(
      children: [
        for (var i = 0; i < data.length; i++)
          ChartTip(
            title: labelAt(i),
            rows: [
              ChartTipRow(unit.isEmpty ? _raw(values[i]) : '${_raw(values[i])} $unit', color: colorAt(i)),
              if (total > 0)
                ChartTipRow('${(values[i] / total * 100).round()}%', name: unit.isEmpty ? 'share' : 'of all $unit'),
            ],
            child: _row(context, i, labelAt(i), values[i], maxV, colorAt(i)),
          ),
      ],
    );
  }

  /// One bar row: label, track with the bar, count.
  Widget _row(BuildContext context, int i, String label, double value, double maxV, Color color) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  Container(
                    height: 18,
                    decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(6)),
                  ),
                  // Bars grow from the left, each a beat after the last.
                  TweenAnimationBuilder<double>(
                    tween: Tween(
                      begin: 0,
                      end: maxV <= 0 || value <= 0 ? 0 : math.max(6, constraints.maxWidth * value / maxV),
                    ),
                    duration: _motion(context, 650 + 70 * i),
                    curve: Curves.easeOutCubic,
                    builder: (context, width, _) => Container(
                      width: width,
                      height: 18,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [color.withValues(alpha: 0.75), color]),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          _CountUp(
            value: value,
            builder: (v) => Text(
              _raw(v),
              style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Revenue & collections — the web's two-series AreaChart (Invoiced vs
/// Collected): a ₹ value axis (₹1.25 L), month labels and, on tap, drag or
/// hover, a crosshair with the month and "₹1,23,456 Invoiced" / "Collected".
/// The panel heading carries the legend chips, as on the web.
class _AreaChart extends StatelessWidget {
  const _AreaChart({required this.labels, required this.series});
  final List<String> labels;

  /// (name, values, colour) of each series.
  final List<(String, List<double>, Color)> series;

  @override
  Widget build(BuildContext context) {
    return CartesianChart(
      labels: labels,
      kind: ChartKind.area,
      height: 220,
      series: [for (final (name, values, color) in series) ChartSeries(name, values, color)],
      valueFormat: _money,
      axisFormat: _compactMoney,
      showLegend: false,
    );
  }
}

/// Lead intake — the web's column chart: one bar per month with its count on
/// top, a whole-number value axis and, on tap or hover, the month and
/// "30 leads".
class _BarChart extends StatelessWidget {
  const _BarChart({required this.labels, required this.values, required this.color});
  final List<String> labels;
  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CartesianChart(
      labels: labels,
      height: 220,
      series: [ChartSeries('New leads', values, color)],
      valueFormat: _raw,
      showValues: true,
      tooltipRows: (i) => [
        ChartTipRow('${_raw(i < values.length ? values[i] : 0)} leads', name: 'New leads', color: color),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Motion — content reveals, counting numbers
// ═══════════════════════════════════════════════════════════════════════════

/// [ms] as a duration, or none when the platform asks for reduced motion.
Duration _motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

/// Fades its child in and slides it up into place after [delay].
class _Reveal extends StatefulWidget {
  const _Reveal({required this.delay, required this.child});

  final Duration delay;
  final Widget child;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  static const _run = Duration(milliseconds: 460);

  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.delay + _run);
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Interval(widget.delay.inMilliseconds / (widget.delay + _run).inMilliseconds, 1, curve: Curves.easeOutCubic),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, child) => Opacity(
        opacity: _progress.value,
        child: Transform.translate(offset: Offset(0, 18 * (1 - _progress.value)), child: child),
      ),
      child: widget.child,
    );
  }
}

/// Counts up to [value] when it first appears, and from the old value to the
/// new one when it changes. Whole numbers stay whole while counting.
class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.builder});

  final num value;
  final Widget Function(num value) builder;

  @override
  Widget build(BuildContext context) {
    final whole = value == value.roundToDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: _motion(context, 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => builder(v == value ? value : (whole ? v.round() : v)),
    );
  }
}
