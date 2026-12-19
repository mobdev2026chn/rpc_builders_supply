import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/app_user.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';

// CRM & Sales dashboard — live web component k1 (erp/crm-sales) and its
// per-module view builder PXe. Like the web it loads the raw lead / customer /
// order lists plus RFQs, companies, contacts and agents, and computes every
// KPI, chart and table on the device for the chosen period, "Module:" and
// employee.

/// `₹${Number(v).toLocaleString('en-IN')}` (the web's m1): Indian grouping,
/// up to three decimals.
String crmDashMoney(num v) => '₹${NumberFormat.decimalPattern('en_IN').format(v)}';

/// staffScope.js `$()` over the signed-in user: the Other Access people
/// (objects other than the user), as the web reads them.
List<Json> _otherAccessPeople(Json user) {
  final self = str(user, const ['_id', 'id']);
  final list = user['otherAccessUsers'];
  if (list is! List) return const [];
  return [
    for (final e in list)
      if (e is Map && str(asJson(e), const ['_id', 'id']) != self) asJson(e),
  ];
}

/// staffScope.js hasOtherAccess (`Jn`): at least one Other Access id.
bool crmDashHasOtherAccess(Json user) =>
    _otherAccessPeople(user).any((p) => str(p, const ['_id', 'id']).isNotEmpty);

/// staffScope.js otherAccessNames (`Gn`): fullName || name || email.
List<String> crmDashOtherAccessNames(Json user) => [
  for (final p in _otherAccessPeople(user))
    if (str(p, const ['fullName', 'name', 'email']).isNotEmpty) str(p, const ['fullName', 'name', 'email']),
];

/// Whether the web shows the "Employee:" select (super admin or Other Access);
/// otherwise it shows the "Assigned Leads View" tag.
bool crmDashCanPickEmployee(CrmUserScope scope) => scope.isSuperAdmin || crmDashHasOtherAccess(scope.user.raw);

/// The employee the web filters on when the select is hidden: the user's own
/// name (fullName || name), else email, else "My Queue".
String crmDashOwnEmployee(CrmUserScope scope) {
  if (scope.name.isNotEmpty) return scope.name;
  if (scope.email.trim().isNotEmpty) return scope.email.trim();
  return 'My Queue';
}

/// The web's "Module:" options.
const crmDashModules = <(String, String)>[
  ('all', 'All Modules'),
  ('leads', 'Lead Management'),
  ('customers', 'Customer Management'),
  ('rfqs', 'Customer RFQ'),
  ('companies', 'Company Management'),
  ('contacts', 'Contact Management'),
  ('agents', 'Agent Management'),
];

String crmDashModuleLabel(String id) => crmDashModules.where((m) => m.$1 == id).firstOrNull?.$2 ?? 'All Modules';

/// Value of the employee filter's "Unassigned" option.
const crmDashUnassigned = 'unassigned';

class CrmDashboardData {
  CrmDashboardData({
    required this.leads,
    required this.customers,
    required this.orders,
    this.rfqs = const [],
    this.companies = const [],
    this.companyStats,
    this.contactStats,
    this.additionalContacts = const [],
    this.agents = const [],
    this.agentsTotal,
  });
  final List<CrmLead> leads;
  final List<Json> customers;
  final List<Json> orders;

  // The "Module:" views (GET /rfqs, /companies?limit=5000, /companies/stats,
  // /contacts/stats, /contacts/additional?limit=5000, /agents?limit=5000&page=1).
  final List<Json> rfqs;
  final List<Json> companies;
  final Json? companyStats;
  final Json? contactStats;
  final List<Json> additionalContacts;
  final List<Json> agents;

  /// `total ?? stats.total` of GET /agents (the "Total Agents" KPI), when numeric.
  final int? agentsTotal;
}

enum DashPeriod { today, lastWeek, thisMonth, thisYear, custom }

class CrmDashboardScreen extends StatefulWidget {
  const CrmDashboardScreen({super.key});

  @override
  State<CrmDashboardScreen> createState() => _CrmDashboardScreenState();
}

class _CrmDashboardScreenState extends State<CrmDashboardScreen> {
  CrmDashboardData? _data;
  Object? _error;
  bool _loading = true;
  DashPeriod _period = DashPeriod.today;
  DateTimeRange? _custom;

  /// The "Employee:" select (super admin / Other Access only; otherwise the
  /// web pins it to the user's own name — see [crmDashOwnEmployee]).
  String _employee = 'all';
  String _module = 'all';
  int _page = 1;
  int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final repo = CrmCoreRepository.of(context);
    ApiClient? api;
    try {
      api = context.read<ApiClient>();
    } catch (_) {
      api = null; // no API client above (widget tests): the module views read 0
    }
    setState(() => _loading = true);
    try {
      // The web shows 0 when a list is forbidden or fails.
      Future<T?> soft<T>(Future<T> Function() f) async {
        try {
          return await f();
        } catch (_) {
          return null;
        }
      }

      Future<Json?> raw(String path, [Map<String, dynamic>? query]) async =>
          api == null ? null : soft(() async => asJson(await api!.get(path, query: query)));

      final results = await Future.wait<Object?>([
        repo.leads(),
        soft(repo.customers),
        soft(repo.orders),
        // Loaded for "All Modules" too, like the web.
        soft(repo.rfqs),
        raw('/companies', {'limit': 5000}),
        raw('/companies/stats'),
        raw('/contacts/stats'),
        raw('/contacts/additional', {'limit': 5000}),
        raw('/agents', {'limit': 5000, 'page': 1}),
      ]);
      if (!mounted) return;
      Json? statsOf(Object? res) {
        if (res is! Json) return null;
        final s = res['stats'];
        return s is Map ? asJson(s) : res; // `res?.stats || res`
      }

      final agentsRes = results[8] as Json?;
      final total = agentsRes?['total'] ?? asJson(agentsRes?['stats'])['total'];
      setState(() {
        _data = CrmDashboardData(
          leads: results[0] as List<CrmLead>,
          customers: results[1] as List<Json>? ?? const [],
          orders: results[2] as List<Json>? ?? const [],
          rfqs: results[3] as List<Json>? ?? const [],
          companies: listFrom(results[4], const ['companies']),
          companyStats: statsOf(results[5]),
          contactStats: statsOf(results[6]),
          additionalContacts: listFrom(results[7], const ['contacts']),
          agents: listFrom(results[8], const ['agents', 'data']),
          agentsTotal: total is num ? total.toInt() : null,
        );
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_data != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  CrmUserScope _scope({bool listen = true}) {
    final auth = listen ? context.watch<AuthController>() : context.read<AuthController>();
    final p = staffPermissions(context, listen: listen);
    return CrmUserScope(auth.user ?? AppUser.signedOut(SessionType.staff), isSuperAdmin: p.isSuperAdmin);
  }

  DateTimeRange get _range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = today.add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1));
    return switch (_period) {
      DashPeriod.today => DateTimeRange(start: today, end: end),
      DashPeriod.lastWeek => DateTimeRange(start: today.subtract(const Duration(days: 6)), end: end),
      DashPeriod.thisMonth => DateTimeRange(start: DateTime(now.year, now.month), end: end),
      DashPeriod.thisYear => DateTimeRange(start: DateTime(now.year), end: end),
      DashPeriod.custom => _custom ?? DateTimeRange(start: today, end: end),
    };
  }

