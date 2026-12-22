import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/motion.dart';
import '../permissions.dart';
import '../staff_nav.dart';
import '../widgets/chart_kit.dart';
import '../widgets/date_preset_filter.dart';
import '../widgets/staff_widgets.dart';
import 'charts.dart' show ChartCard, ChartDatum, DonutChart;
import 'employee_punch_card.dart';
import 'hr_models.dart';
import 'hr_repository.dart';
import 'hr_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// HR Dashboard — the web's dashboards/HrDashboard.jsx (route erp/hr, and
// "HR Management" in the home dashboard picker). Everything is computed on
// the device from the HR lists, filtered to the picked date range (default
// Today): the employee punch card, the KPI cards, four charts and three
// short tables. People without the HR overview (not SuperAdmin / HR and no
// employees, interviews or assets access) see only their attendance KPIs and
// the leave table, as on the web.
// ═══════════════════════════════════════════════════════════════════════════

/// `CHART_COLORS` (Asset Status slices).
const hrDashboardChartColors = [
  Color(0xFFEA580C),
  Color(0xFF2563EB),
  Color(0xFF16A34A),
  Color(0xFFCA8A04),
  Color(0xFF7C3AED),
  Color(0xFF0891B2),
  Color(0xFFDC2626),
];

// The antd tag presets STATUS_TAG_COLOR names (text colours).
const _tagOrange = Color(0xFFD46B08);
const _tagGreen = Color(0xFF389E0D);
const _tagRed = Color(0xFFCF1322);
const _tagBlue = Color(0xFF0958D9);
const _tagVolcano = Color(0xFFD4380D);
const _tagDefault = Color(0xFF64748B);

/// `STATUS_TAG_COLOR[status]`, or null when the map has no entry.
Color? hrStatusTagColor(String status) => switch (status) {
  'Pending' => _tagOrange,
  'Approved' => _tagGreen,
  'Rejected' => _tagRed,
  'Active' => _tagGreen,
  'Inactive' => _tagDefault,
  'On Leave' => _tagBlue,
  'Terminated' => _tagRed,
  'Resigned' => _tagVolcano,
  _ => null,
};

/// `canViewHrOverview`: SuperAdmin, the HR designation, or read access to
/// `hr-employees`, `hr-interviews` or `hr-assets` (the web checks the key
/// `hr-employees`, not `hr-staff`).
bool hrCanViewOverview(Permissions p) =>
    p.isSuperAdmin ||
    p.normalizedDesignation == 'HR' ||
    p.hasPermission(ModuleKeys.hr, submodule: 'hr-employees', action: 'read') ||
    p.hasPermission(ModuleKeys.hr, submodule: HrKeys.interviews, action: 'read') ||
    p.hasPermission(ModuleKeys.hr, submodule: HrKeys.assets, action: 'read');

/// JS `a || b || …`: the first truthy field of [raw].
Object? _jsOr(Json raw, List<String> keys) {
  for (final k in keys) {
    final v = pick(raw, k);
    if (v == null || v == false || v == '' || v == 0) continue;
    return v;
  }
  return null;
}

/// `String(a || b || '')`.
String _text(Json raw, List<String> keys) => '${_jsOr(raw, keys) ?? ''}';

/// `dayjs(value)` for a record's date field (null when missing / invalid).
DateTime? _date(Object? v) {
  if (v is String) return DateTime.tryParse(v.trim());
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  return null;
}

/// Counts per key in first-seen order (a JS object's `map[key]++`).
List<(String, int)> _countBy(Iterable<Json> rows, String Function(Json) key) {
  final map = <String, int>{};
  for (final r in rows) {
    final k = key(r);
    map[k] = (map[k] ?? 0) + 1;
  }
  return [for (final e in map.entries) (e.key, e.value)];
}

/// The dashboard's figures: the web's filtered lists, `stats` and chart data.
class HrDashboardStats {
  HrDashboardStats({
    required List<Json> employees,
    required List<Json> interviews,
    required List<Json> attendance,
    required List<Json> leaves,
    required List<Json> permissions,
    required this.assets,
    required List<Json> assetRequests,
    required List<Json> assetReturns,
    required bool Function(DateTime? date) inRange,
  }) {
    List<Json> within(List<Json> rows, List<String> keys) => rows.where((r) => inRange(_date(_jsOr(r, keys)))).toList();
    this.employees = within(employees, const ['dateOfJoining', 'joiningDate', 'createdAt']);
    this.interviews = within(interviews, const ['interviewDate', 'date', 'createdAt']);
    this.attendance = within(attendance, const ['date', 'attendanceDate', 'createdAt']);
    this.leaves = within(leaves, const ['fromDate', 'createdAt']);
    this.permissions = within(permissions, const ['permissionDate', 'date', 'createdAt']);
    this.assetRequests = within(assetRequests, const ['requestDate', 'createdAt']);
    this.assetReturns = within(assetReturns, const ['returnDate', 'createdAt']);
  }

  /// Rows in the date range (assets are never filtered).
  late final List<Json> employees;
  late final List<Json> interviews;
  late final List<Json> attendance;
  late final List<Json> leaves;
  late final List<Json> permissions;
  final List<Json> assets;
  late final List<Json> assetRequests;
  late final List<Json> assetReturns;

  int _count(List<Json> rows, List<String> keys, bool Function(String v) test) =>
      rows.where((r) => test(_text(r, keys).toLowerCase())).length;

  int _attendance(bool Function(String v) test) => _count(attendance, const ['status', 'attendanceStatus'], test);

  int get totalEmployees => employees.length;
  int get activeEmployees => employees
      .where((e) => (_jsOr(e, const ['employmentStatus', 'status']) ?? 'Active').toString().toLowerCase() == 'active')
      .length;
  int get totalInterviews => interviews.length;
  int get selectedCandidates => _count(interviews, const ['status'], (v) => v == 'selected');
  int get presentCount => _attendance((v) => v == 'present');
  int get lateCount => _attendance((v) => v == 'late');
  int get halfDayCount => _attendance((v) => v.contains('half'));
  int get absentCount => _attendance((v) => v == 'absent');
  int get leaveAttCount => _attendance((v) => v == 'leave');
  int get pendingLeaves => _count(leaves, const ['approvalStatus', 'status'], (v) => v == 'pending');
  int get pendingPermissions => _count(permissions, const ['approvalStatus', 'status'], (v) => v == 'pending');
  int get totalAssets => assets.length;
  int get availableAssets => assets.where((a) => a['assetStatus'] == 'Available').length;
  int get allocatedAssets => assets.where((a) => a['assetStatus'] == 'Allocated').length;
  int get pendingAssetRequests => _count(assetRequests, const ['status'], (v) => v == 'pending');
  int get pendingReturns => _count(assetReturns, const ['verificationStatus'], (v) => v == 'pending verification');

  /// `attendanceChartData`.
  List<(String, int, Color)> get attendanceChart => [
    ('Present', presentCount, const Color(0xFF16A34A)),
    ('Late', lateCount, const Color(0xFFCA8A04)),
    ('Half Day', halfDayCount, const Color(0xFF0891B2)),
    ('Absent', absentCount, const Color(0xFFDC2626)),
    ('Leave', leaveAttCount, const Color(0xFF7C3AED)),
  ];

  /// `interviewChartData`: interviews per status ("Unknown" when blank).
  List<(String, int)> get interviewChart =>
      _countBy(interviews, (i) => _text(i, const ['status']).isEmpty ? 'Unknown' : _text(i, const ['status']));

  /// `assetStatusData`: every asset per status ("Available" when blank).
  List<(String, int, Color)> get assetStatusChart => [
    for (final (i, (name, n)) in _countBy(assets, (a) {
      final s = _text(a, const ['assetStatus']);
      return s.isEmpty ? 'Available' : s;
    }).indexed)
      (name, n, hrDashboardChartColors[i % hrDashboardChartColors.length]),
  ];

  /// `designationChartData`: the six biggest designations ("Unassigned" when
  /// blank), largest first, ties in first-seen order.
  List<(String, int)> get designationChart {
    final rows =
        _countBy(employees, (e) {
          final d = _text(e, const ['designation']);
          return d.isEmpty ? 'Unassigned' : d;
        }).indexed.toList()..sort((a, b) {
          final byCount = b.$2.$2.compareTo(a.$2.$2);
          return byCount != 0 ? byCount : a.$1.compareTo(b.$1);
        });
    return [for (final (_, row) in rows.take(6)) row];
  }
}

/// `dayjs(v).format('DD MMM')`.
String _dayMonth(Object? v) {
  final d = _date(v);
  return d == null ? 'Invalid Date' : DateFormat('dd MMM').format(d.isUtc ? d.toLocal() : d);
}

/// Recent Leave Requests → Dates: "05 Dec" or "05 Dec – 07 Dec".
String hrLeaveDates(Json r) {
  final from = _jsOr(r, const ['fromDate']);
  final to = _jsOr(r, const ['toDate']);
  final head = from == null ? '—' : _dayMonth(from);
  return to != null && to != from ? '$head – ${_dayMonth(to)}' : head;
}

/// Recent Employees → Employee: "First Last", else name, else employee ID.
String hrEmployeeLabel(Json r) {
  final full = '${str(r, const ['firstName'])} ${str(r, const ['lastName'])}'.trim();
  if (full.isNotEmpty) return full;
  return '${_jsOr(r, const ['name', 'employeeId']) ?? '—'}';
}

class HrDashboardScreen extends StatefulWidget {
  const HrDashboardScreen({super.key});

  static const title = 'HR Dashboard';

  @override
  State<HrDashboardScreen> createState() => _HrDashboardScreenState();
}

class _HrDashboardScreenState extends State<HrDashboardScreen> {
  DatePresetValue _range = DatePresetValue.today;
  List<Json>? _employees;
  List<Json>? _interviews;
  List<Json>? _attendance;
  List<Json>? _leaves;
  List<Json>? _permissions;
  List<Json>? _assets;
  List<Json>? _assetRequests;
  List<Json>? _assetReturns;
  int _inFlight = 0;
  bool? _overviewLoaded;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// One web query: a failure leaves the last rows (none at first), so the
  /// page shows zeros rather than an error, like the web's empty `data`.
  Future<void> _fetch(Future<List<Json>> request, void Function(List<Json> rows) set, List<Json>? current) async {
    setState(() => _inFlight++);
    try {
      final rows = await request;
      if (mounted) setState(() => set(rows));
    } catch (_) {
      if (mounted) setState(() => set(current ?? const []));
    } finally {
      if (mounted) setState(() => _inFlight--);
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final repo = HrRepository.of(context);
    final overview = hrCanViewOverview(staffPermissions(context, listen: false));
    _overviewLoaded = overview;
    await Future.wait([
      _loadAttendance(),
      _fetch(repo.leaveRequests(), (v) => _leaves = v, _leaves),
      _fetch(repo.permissionRequests(), (v) => _permissions = v, _permissions),
      // The overview queries are skipped for everyone else.
      if (overview) ...[
        _fetch(repo.employees().then((l) => [for (final e in l) e.raw]), (v) => _employees = v, _employees),
        _fetch(repo.interviews(), (v) => _interviews = v, _interviews),
        _fetch(repo.hrAssets(), (v) => _assets = v, _assets),
        _fetch(repo.hrAssetRequests(), (v) => _assetRequests = v, _assetRequests),
        _fetch(repo.assetReturns(), (v) => _assetReturns = v, _assetReturns),
      ],
    ]);
  }

  /// GET /attendance — also what a punch or break refreshes.
  Future<void> _loadAttendance() =>
      _fetch(HrRepository.of(context).attendanceList(), (v) => _attendance = v, _attendance);

  @override
  Widget build(BuildContext context) {
    final embedded = EmbeddedDashboard.of(context);
    return RequireAccess(
      module: ModuleKeys.hr,
      title: HrDashboardScreen.title,
      child: Scaffold(
        appBar: embedded
            ? null
            : AppBar(
                title: const LiveTitle(Text(HrDashboardScreen.title)),
                flexibleSpace: const AppBarSkyline(),
                actions: const [NotificationBell()],
              ),
        body: RefreshIndicator(onRefresh: _load, child: _body(context)),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final p = staffPermissions(context);
    final overview = hrCanViewOverview(p);
    if (_overviewLoaded != null && overview != _overviewLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final stats = HrDashboardStats(
      employees: _employees ?? const [],
      interviews: _interviews ?? const [],
      attendance: _attendance ?? const [],
      leaves: _leaves ?? const [],
      permissions: _permissions ?? const [],
      assets: _assets ?? const [],
      assetRequests: _assetRequests ?? const [],
      assetReturns: _assetReturns ?? const [],
      inRange: _range.contains,
    );
    final loading = _inFlight > 0;
    void open(String route) => context.push(route);
    String v(int n) => loading ? '—' : '$n';

    StatItem kpi(String label, int value, IconData icon, Color color, String route) =>
        StatItem(label, v(value), icon, color, onTap: () => open(route));
    const blue = Color(0xFF0284C7), green = Color(0xFF16A34A), purple = Color(0xFF9333EA);
    const cyan = Color(0xFF0891B2), amber = Color(0xFFCA8A04), red = Color(0xFFDC2626);
    const orange = Color(0xFFEA580C);
    const att = '/staff/hr/attendance';
    final attendanceKpis = [
      kpi('Present', stats.presentCount, Icons.check_circle_outline_rounded, green, att),
      kpi('Late', stats.lateCount, Icons.schedule_rounded, amber, att),
      kpi('Absent', stats.absentCount, Icons.highlight_off_rounded, red, att),
      kpi('Pending Leaves', stats.pendingLeaves, Icons.calendar_today_outlined, orange, att),
      kpi('Pending Permissions', stats.pendingPermissions, Icons.timer_outlined, purple, att),
    ];
    final kpis = overview
        ? [
            kpi('Total Employees', stats.totalEmployees, Icons.groups_outlined, blue, '/staff/hr/employees'),
            kpi('Active Employees', stats.activeEmployees, Icons.switch_account_outlined, green, '/staff/hr/employees'),
            kpi('Interviews', stats.totalInterviews, Icons.person_outline_rounded, purple, '/staff/hr/interviews'),
            kpi(
              'Selected Candidates',
              stats.selectedCandidates,
              Icons.check_circle_outline_rounded,
              cyan,
              '/staff/hr/interviews',
            ),
            ...attendanceKpis,
            kpi('Total Assets', stats.totalAssets, Icons.laptop_outlined, blue, '/staff/hr/assets'),
            kpi('Allocated Assets', stats.allocatedAssets, Icons.swap_horiz_rounded, orange, '/staff/hr/assets'),
            kpi(
              'Pending Asset Requests',
              stats.pendingAssetRequests,
              Icons.notifications_none_rounded,
              amber,
              '/staff/hr/assets',
            ),
          ]
        : attendanceKpis;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: DatePresetButton(value: _range, onChanged: (v) => setState(() => _range = v)),
        ),
        const SizedBox(height: 12),
        EmployeePunchCard(attendance: _attendance, onChanged: _loadAttendance),
        StatGrid(items: kpis),
        const SizedBox(height: 14),
        if (overview) ...[
          ChartCard(
            title: 'Attendance Overview',
            child: _CountBars(
              rows: [for (final (name, n, _) in stats.attendanceChart) (name, n)],
              colors: [for (final (_, _, color) in stats.attendanceChart) color],
              color: green,
              height: 260,
            ),
          ),
          const SizedBox(height: 12),
          ChartCard(
            title: 'Asset Status',
            empty: stats.assetStatusChart.isEmpty ? 'No asset data' : null,
            child: DonutChart(
              data: [for (final (name, n, color) in stats.assetStatusChart) ChartDatum(name, n.toDouble(), color)],
              format: (v) => v.round().toString(),
            ),
          ),
          const SizedBox(height: 12),
          ChartCard(
            title: 'Interview Pipeline',
            empty: stats.interviewChart.isEmpty ? 'No interview data' : null,
            child: _CountBars(rows: stats.interviewChart, color: const Color(0xFF7C3AED)),
          ),
          const SizedBox(height: 12),
          ChartCard(
            title: 'Employees by Designation',
            empty: stats.designationChart.isEmpty ? 'No employee data' : null,
            child: _CountBars(rows: stats.designationChart, color: const Color(0xFF2563EB)),
          ),
          const SizedBox(height: 12),
        ],
        _TableCard(
          title: 'Recent Leave Requests',
          onView: () => open(att),
          empty: 'No leave requests',
          rows: [
            for (final r in stats.leaves.take(5))
              () {
                final st = '${_jsOr(r, const ['approvalStatus', 'status']) ?? 'Pending'}';
                return _TableRow(
                  title: '${_jsOr(r, const ['employeeName', 'employeeId']) ?? '—'}',
                  cells: [
                    ('Type', '${_jsOr(r, const ['leaveType']) ?? '—'}'),
                    ('Dates', hrLeaveDates(r)),
                  ],
                  status: st,
                  statusColor: hrStatusTagColor(st) ?? _tagDefault,
                );
              }(),
          ],
        ),
        if (overview) ...[
          const SizedBox(height: 12),
          _TableCard(
            title: 'Asset Requests',
            onView: () => open('/staff/hr/assets'),
            empty: 'No asset requests',
            rows: [
              for (final r in stats.assetRequests.take(5))
                () {
                  final st = _text(r, const ['status']);
                  return _TableRow(
                    title: '${_jsOr(r, const ['employeeName', 'employeeId']) ?? '—'}',
                    cells: [
                      ('Asset', '${_jsOr(r, const ['assetName']) ?? '—'}'),
                    ],
                    status: st.isEmpty ? 'Pending' : st,
                    statusColor: hrStatusTagColor(st) ?? _tagOrange,
                  );
                }(),
            ],
          ),
          const SizedBox(height: 12),
          _TableCard(
            title: 'Recent Employees',
            onView: () => open('/staff/hr/employees'),
            empty: 'No employees',
            rows: [
              for (final r in stats.employees.take(5))
                () {
                  final st = '${_jsOr(r, const ['employmentStatus', 'status']) ?? 'Active'}';
                  return _TableRow(
                    title: hrEmployeeLabel(r),
                    cells: [
                      ('Designation', '${_jsOr(r, const ['designation']) ?? '—'}'),
                    ],
                    status: st,
                    statusColor: hrStatusTagColor(st) ?? _tagGreen,
                  );
                }(),
            ],
          ),
        ],
      ],
    );
  }
}

/// A single-series count chart (the web's recharts `count` bars): one bar
/// per row, [colors] per bar when given, a tooltip of the name over "count".
class _CountBars extends StatelessWidget {
  const _CountBars({required this.rows, required this.color, this.colors, this.height = 240});
  final List<(String, int)> rows;
  final Color color;
  final List<Color>? colors;
  final double height;

  @override
  Widget build(BuildContext context) => CartesianChart(
    height: height,
    labels: [for (final (name, _) in rows) name],
    series: [
      ChartSeries('count', [for (final (_, n) in rows) n], color, colors: colors),
    ],
    labelAngle: -25,
  );
}

/// One row of a compact table: the bold first column, the other columns as
/// label / value pairs, and the status tag.
class _TableRow {
  const _TableRow({required this.title, required this.cells, required this.status, required this.statusColor});
  final String title;
  final List<(String, String)> cells;
  final String status;
  final Color statusColor;
}

/// The web's small summary tables (five rows, a "View" link, an empty text).
class _TableCard extends StatelessWidget {
  const _TableCard({required this.title, required this.onView, required this.empty, required this.rows});
  final String title;
  final VoidCallback onView;
  final String empty;
  final List<_TableRow> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppFonts.panel(size: 15, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                ),
                TextButton(onPressed: onView, child: const Text('View')),
              ],
            ),
          ),
          Divider(height: 1, color: c.borderSubtle),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined, size: 30, color: c.textSubtle),
                  const SizedBox(height: 6),
                  Text(empty, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                ],
              ),
            )
          else
            for (final (i, r) in rows.indexed) ...[
              if (i > 0) Divider(height: 1, color: c.borderSubtle),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [for (final (label, value) in r.cells) '$label: $value'].join('  ·  '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 12, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Pill(r.status, color: r.statusColor, dense: true),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}