  String _periodLabel(DashPeriod p) => switch (p) {
    DashPeriod.today => 'Today',
    DashPeriod.lastWeek => 'Last Week',
    DashPeriod.thisMonth => 'This Month',
    DashPeriod.thisYear => 'This Year',
    DashPeriod.custom => 'Custom',
  };

  static String _employeeLabel(String e) => switch (e) {
    'all' => 'All Employees',
    crmDashUnassigned => 'Unassigned',
    _ => e,
  };

  /// The web's date popover: presets with their ranges, and "Custom" with
  /// "Select from date" / "Select to date" + Cancel / Apply.
  Future<void> _pickPeriod() async {
    final res = await showModalBottomSheet<(DashPeriod, DateTimeRange?)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.panel.bgCard,
      builder: (_) => _DatePresetSheet(period: _period, custom: _custom, labelOf: _periodLabel),
    );
    if (res == null) return;
    setState(() {
      _period = res.$1;
      _page = 1;
      final r = res.$2;
      if (res.$1 == DashPeriod.custom && r != null) {
        _custom = DateTimeRange(
          start: DateTime(r.start.year, r.start.month, r.start.day),
          end: DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59, 999),
        );
      }
    });
  }

  Future<void> _pickModule() async {
    final v = await pickOne<String>(
      context,
      title: 'Module',
      options: [for (final m in crmDashModules) m.$1],
      selected: _module,
      labelOf: crmDashModuleLabel,
    );
    if (v != null) {
      setState(() {
        _module = v;
        _page = 1;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.crm,
      title: 'CRM & Sales Dashboard',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context) ? null : AppBar(
          title: const LiveTitle(Text('CRM & Sales Dashboard')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
            const NotificationBell(),
          ],
        ),
        body: _body(),
      ),
    );
  }

  Color _variantColor(String variant) {
    final c = context.panel;
    return switch (variant) {
      'navy' => c.primary,
      'orange' => const Color(0xFFEA580C),
      'purple' => const Color(0xFF7C3AED),
      'cyan' => const Color(0xFF0891B2),
      'blue' => const Color(0xFF2563EB),
      'green' => c.success,
      'amber' => const Color(0xFFD97706),
      'red' => c.danger,
      _ => c.textSecondary,
    };
  }

  Widget _body() {
    final data = _data;
    if (data == null) {
      if (_loading) return const LoadingView();
      return MessageView.error(_error ?? 'Error', onRetry: _load);
    }
    final scope = _scope();
    final showEmployeeFilter = crmDashCanPickEmployee(scope);
    final employee = showEmployeeFilter ? _employee : crmDashOwnEmployee(scope);
    final m = CrmDashboardMetrics.compute(data, scope: scope, range: _range, employee: employee);
    final view = m.view(_module);
    final c = context.panel;
    final employees = m.salesEmployees;
    final fmt = DateFormat('dd MMM yyyy');
    final r = _range;
    final table = view.table;
    // "All Modules" lists every executive; the module tables page by 10.
    final paged = _module != 'all' && table.rows.length > 10;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 32),
        children: [
          Text(
            'Track enquiries, converted leads, quotations, total sales value, and employee conversion performance.',
            style: AppFonts.panel(size: 12.5, color: c.textMuted, height: 1.35),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                DropdownFilterChip(
                  active: _period != DashPeriod.today,
                  label: _period == DashPeriod.today
                      ? 'Date: Today (${fmt.format(r.start)})'
                      : 'Date: ${_periodLabel(_period)}: ${fmt.format(r.start)} – ${fmt.format(r.end)}',
                  onTap: _pickPeriod,
                ),
                DropdownFilterChip(
                  active: _module != 'all',
                  label: 'Module: ${crmDashModuleLabel(_module)}',
                  onTap: _pickModule,
                ),
                if (showEmployeeFilter)
                  DropdownFilterChip(
                    active: _employee != 'all',
                    label: _employeeLabel(_employee),
                    onTap: () async {
                      final v = await pickOne<String>(
                        context,
                        title: 'Employee',
                        options: [
                          'all',
                          crmDashUnassigned,
                          ...employees.where((e) => e != 'all' && e != crmDashUnassigned),
                        ],
                        selected: _employee,
                        labelOf: _employeeLabel,
                      );
                      if (v != null) {
                        setState(() {
                          _employee = v;
                          _page = 1;
                        });
                      }
                    },
                  ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ],
            ),
          ),
          if (!showEmployeeFilter)
            Align(
              alignment: Alignment.centerLeft,
              child: Pill(
                'Assigned Leads View: ${str(scope.user.raw, const ['fullName'], 'My Queue')}',
                color: c.info,
              ),
            ),
          const SizedBox(height: 10),
          KpiGrid(
            tiles: [
              for (final k in view.kpis)
                CrmKpiCard(
                  title: k.label,
                  value: k.value,
                  subtext: k.helper,
                  icon: k.icon,
                  color: _variantColor(k.variant),
                  onTap: () => context.push(k.route),
                ),
            ],
          ),
          PanelSectionTitle(view.bar.title),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(view.bar.subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                const SizedBox(height: 8),
                BarRows(
                  labelWidth: 150,
                  data: [
                    for (var i = 0; i < view.bar.data.length; i++)
                      BarDatum(
                        view.bar.data[i].$1,
                        view.bar.data[i].$2,
                        view.bar.data[i].$3 ?? CrmMeta.palette[i % CrmMeta.palette.length],
                      ),
                  ],
                  // The web's Recharts bar chart draws empty axes with no message.
                  empty: '',
                ),
              ],
            ),
          ),
          PanelSectionTitle(view.pie.title),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(view.pie.subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                const SizedBox(height: 10),
                // The web colours every pie slice from its palette by index.
                DonutChart(
                  empty: '',
                  data: [
                    for (var i = 0; i < view.pie.data.length; i++)
                      BarDatum(
                        view.pie.data[i].$1,
                        view.pie.data[i].$2,
                        CrmMeta.palette[i % CrmMeta.palette.length],
                      ),
                  ],
                ),
              ],
            ),
          ),
          PanelSectionTitle(table.title),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(table.subtitle, style: AppFonts.panel(size: 12, color: c.textMuted, height: 1.35)),
          ),
          if (table.rows.isEmpty)
            CrmEmptyCard(table.empty, icon: table.people ? Icons.groups_outlined : Icons.inbox_outlined)
          else ...[
            for (final row in paged ? PagerBar.slice(table.rows, _page, _pageSize) : table.rows) ...[
              _TableRowCard(columns: table.columns, cells: row, person: table.people),
              const SizedBox(height: 8),
            ],
            if (paged)
              PagerBar(
                total: table.rows.length,
                page: _page,
                pageSize: _pageSize,
                sizes: const [10, 20, 50],
                onPage: (p) => setState(() => _page = p),
                onPageSize: (s) => setState(() {
                  _pageSize = s;
                  _page = 1;
                }),
              ),
          ],
          // The web shows the three link cards in a row under the table, with no heading.
          const SizedBox(height: 16),
          _QuickLink(
            icon: Icons.person_search_outlined,
            title: 'Customer Leads',
            subtitle: 'View and manage all lead records',
            onTap: () => context.push('/staff/leads'),
          ),
          _QuickLink(
            icon: Icons.account_tree_outlined,
            title: 'Lead Assignment Rules',
            subtitle: 'Configure workflow automation and employee routing',
            onTap: () => context.push('/staff/crm/lead-rules'),
          ),
          _QuickLink(
            icon: Icons.hub_outlined,
            title: 'Channel Integrations',
            subtitle: 'IndiaMART & Facebook webhook endpoints',
            onTap: () => context.push('/staff/settings?tab=integrations'),
          ),
        ],
      ),
    );
  }
}

// ─── Module views (KPI cards, bar chart, pie chart, table) ──────────────────

class DashKpi {
  const DashKpi(this.label, this.value, this.variant, this.icon, this.route, {this.helper});
  final String label;
  final String value;

  /// The web KpiCard variant (navy, orange, purple, cyan, blue, green, amber, red).
  final String variant;
  final IconData icon;
  final String route;
  final String? helper;
}

class DashChart {
  const DashChart(this.title, this.subtitle, this.data);
  final String title;
  final String subtitle;

  /// (label, value, colour — null takes the palette colour by index).
  final List<(String, num, Color?)> data;
}

class DashTable {
  const DashTable({
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.columns,
    required this.rows,
    this.people = false,
  });
  final String title;
  final String subtitle;
  final String empty;

  /// Column titles; the first is the row's heading on the mobile card.
  final List<String> columns;
  final List<List<String>> rows;

  /// Rows are sales executives (avatar + "Sales Executive").
  final bool people;
}

class DashView {
  const DashView({required this.kpis, required this.bar, required this.pie, required this.table});
  final List<DashKpi> kpis;
  final DashChart bar;
  final DashChart pie;
  final DashTable table;
}

class EmployeeRow {
  EmployeeRow(this.name, this.enquiries, this.quotations, this.converted, this.salesValue, {this.winRate = 0});
  final String name;
  final int enquiries;
  final int quotations;
  final int converted;
  final num salesValue;

  /// Computed like the web (converted ÷ (enquiries + converted customers)); the
  /// web table does not show it.
  final int winRate;
}

/// The dashboard numbers, computed like CrmSalesDashboard.jsx: the filtered
/// leads / customers / orders of the period, the converted count (customers
/// converted from a lead in the period + leads at Won / Converted / Order
/// Confirm) and the stage buckets, then one [DashView] per "Module:".
class CrmDashboardMetrics {
  CrmDashboardMetrics._(this.data, this.scope, this.range, this.employee);

  final CrmDashboardData data;
  final CrmUserScope scope;
  final DateTimeRange range;
  final String employee;

  /// Leads / customers / orders of the period after scope + employee filter.
  late List<CrmLead> leads;
  late List<Json> customers;
  late List<Json> orders;

  /// Customers converted from a lead in the period (conversion date in range).
  late List<Json> convertedCustomers;
  late int converted;
  late int quotations;
  late int newInquiries;
  late int followUp;
  late int lost;

  /// The employee filter options / rows of the "All" employee table.
  late List<String> salesEmployees;
  late List<EmployeeRow> employees;

  static const _barPalette = [
    Color(0xFF163B8A),
    Color(0xFFEA580C),
    Color(0xFFF59E0B),
    Color(0xFF10B981),
    Color(0xFF8B5CF6),
    Color(0xFF0284C7),
  ];

  static final _conversionRe = RegExp(
    'converted from lead|converted to customer|converted into customer|converted and removed',
    caseSensitive: false,
  );

  /// The web reads `lead.stage` (not `status`) for the buckets.
  static String stageOf(CrmLead l) => str(l.raw, const ['stage']);
  static bool isQuotation(String stage) => stage.contains('Quot') || stage.contains('Negotiate');
  static bool isNewStage(String stage) => stage == 'New' || stage == 'New Lead';
  static bool isFollowUp(String stage) => const {'Long Follow-up', 'Long Follow', 'New', 'New Lead'}.contains(stage);
  static bool isLost(String stage) => const {'Lost', 'Fake', 'Lost Lead'}.contains(stage);
  static bool isConvertedLead(CrmLead l) =>
      l.isConverted ||
      const {'Converted', 'Order Confirm', 'Won'}.contains(str(l.raw, const ['stage'])) ||
      str(l.raw, const ['status']) == 'Won';
  static String leadKey(CrmLead l) => str(l.raw, const ['leadId', '_id', 'id']);

  /// Empty or an "Agent: …" placeholder counts as unassigned.
  static bool isUnassignedName(String name) {
    final t = name.trim();
    return t.isEmpty || t.startsWith('Agent: ');
  }

  static bool matchesEmployee(String assignedTo, String employee) {
    if (employee.isEmpty || employee == 'all') return true;
    if (employee.trim().toLowerCase() == crmDashUnassigned) return isUnassignedName(assignedTo);
    return assignedTo.trim().toLowerCase() == employee.trim().toLowerCase();
  }

  static String assigneeOf(Json record) => str(record, const ['assignedTo']);
  static DateTime? customerDate(Json c) => dateOrNull(c, const ['customerDate', 'createdAt']);

  /// The earliest "converted …" activity log of a customer, else createdAt.
  static DateTime? conversionDate(Json customer) {
    DateTime? best;
    for (final log in asJsonList(customer['activityLogs'])) {
      if (!_conversionRe.hasMatch('${str(log, const ['action'])} ${str(log, const ['description'])}')) continue;
      final t = dateOrNull(log, const ['timestamp']);
      if (t != null && (best == null || t.isBefore(best))) best = t;
    }
    return best ?? dateOrNull(customer, const ['createdAt']);
  }

  /// Lead ids of [customers] plus the keys of the converted [leads].
  static Set<String> convertedKeys(Iterable<CrmLead> leads, Iterable<Json> customers) => {
    for (final cu in customers) str(cu, const ['leadId']),
    for (final l in leads)
      if (isConvertedLead(l)) leadKey(l),
  };

  /// `a || b || c || 0` over number fields.
  static num firstNum(Json j, List<String> keys) {
    for (final k in keys) {
      final v = numOrNull(j, [k]);
      if (v != null && v != 0 && !v.isNaN) return v;
    }
    return 0;
  }

  static num rfqValue(Json r) {
    final total = firstNum(r, const ['totalAmount']);
    if (total != 0) return total;
    return numOr(r, const ['subtotal']) + numOr(r, const ['totalGst']) + numOr(r, const ['negotiatedPrice']);
  }

  static String _plain(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Counts per key, most frequent first (stable), like the web's countBy.
  static List<(String, num, Color?)> countBy(
    Iterable<Json> rows,
    String Function(Json) keyOf,
    String fallback, {
    bool colored = false,
    int? take,
  }) {
    final counts = <String, int>{};
    for (final r in rows) {
      final k = keyOf(r).trim();
      final key = k.isEmpty ? fallback : k;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final order = counts.keys.toList();
    final list = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : order.indexOf(a.key).compareTo(order.indexOf(b.key));
      });
    final cut = take == null ? list : list.take(take).toList();
    return [
      for (var i = 0; i < cut.length; i++)
        (cut[i].key, cut[i].value, colored ? _barPalette[i % _barPalette.length] : null),
    ];
  }

  bool inRange(DateTime? d) {
    if (d == null) return false;
    final day = DateTime(d.year, d.month, d.day);
    return !day.isBefore(DateTime(range.start.year, range.start.month, range.start.day)) &&
        !day.isAfter(DateTime(range.end.year, range.end.month, range.end.day));
  }

  /// Scope check of the web (super admin, own / Other Access records; the
  /// "Unassigned" view skips it).
  bool _sees(Json record) =>
      employee == crmDashUnassigned ||
      scope.owns(assignedTo: assigneeOf(record), assignedToUserId: idOf(record['assignedToUser']));

  factory CrmDashboardMetrics.compute(
    CrmDashboardData data, {
    required CrmUserScope scope,
    required DateTimeRange range,
    required String employee,
  }) {
    final m = CrmDashboardMetrics._(data, scope, range, employee);

    m.leads = data.leads.where((l) {
      if (!m._sees(l.raw)) return false;
      return m.inRange(l.leadDate) && matchesEmployee(l.assignedTo, employee);
    }).toList();

    m.customers = data.customers.where((cu) {
      if (!m._sees(cu)) return false;
      return m.inRange(customerDate(cu)) && matchesEmployee(assigneeOf(cu), employee);
    }).toList();

    final emails = {
      for (final cu in m.customers) str(cu, const ['email']).toLowerCase(),
    }..remove('');
    final names = {
      for (final cu in m.customers) str(cu, const ['customerName', 'name']).toLowerCase(),
    }..remove('');
    m.orders = data.orders.where((o) {
      if (!m.inRange(dateOrNull(o, const ['orderDate', 'createdAt', 'date']))) return false;
      if (scope.isSuperAdmin) return true;
      // `order.customer` only (not customerName), like the web.
      return emails.contains(str(o, const ['customerEmail']).toLowerCase()) ||
          names.contains(str(o, const ['customer']).toLowerCase()) ||
          scope.owns(assignedTo: str(o, const ['assignedTo']), assignedToUserId: idOf(o['assignedToUser']));
    }).toList();

    m.convertedCustomers = data.customers.where((cu) {
      if (str(cu, const ['leadId']).isEmpty || !m._sees(cu)) return false;
      return m.inRange(conversionDate(cu) ?? customerDate(cu)) && matchesEmployee(assigneeOf(cu), employee);
    }).toList();
    m.converted = convertedKeys(m.leads, m.convertedCustomers).length;

    final stages = [for (final l in m.leads) stageOf(l)];
    m.quotations = stages.where(isQuotation).length;
    m.newInquiries = stages.where(isNewStage).length;
    m.followUp = stages.where(isFollowUp).length;
    m.lost = stages.where(isLost).length;

    // Super admin: every lead assignee, then converted customers' assignees
    // (first-seen order, unsorted). Others: own name + Other Access names.
    m.salesEmployees = scope.isSuperAdmin
        ? {
            for (final l in data.leads)
              if (l.assignedTo.isNotEmpty) l.assignedTo,
            for (final cu in data.customers)
              if (str(cu, const ['leadId']).isNotEmpty && assigneeOf(cu).isNotEmpty) assigneeOf(cu),
          }.toList()
        : {
            if (scope.name.isNotEmpty) scope.name,
            ...crmDashOtherAccessNames(scope.user.raw),
          }.toList();

    // Employee table: every lead / converted customer of the period per
    // assignee (no scope filter, like the web).
    m.employees = [
      for (final name in employee == 'all' ? m.salesEmployees : [employee])
        () {
          final unassigned = name == crmDashUnassigned;
          final emp = data.leads.where((l) => m.inRange(l.leadDate) && matchesEmployee(l.assignedTo, name)).toList();
          final conv = data.customers.where((cu) {
            if (str(cu, const ['leadId']).isEmpty) return false;
            return m.inRange(conversionDate(cu) ?? customerDate(cu)) && matchesEmployee(assigneeOf(cu), name);
          }).toList();
          final convertedCount = convertedKeys(emp, conv).length;
          final base = emp.length + conv.length;
          final ids = {for (final l in emp) l.id}..remove('');
          final value = data.orders
              .where((o) => ids.contains(str(o, const ['leadId', 'lead._id', 'lead'])))
              .fold<num>(0, (s, o) => s + firstNum(o, const ['total', 'amount']));
          return EmployeeRow(
            unassigned ? 'Unassigned' : name,
            emp.length,
            emp.where((l) => isQuotation(stageOf(l))).length,
            convertedCount,
            value,
            winRate: base > 0 ? math.min(100, (convertedCount / base * 100).round()) : 0,
          );
        }(),
    ];
    return m;
  }

  /// The KPI cards, charts and table of a "Module:" option.
  DashView view(String module) => switch (module) {
    'leads' => _leadsView(),
    'customers' => _customersView(),
    'rfqs' => _rfqsView(),
    'companies' => _companiesView(),
    'contacts' => _contactsView(),
    'agents' => _agentsView(),
    _ => _allView(),
  };

  List<(String, num, Color?)> get _pipeline => [
    ('Converted & Won', converted, const Color(0xFF10B981)),
    ('Quotations & Negotiation', quotations, const Color(0xFF163B8A)),
    ('New Inquiries', newInquiries, const Color(0xFFEA580C)),
    ('Follow-up Required', followUp, const Color(0xFFF59E0B)),
    ('Lost / Disqualified', lost, const Color(0xFFEF4444)),
  ];

  List<String> get _tableNames => employee == 'all' ? salesEmployees : [employee];
  static String _nameLabel(String name) => name == crmDashUnassigned ? 'Unassigned' : name;

  DashView _allView() {
    final rfqs = data.rfqs.where((r) {
      if (!_sees(r) || !matchesEmployee(assigneeOf(r), employee)) return false;
      return inRange(dateOrNull(r, const ['rfqDate', 'createdAt']));
    }).length;
    final companies = data.companies.where((co) {
      if (!matchesEmployee(str(co, const ['assignedToName']), employee)) return false;
      return inRange(dateOrNull(co, const ['createdAt']));
    }).length;
    final agents = data.agents.where((a) {
      final assigned = a['assignedUsers'] is List ? a['assignedUsers'] as List : const [];
      if (employee == crmDashUnassigned) {
        if (assigned.isNotEmpty) return false;
      } else if (employee != 'all') {
        final names = [
          for (final u in assigned)
            if (u is Map) str(asJson(u), const ['fullName', 'name', 'email']),
        ].where((s) => s.isNotEmpty);
        if (!matchesEmployee(str(a, const ['createdByName']), employee) &&
            !names.any((n) => matchesEmployee(n, employee))) {
          return false;
        }
      }
      return inRange(dateOrNull(a, const ['createdAt']));
    }).length;
    final contacts = data.additionalContacts.where((ct) => inRange(dateOrNull(ct, const ['createdAt']))).length;
    final sources = <String, int>{};
    for (final l in leads) {
      final s = str(l.raw, const ['source'], 'Direct');
      sources[s] = (sources[s] ?? 0) + 1;
    }
    return DashView(
      kpis: [
        DashKpi('Lead Count', _plain(leads.length), 'navy', Icons.person_add_alt_outlined, '/staff/leads'),
        DashKpi(
          'Customer Count',
          _plain(customers.length),
          'green',
          Icons.check_circle_outline_rounded,
          '/staff/customers',
        ),
        DashKpi('Company Count', _plain(companies), 'blue', Icons.account_balance_outlined, '/staff/companies'),
        DashKpi('RFQ Count', _plain(rfqs), 'orange', Icons.description_outlined, '/staff/rfqs'),
        DashKpi('Contact Count', _plain(leads.length + customers.length + contacts), 'cyan', RpcIcons.call, '/staff/contacts'),
        DashKpi('Agent Count', _plain(agents), 'purple', Icons.switch_account_outlined, '/staff/agents'),
      ],
      bar: DashChart('Sales Pipeline Stages', 'Distribution by pipeline stage', _pipeline),
      pie: DashChart(
        'Lead Sources',
        'Inbound channels distribution',
        [for (final e in sources.entries) (e.key, e.value, null)],
      ),
      table: DashTable(
        title: 'Employee Conversion & Performance Review',
        subtitle:
            'Performance breakdown by sales executive across inquiries, quotations, win rate, and total closed volume.',
        empty: 'No employee performance data available',
        columns: const ['Sales Executive', 'Enquiries', 'Quotations', 'Converted'],
        rows: [
          for (final e in employees)
            [
              e.name,
              '${e.enquiries}',
              '${e.quotations}',
              '${e.converted}',
            ],
        ],
        people: true,
      ),
    );
  }

  DashView _leadsView() {
    final existing = leads.where((l) => str(l.raw, const ['leadType']).toLowerCase() == 'existing').length;
    const route = '/staff/leads';
    return DashView(
      kpis: [
        DashKpi(
          'Total Leads',
          _plain(leads.length),
          'navy',
          Icons.person_add_alt_outlined,
          route,
          helper: 'Captured in selected period',
        ),
        DashKpi(
          'Current Leads',
          _plain(newInquiries),
          'orange',
          Icons.schedule_rounded,
          route,
          helper: 'Awaiting first action',
        ),
        DashKpi(
          'New Leads',
          _plain(leads.length - existing),
          'purple',
          Icons.person_add_alt_outlined,
          route,
          helper: 'New lead type count',
        ),
        DashKpi(
          'Existing Leads',
          _plain(existing),
          'cyan',
          Icons.groups_outlined,
          route,
          helper: 'Existing / repeat leads',
        ),
        DashKpi(
          'Quotations',
          _plain(quotations),
          'blue',
          Icons.description_outlined,
          route,
          helper: 'Quotation & negotiation stage',
        ),
        DashKpi(
          'Converted Leads',
          _plain(converted),
          'green',
          Icons.check_circle_outline_rounded,
          route,
          helper: 'Converted to customers',
        ),
      ],
      bar: DashChart('Lead Pipeline Stages', 'Distribution by lead stage in selected period', _pipeline),
      pie: DashChart(
        'Lead Sources',
        'Inbound channels distribution',
        countBy([for (final l in leads) l.raw], (j) => str(j, const ['source']), 'Direct'),
      ),
      table: DashTable(
        title: 'Lead Breakdown by Executive',
        subtitle: 'Lead counts across stages per sales executive',
        empty: 'No lead data available for the selected filters',
        columns: const ['Sales Executive', 'Total Leads', 'New', 'Quotations', 'Converted', 'Lost / Fake'],
        rows: [
          for (final name in _tableNames)
            () {
              final emp = data.leads.where((l) => matchesEmployee(l.assignedTo, name) && inRange(l.leadDate)).toList();
              final conv = data.customers.where((cu) {
                if (str(cu, const ['leadId']).isEmpty || !matchesEmployee(assigneeOf(cu), name)) return false;
                return inRange(conversionDate(cu) ?? customerDate(cu));
              });
              final stages = [for (final l in emp) stageOf(l)];
              return [
                _nameLabel(name),
                '${emp.length}',
                '${stages.where(isNewStage).length}',
                '${stages.where(isQuotation).length}',
                '${convertedKeys(emp, conv).length}',
                '${stages.where(isLost).length}',
              ];
            }(),
        ],
        people: true,
      ),
    );
  }

  DashView _customersView() {
    // Every customer in scope (all-time), and those added in the period.
    final all = data.customers.where((cu) => _sees(cu) && matchesEmployee(assigneeOf(cu), employee)).toList();
    final period = all.where((cu) => inRange(customerDate(cu))).toList();
    bool fromLead(Json cu) => str(cu, const ['leadId']).isNotEmpty;
    final fromLeads = period.where(fromLead).length;
    final direct = period.length - fromLeads;
    final revenue = orders.fold<num>(0, (s, o) => s + firstNum(o, const ['total', 'totalAmount', 'amount']));
    final names = employee == 'all'
        ? {
            ...salesEmployees,
            for (final cu in all)
              if (assigneeOf(cu).isNotEmpty) assigneeOf(cu),
          }.toList()
        : [employee];
    const route = '/staff/customers';
    return DashView(
      kpis: [
        DashKpi(
          'New Customers',
          _plain(period.length),
          'navy',
          Icons.switch_account_outlined,
          route,
          helper: 'Added in selected period',
        ),
        DashKpi(
          'Total Customers',
          _plain(all.length),
          'purple',
          Icons.groups_outlined,
          route,
          helper: 'Total registered accounts',
        ),
        DashKpi(
          'From Leads',
          _plain(fromLeads),
          'green',
          Icons.check_circle_outline_rounded,
          route,
          helper: 'Converted from leads in period',
        ),
        DashKpi(
          'Direct Customers',
          _plain(direct),
          'blue',
          Icons.person_add_alt_outlined,
          route,
          helper: 'Added directly in period',
        ),
        DashKpi(
          'Order Revenue',
          crmDashMoney(revenue),
          'amber',
          Icons.currency_rupee_rounded,
          '/staff/orders',
          helper: 'Customer orders',
        ),
      ],
      bar: DashChart(
        'Customers by District',
        'Top customer locations in selected period',
        countBy(period, (j) => str(j, const ['district', 'city']), 'Unspecified', colored: true, take: 6),
      ),
      pie: DashChart('Customer Acquisition', 'Converted leads vs direct onboarding', [
        if (fromLeads > 0) ('Converted from Lead', fromLeads, null),
        if (direct > 0) ('Direct Onboarding', direct, null),
      ]),
      table: DashTable(
        title: 'Customer Breakdown by Executive',
        subtitle: 'New and total customer accounts per executive',
        empty: 'No customer data available for the selected filters',
        columns: const ['Sales Executive', 'New (Period)', 'From Leads', 'Direct', 'Total Accounts'],
        rows: [
          for (final name in names)
            () {
              final total = all.where((cu) => matchesEmployee(assigneeOf(cu), name)).length;
              final added = period.where((cu) => matchesEmployee(assigneeOf(cu), name)).toList();
              final converted = added.where(fromLead).length;
              return [_nameLabel(name), '${added.length}', '$converted', '${added.length - converted}', '$total'];
            }(),
        ],
        people: true,
      ),
    );
  }

  DashView _rfqsView() {
    final all = data.rfqs.where((r) => _sees(r) && matchesEmployee(assigneeOf(r), employee)).toList();
    DateTime? rfqDate(Json r) => dateOrNull(r, const ['rfqDate', 'createdAt']);
    final period = all.where((r) => inRange(rfqDate(r))).toList();
    int byStatus(String s) => period.where((r) => str(r, const ['status']).toLowerCase() == s).length;
    final pending = byStatus('pending');
    final accepted = byStatus('accepted');
    final declined = byStatus('declined');
    final value = period.fold<num>(0, (s, r) => s + rfqValue(r));
    final day = DateFormat('dd MMM yyyy');
    const route = '/staff/rfqs';
    return DashView(
      kpis: [
        DashKpi(
          'Total RFQs',
          _plain(period.length),
          'navy',
          Icons.description_outlined,
          route,
          helper: '${all.length} all-time RFQs',
        ),
        DashKpi(
          'Pending RFQs',
          _plain(pending),
          'orange',
          Icons.schedule_rounded,
          route,
          helper: 'Awaiting approval / quote',
        ),
        DashKpi(
          'Accepted RFQs',
          _plain(accepted),
          'green',
          Icons.check_circle_outline_rounded,
          route,
          helper: 'Approved in selected period',
        ),
        DashKpi(
          'Declined RFQs',
          _plain(declined),
          'red',
          Icons.cancel_outlined,
          route,
          helper: 'Declined in selected period',
        ),
        DashKpi(
          'RFQ Value',
          crmDashMoney(value),
          'amber',
          Icons.currency_rupee_rounded,
          route,
          helper: 'Quoted value in period',
        ),
      ],
      bar: DashChart('RFQ Status Breakdown', 'RFQs by approval status in selected period', [
        ('Pending', pending, const Color(0xFFF59E0B)),
        ('Accepted', accepted, const Color(0xFF10B981)),
        ('Declined', declined, const Color(0xFFEF4444)),
      ]),
      pie: DashChart(
        'RFQ Payment Status',
        'Payment distribution across RFQs',
        countBy(period, (j) => str(j, const ['paymentStatus']), 'Pending'),
      ),
      table: DashTable(
        title: 'Customer RFQs in Selected Period',
        subtitle: 'Detailed RFQ records for the chosen date range',
        empty: 'No RFQs found for the selected period',
        columns: const ['RFQ #', 'Customer', 'Status', 'Payment', 'Amount', 'Date'],
        rows: [
          for (final r in period.take(50))
            [
              str(r, const ['rfqNumber'], '—'),
              str(r, const ['customerName'], '—'),
              str(r, const ['status'], 'Pending'),
              str(r, const ['paymentStatus'], 'Pending'),
              crmDashMoney(rfqValue(r)),
              rfqDate(r) == null ? '—' : day.format(rfqDate(r)!),
            ],
        ],
      ),
    );
  }

  DashView _companiesView() {
    final list = data.companies;
    final stats = data.companyStats ?? const <String, dynamic>{};
    num stat(String key, num fallback) => numOrNull(stats, [key]) ?? fallback;
    int count(dynamic v) => v is List ? v.length : 0;
    final added = list.where((co) => inRange(dateOrNull(co, const ['createdAt']))).length;
    final plants = list.fold<num>(0, (s, co) => s + count(co['plants']));
    const route = '/staff/companies';
    return DashView(
      kpis: [
        DashKpi(
          'Added in Period',
          _plain(added),
          'navy',
          Icons.account_balance_outlined,
          route,
          helper: 'Registered in selected period',
        ),
        DashKpi(
          'Total Companies',
          _plain(stat('totalCompanies', list.length)),
          'purple',
          Icons.storefront_outlined,
          route,
          helper: 'All registered companies',
        ),
        DashKpi(
          'Total Plants',
          _plain(stat('totalPlants', plants)),
          'cyan',
          Icons.groups_outlined,
          route,
          helper: 'Associated batching plants',
        ),
        DashKpi(
          'Company Sales',
          crmDashMoney(stat('totalSalesValue', 0)),
          'amber',
          Icons.currency_rupee_rounded,
          route,
          helper: 'Total company sales value',
        ),
        DashKpi(
          'Purchase Orders',
          _plain(stat('totalPurchaseOrders', 0)),
          'green',
          Icons.check_circle_outline_rounded,
          route,
          helper: 'Completed company orders',
        ),
      ],
      bar: DashChart(
        'Companies by Location',
        'Top districts and cities across registered companies',
        countBy(list, (j) => str(j, const ['district', 'city']), 'Unspecified', colored: true, take: 6),
      ),
      pie: DashChart(
        'Company Status',
        'Active vs inactive company accounts',
        countBy(list, (j) => str(j, const ['status']).toLowerCase() == 'inactive' ? 'Inactive' : 'Active', 'Active'),
      ),
      table: DashTable(
        title: 'Company Directory Overview',
        subtitle: 'Registered companies, plants, and sales volume',
        empty: 'No company records available',
        columns: const ['Company Name', 'District / City', 'Plants', 'Sales Orders', 'Sales Value'],
        rows: [
          for (final co in list.take(50))
            [
              str(co, const ['name'], '—'),
              str(co, const ['district', 'city'], '—'),
              '${count(co['plants'])}',
              '${count(co['salesTransactions'])}',
              crmDashMoney(
                asJsonList(co['salesTransactions']).fold<num>(0, (s, t) => s + numOr(t, const ['totalAmount'])),
              ),
            ],
        ],
      ),
    );
  }

  DashView _contactsView() {
    final stats = data.contactStats ?? const <String, dynamic>{};
    num n(String key) => numOrNull(stats, [key]) ?? 0;
    final lead = n('leadCount');
    final customer = n('customerCount');
    final company = n('companyContactCount');
    final staff = n('staffCount');
    final additional = n('additionalCount');
    final total = numOrNull(stats, const ['totalCount']) ?? lead + customer + company + staff + additional;
    final addedAdditional = data.additionalContacts.where((ct) => inRange(dateOrNull(ct, const ['createdAt']))).length;
    final bySource = <(String, num, Color?)>[
      ('Lead Contacts', lead, const Color(0xFFEA580C)),
      ('Customer Contacts', customer, const Color(0xFF10B981)),
      ('Company Contacts', company, const Color(0xFF163B8A)),
      ('Staff Contacts', staff, const Color(0xFF8B5CF6)),
      ('Additional Contacts', additional, const Color(0xFF0284C7)),
    ];
    final hasAdditional = data.additionalContacts.isNotEmpty;
    const route = '/staff/contacts';
    return DashView(
      kpis: [
        DashKpi(
          'Total Contacts',
          _plain(total),
          'navy',
          RpcIcons.call,
          route,
          helper: 'Across all contact directories',
        ),
        DashKpi(
          'Lead Contacts',
          _plain(lead),
          'orange',
          Icons.person_add_alt_outlined,
          route,
          helper: '${leads.length} in selected period',
        ),
        DashKpi(
          'Customer Contacts',
          _plain(customer),
          'green',
          Icons.switch_account_outlined,
          route,
          helper: '${customers.length} in selected period',
        ),
        DashKpi(
          'Company Contacts',
          _plain(company),
          'blue',
          Icons.account_balance_outlined,
          route,
          helper: 'From Company Management',
        ),
        DashKpi(
          'Staff & Additional',
          _plain(staff + additional),
          'purple',
          Icons.groups_outlined,
          route,
          helper: '${_plain(staff)} staff · ${_plain(additional)} additional',
        ),
      ],
      bar: DashChart('Contacts by Source', 'Total contact count across each CRM source', bySource),
      pie: hasAdditional
          ? DashChart(
              'Additional Contact Categories',
              'Distribution by contact category',
              countBy(data.additionalContacts, (j) => str(j, const ['category']), 'General'),
            )
          : DashChart('Contact Share', 'Share across contact sources', [
              for (final s in bySource)
                if (s.$2 > 0) (s.$1, s.$2, null),
            ]),
      table: DashTable(
        title: 'Contact Directory Summary',
        subtitle: 'Live counts across all Contact Management tabs',
        empty: 'No contact statistics available',
        columns: const ['Contact Source', 'Total Contacts', 'Added in Period', 'Source Module'],
        rows: [
          ['Lead Contacts', _plain(lead), '${leads.length}', 'Live from Lead Management'],
          ['Customer Contacts', _plain(customer), '${customers.length}', 'Live from Customer Management'],
          ['Company Contacts', _plain(company), '—', 'Managed in Company Details'],
          ['Staff Contacts', _plain(staff), '—', 'Internal Staff Directory'],
          ['Additional Contacts', _plain(additional), '$addedAdditional', 'Managed in Contact Management'],
        ],
      ),
    );
  }

  DashView _agentsView() {
    final list = data.agents;
    bool isActive(Json a) => str(a, const ['status']).toLowerCase() == 'active';
    final added = list.where((a) => inRange(dateOrNull(a, const ['createdAt']))).length;
    // "Total Agents" is the API total when numeric, else the list length.
    final total = data.agentsTotal ?? list.length;
    final active = list.where(isActive).length;
    final inactive = math.max(0, total - active);
    final agentLeads = leads.where((l) => str(l.raw, const ['source']).toLowerCase().contains('agent')).length;
    final avg = list.isEmpty
        ? '0.0'
        : (list.fold<num>(0, (s, a) => s + numOr(a, const ['commission'])) / list.length).toStringAsFixed(1);
    const route = '/staff/agents';
    return DashView(
      kpis: [
        DashKpi(
          'Total Agents',
          _plain(total),
          'navy',
          Icons.person_outline_rounded,
          route,
          helper: '$added added in period',
        ),
        DashKpi(
          'Active Agents',
          _plain(active),
          'green',
          Icons.check_circle_outline_rounded,
          route,
          helper: 'Currently active agents',
        ),
        DashKpi(
          'Inactive Agents',
          _plain(inactive),
          'red',
          Icons.cancel_outlined,
          route,
          helper: 'Currently inactive agents',
        ),
        DashKpi(
          'Agent Leads',
          _plain(agentLeads),
          'orange',
          Icons.person_add_alt_outlined,
          '/staff/leads',
          helper: 'Agent-sourced leads in period',
        ),
        DashKpi(
          'Avg Commission',
          '$avg%',
          'amber',
          Icons.currency_rupee_rounded,
          route,
          helper: 'Across registered agents',
        ),
      ],
      bar: DashChart(
        'Agents by Type',
        'Distribution across agent categories',
        countBy(list, (j) => str(j, const ['agentType']), 'Broker', colored: true),
      ),
      pie: DashChart('Agent Status', 'Active vs inactive agents', [
        if (active > 0) ('Active', active, null),
        if (inactive > 0) ('Inactive', inactive, null),
      ]),
      table: DashTable(
        title: 'Agent Directory Overview',
        subtitle: 'Registered agents, types, and commission rates',
        empty: 'No agents registered yet',
        columns: const ['Agent Name', 'Type', 'District', 'Commission', 'Status'],
        rows: [
          for (final a in list.take(50))
            [
              str(a, const ['agentName'], '—'),
              str(a, const ['agentType'], 'Broker'),
              str(a, const ['agentDistrict'], '—'),
              '${_plain(numOr(a, const ['commission']))}%',
              isActive(a) ? 'Active' : 'Inactive',
            ],
        ],
      ),
    );
  }
}

/// One table row of the web dashboard as a card: the first column as the
/// heading (with an avatar for sales executives), the rest as stats.
class _TableRowCard extends StatelessWidget {
  const _TableRowCard({required this.columns, required this.cells, this.person = false});
  final List<String> columns;
  final List<String> cells;
  final bool person;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final values = cells.length - 1;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (person) ...[InitialsAvatar(cells.first), const SizedBox(width: 10)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cells.first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      person ? 'Sales Executive' : columns.first,
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (values > 0) ...[
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final perRow = values <= 4 ? values : 3;
                final w = (box.maxWidth - (perRow - 1) * 8) / perRow;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 1; i < cells.length; i++)
                      SizedBox(
                        width: w,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cells[i],
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(
                                size: 14,
                                weight: FontWeight.w800,
                                color: columns[i] == 'Converted' ? c.success : c.textPrimary,
                              ),
                            ),
                            Text(
                              i < columns.length ? columns[i] : '',
                              style: AppFonts.panel(size: 11, color: c.textMuted),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickLink extends StatelessWidget {
  const _QuickLink({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 8),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: c.actionSoft, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 20, color: c.action),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.textSubtle),
        ],
      ),
    );
  }
}

/// Preset ranges of CrmSalesDashboard.jsx (getPresetRange).
DateTimeRange dashPresetRange(DashPeriod p) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
  return switch (p) {
    DashPeriod.lastWeek => DateTimeRange(start: today.subtract(const Duration(days: 6)), end: end),
    DashPeriod.thisMonth => DateTimeRange(start: DateTime(now.year, now.month), end: end),
    DashPeriod.thisYear => DateTimeRange(start: DateTime(now.year), end: end),
    _ => DateTimeRange(start: today, end: end),
  };
}

class _DatePresetSheet extends StatefulWidget {
  const _DatePresetSheet({required this.period, required this.custom, required this.labelOf});
  final DashPeriod period;
  final DateTimeRange? custom;
  final String Function(DashPeriod) labelOf;

  @override
  State<_DatePresetSheet> createState() => _DatePresetSheetState();
}

class _DatePresetSheetState extends State<_DatePresetSheet> {
  late DashPeriod _draft = widget.period;
  late DateTime? _from = widget.period == DashPeriod.custom ? widget.custom?.start : null;
  late DateTime? _to = widget.period == DashPeriod.custom ? widget.custom?.end : null;

  bool get _customValid => _from != null && _to != null && !_to!.isBefore(_from!);

  Future<void> _pickDate(bool from) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = from ? DateTime(now.year - 10) : (_from ?? DateTime(now.year - 10));
    final d = await showDatePicker(
      context: context,
      initialDate: (from ? _from : _to) ?? (from ? today : (_from ?? today)),
      firstDate: first,
      lastDate: today,
      helpText: from ? 'Select from date' : 'Select to date',
    );
    if (d == null) return;
    setState(() {
      if (from) {
        _from = d;
        if (_to != null && _to!.isBefore(d)) _to = null;
      } else {
        _to = d;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final fmt = DateFormat('dd MMM');
    final dmy = DateFormat('dd-MM-yyyy');
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Date',
            style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 8),
          for (final p in DashPeriod.values)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              selected: _draft == p,
              selectedTileColor: c.actionSoft,
              selectedColor: c.action,
              title: Text(widget.labelOf(p), style: AppFonts.panel(size: 14, weight: FontWeight.w600)),
              trailing: p == DashPeriod.custom
                  ? const Icon(Icons.chevron_right_rounded)
                  : Text(
                      p == DashPeriod.today
                          ? fmt.format(dashPresetRange(p).start)
                          : '${fmt.format(dashPresetRange(p).start)} – ${fmt.format(dashPresetRange(p).end)}',
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
              onTap: () {
                if (p == DashPeriod.custom) {
                  setState(() => _draft = p);
                } else {
                  Navigator.pop(context, (p, null));
                }
              },
            ),
          if (_draft == DashPeriod.custom) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: PickerField(
                    label: 'From',
                    text: _from == null ? '' : dmy.format(_from!),
                    helper: _from == null ? 'Select from date' : null,
                    icon: Icons.event_outlined,
                    onTap: () => _pickDate(true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PickerField(
                    label: 'To',
                    text: _to == null ? '' : dmy.format(_to!),
                    helper: _to == null ? 'Select to date' : null,
                    icon: Icons.event_outlined,
                    onTap: () => _pickDate(false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c.action),
                  onPressed: _customValid
                      ? () => Navigator.pop(context, (
                          DashPeriod.custom,
                          DateTimeRange(start: _from!, end: _to!),
                        ))
                      : null,
                  child: const Text('Apply'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
