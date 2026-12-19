import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/network/api_client.dart' show ApiException;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/chart_kit.dart' as kit;
import '../widgets/staff_widgets.dart';
import 'ops_kit.dart';
import 'reports_repository.dart';
import 'table_kit.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Analytics & Reports — the live web's reports page (bundle T6e): header with
// "Updated" time, Refresh and Export Report (CSV / Excel); filters (search,
// module, report type, date range with the web's presets, status, Reset);
// KPI cards; charts; and the records table, 10 a page.
// ═══════════════════════════════════════════════════════════════════════════

/// The range picker's presets, in the web's order.
const reportPresets = ['Today', 'This Week', 'This Month', 'Last 30 Days', 'Last 6 Months', 'This Year'];

/// [months] months before [d], the day clamped to the month's length (dayjs).
DateTime _monthsBefore(DateTime d, int months) {
  final total = d.year * 12 + (d.month - 1) - months;
  final year = total ~/ 12, month = total % 12 + 1;
  final last = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, d.day > last ? last : d.day);
}

/// The dates a preset sends (startDate / endDate), as dayjs computes them
/// with its default locale: weeks run Sunday to Saturday, and This Month /
/// This Year run to the end of the month / year.
DateTimeRange reportPresetRange(String preset, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  return switch (preset) {
    'This Week' => DateTimeRange(
      start: today.subtract(Duration(days: today.weekday % 7)),
      end: today.add(Duration(days: 6 - today.weekday % 7)),
    ),
    'This Month' => DateTimeRange(start: DateTime(n.year, n.month), end: DateTime(n.year, n.month + 1, 0)),
    'Last 30 Days' => DateTimeRange(start: today.subtract(const Duration(days: 30)), end: today),
    'Last 6 Months' => DateTimeRange(start: _monthsBefore(today, 6), end: today),
    'This Year' => DateTimeRange(start: DateTime(n.year), end: DateTime(n.year, 12, 31)),
    _ => DateTimeRange(start: today, end: today),
  };
}

/// The web's tag colour for a status-like cell (C6e), checked in its order —
/// so "Inactive" matches "active" first and shows green, as on the web.
Color reportTagColor(PanelColors c, String value) {
  final s = value.toLowerCase();
  bool has(List<String> keys) => keys.any(s.contains);
  if (has(['won', 'deliver', 'paid', 'active', 'verify', 'pass'])) return c.success;
  if (has(['pend', 'partial', 'queue', 'hold', 'probation'])) return const Color(0xFFEA580C);
  if (has(['lost', 'cancel', 'fail', 'inactive', 'terminat'])) return c.danger;
  if (has(['transit', 'contact', 'quot', 'in progress'])) return c.info;
  return c.textMuted;
}

/// A column the web renders as a tag (by its key).
bool reportIsTag(String key) {
  final k = key.toLowerCase();
  return k.contains('status') || k.contains('stage') || k.contains('isactive') || k.contains('priority');
}

/// A column the web renders bold (by its key).
bool reportIsMoney(String key) {
  final k = key.toLowerCase();
  return k.contains('amount') || k.contains('price') || k.contains('budget') || k.contains('cost');
}

/// A table cell: "—" for null / empty, else the value as text.
String reportCell(Object? v) => v == null || v == '' ? '—' : jsString(v);

/// KPI card colour: the web maps known hex colours to its card colours and
/// gives any other card the next colour of blue, green, orange, purple, amber, cyan.
Color reportKpiColor(String hex, int index) {
  const blue = Color(0xFF2563EB), green = Color(0xFF16A34A), orange = Color(0xFFEA580C);
  const red = Color(0xFFDC2626), purple = Color(0xFF7C3AED), amber = Color(0xFFD97706);
  const yellow = Color(0xFFCA8A04), cyan = Color(0xFF0891B2), navy = Color(0xFF4F46E5);
  final mapped = switch (hex.toLowerCase().trim()) {
    '#3b82f6' || '#2563eb' || '#0284c7' => blue,
    '#10b981' || '#16a34a' || '#059669' => green,
    '#ea580c' || '#f97316' => orange,
    '#ef4444' || '#dc2626' => red,
    '#8b5cf6' || '#7c3aed' || '#9333ea' => purple,
    '#f59e0b' || '#d97706' => amber,
    '#eab308' => yellow,
    '#06b6d4' || '#0891b2' => cyan,
    '#4f46e5' || '#6366f1' => navy,
    _ => null,
  };
  return mapped ?? const [blue, green, orange, purple, amber, cyan][index % 6];
}

/// The KPI icon for an Ant Design icon name (the web's icon map; others get a pie).
IconData reportKpiIcon(String name) => switch (name) {
  'Contacts' => Icons.contacts_outlined,
  'CheckCircle' => Icons.check_circle_outline_rounded,
  'CloseCircle' => Icons.cancel_outlined,
  'FileText' => Icons.description_outlined,
  'ClockCircle' => Icons.schedule_rounded,
  'DollarCircle' => Icons.monetization_on_outlined,
  'UserAdd' => Icons.person_add_alt_outlined,
  'Rise' => Icons.trending_up_rounded,
  'ShoppingCart' => Icons.shopping_cart_outlined,
  'Truck' => Icons.local_shipping_outlined,
  'Compass' => Icons.explore_outlined,
  'Warning' => Icons.warning_amber_rounded,
  'Shop' => Icons.storefront_outlined,
  'SafetyCertificate' => Icons.verified_user_outlined,
  'Appstore' || 'Boxes' => Icons.apps_rounded,
  'Shopping' => Icons.shopping_bag_outlined,
  'Fire' => Icons.local_fire_department_outlined,
  'Team' => Icons.groups_outlined,
  'Calendar' => Icons.calendar_month_outlined,
  'Inbox' => Icons.inbox_outlined,
  'FolderOpen' => Icons.folder_open_outlined,
  'Idcard' => Icons.badge_outlined,
  'Project' => Icons.view_kanban_outlined,
  'FileDone' => Icons.task_outlined,
  'Experiment' => Icons.science_outlined,
  'UserCog' => Icons.manage_accounts_outlined,
  'Bell' => Icons.notifications_none_rounded,
  'Tool' => Icons.build_outlined,
  _ => Icons.pie_chart_outline_rounded,
};

/// /staff/reports.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  static final _rangeFormat = DateFormat('dd-MMM-yyyy');
  static final _timeFormat = DateFormat('hh:mm:ss a');

  List<ReportModule>? _modules;
  Object? _modulesError;
  List<ReportType> _types = const [];
  bool _typesLoading = false;
  String? _module;
  String? _type;

  /// The picked range (null = no dates), and the preset it came from.
  DateTimeRange? _range;
  String? _preset;
  String? _status;
  String _search = '';
  int _searchGen = 0;

  List<ReportKpi> _kpis = const [];
  List<ReportChart> _charts = const [];
  List<Json> _rows = const [];
  List<ReportColumn> _columns = const [];
  int _total = 0;
  int _page = 1;
  int _limit = 10;
  bool _kpisLoading = false;
  bool _chartsLoading = false;
  bool _tableLoading = false;
  Object? _tableError;
  bool _exporting = false;
  String? _updated;
  int _generation = 0;
  int _tableGeneration = 0;

  ReportsRepository get _repo => ReportsRepository.of(context);

  ReportQuery get _query => ReportQuery(
    module: _module!,
    reportType: _type,
    startDate: _range?.start,
    endDate: _range?.end,
    status: _status,
    search: _search,
  );

  bool get _busy => _kpisLoading || _chartsLoading || _tableLoading;

  @override
  void initState() {
    super.initState();
    _loadModules();
  }

  void _stamp() => _updated = _timeFormat.format(DateTime.now());

  Future<void> _loadModules() async {
    setState(() => _modulesError = null);
    try {
      final list = await _repo.modules();
      if (!mounted) return;
      setState(() => _modules = list);
      if (list.isNotEmpty) await _selectModule(list.first.key);
    } catch (e) {
      if (mounted) setState(() => _modulesError = e);
    }
  }

  /// A new module clears the type, status, search and dates, then loads its
  /// report types and opens the first.
  Future<void> _selectModule(String key) async {
    setState(() {
      _module = key;
      _types = const [];
      _type = null;
      _status = null;
      _search = '';
      _searchGen++;
      _range = null;
      _preset = null;
      _page = 1;
      _typesLoading = true;
    });
    try {
      final types = await _repo.types(key);
      if (!mounted || _module != key) return;
      setState(() {
        _types = types;
        _type = types.isEmpty ? null : types.first.id;
      });
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _typesLoading = false);
    }
    // The web runs the queries once a report type is set.
    if (_type != null) await _refresh();
  }

  /// Reloads KPIs, charts and the first page of records.
  Future<void> _refresh({bool keepPage = false}) async {
    if (_module == null) return;
    final gen = ++_generation;
    final q = _query;
    setState(() {
      _stamp();
      if (!keepPage) _page = 1;
      _kpisLoading = true;
      _chartsLoading = true;
    });
    final table = _loadTable();
    final kpis = _repo.summary(q).then<List<ReportKpi>>((v) => v, onError: (_) => <ReportKpi>[]);
    final charts = _repo.charts(q).then<List<ReportChart>>((v) => v, onError: (_) => <ReportChart>[]);
    final k = await kpis;
    if (mounted && gen == _generation) {
      setState(() {
        _kpis = k;
        _kpisLoading = false;
      });
    }
    final ch = await charts;
    if (mounted && gen == _generation) {
      setState(() {
        _charts = ch;
        _chartsLoading = false;
      });
    }
    await table;
  }

  Future<void> _loadTable() async {
    if (_module == null) return;
    final gen = ++_tableGeneration;
    setState(() {
      _tableLoading = true;
      _tableError = null;
    });
    try {
      final t = await _repo.data(_query, page: _page, limit: _limit);
      if (!mounted || gen != _tableGeneration) return;
      setState(() {
        _rows = t.items;
        _columns = t.columns;
        _total = t.total;
      });
    } catch (e) {
      if (mounted && gen == _tableGeneration) {
        setState(() {
          _rows = const [];
          _tableError = e;
        });
      }
    } finally {
      if (mounted && gen == _tableGeneration) setState(() => _tableLoading = false);
    }
  }

  void _setPage(int page, int limit) {
    setState(() {
      _page = page;
      _limit = limit;
    });
    _loadTable();
  }

  Future<void> _pickRange() async {
    final picked = await showModalBottomSheet<(String?, DateTimeRange?)>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => _RangeSheet(preset: _preset, range: _range),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _preset = picked.$1;
      _range = picked.$2;
    });
    _refresh();
  }

  void _reset() {
    setState(() {
      _range = null;
      _preset = null;
      _status = null;
      _search = '';
      _searchGen++;
    });
    _refresh();
  }

  Future<void> _export(String kind) async {
    if (_module == null) return;
    setState(() => _exporting = true);
    try {
      final x = await _repo.export(_query);
      if (!mounted) return;
      if (x.items.isEmpty) {
        showSnack(context, 'No records available to export for the selected filters.');
        return;
      }
      // The web writes the server's columns only (none fails the export).
      final cols = x.columns;
      if (cols.isEmpty) {
        showSnack(context, 'Failed to generate export file.');
        return;
      }
      final headers = [for (final c in cols) c.title];
      final rows = [
        for (final row in x.items) [for (final c in cols) row[c.key]],
      ];
      final saved = kind == 'csv'
          ? await saveCsvExport('${x.filename}.csv', headers, rows)
          : await saveXlsxExport('${x.filename}.xlsx', headers, rows);
      if (!mounted || !saved) return;
      showSnack(context, 'Exported ${x.items.length} records as ${kind == 'csv' ? 'CSV' : 'Excel'}.');
    } catch (e) {
      if (mounted) showSnack(context, e is ApiException ? e.message : 'Failed to generate export file.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.reports,
      title: 'Analytics & Reports',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Analytics & Reports')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _module == null || _busy
                  ? null
                  : () {
                      _refresh(keepPage: true);
                    },
              icon: const Icon(Icons.refresh_rounded),
            ),
            if (_module != null)
              ExportMenuButton(
                tooltip: 'Export Report',
                busy: _exporting,
                csvFirst: true,
                excelLabel: 'Export as Excel (.xls)',
                onExport: _export,
              ),
          ],
        ),
        body: _body(),
      ),
    );
  }

  Widget _body() {
    final c = context.panel;
    if (_modules == null) {
      if (_modulesError != null) {
        return MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'Unable to Load Reports Modules',
          message:
              'You may not have sufficient permissions to view reports, or your session has expired. '
              'Please check your credentials.',
          actionLabel: 'Try again',
          onAction: _loadModules,
        );
      }
      return const LoadingView();
    }
    final typeName = _types.where((t) => t.id == _type).firstOrNull?.name;
    return RefreshIndicator(
      onRefresh: () => _refresh(keepPage: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Text(
            'Dynamic cross-module business intelligence, aggregations & performance metrics',
            style: AppFonts.panel(size: 12.5, color: c.textMuted, height: 1.35),
          ),
          if (_updated != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: 'Last synchronized with server',
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: c.bgMuted,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.schedule_rounded, size: 13, color: c.textSubtle),
                      const SizedBox(width: 4),
                      Text('Updated $_updated', style: AppFonts.panel(size: 11, color: c.textMuted)),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          _filters(),
          const SizedBox(height: 12),
          if (_busy)
            const Padding(padding: EdgeInsets.only(bottom: 10), child: LinearProgressIndicator(minHeight: 2)),
          if (_kpis.isNotEmpty) ...[
            _KpiGrid(
              tiles: [
                for (final (i, k) in _kpis.indexed)
                  _KpiTile(
                    label: k.label,
                    value: k.value,
                    caption: k.subtitle,
                    icon: reportKpiIcon(k.icon),
                    color: reportKpiColor(k.color, i),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          for (final ch in _charts) _chart(ch),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 18,
                  decoration: BoxDecoration(color: c.action, borderRadius: BorderRadius.circular(4)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    typeName ?? 'Detailed Report Records',
                    style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                const SizedBox(width: 8),
                Pill('${Fmt.number(_total)} total', color: c.action, dense: true),
              ],
            ),
          ),
          if (_tableError != null)
            MessageView.error(_tableError!, onRetry: _loadTable)
          else if (_rows.isEmpty)
            PanelCard(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined, size: 34, color: c.textSubtle),
                  const SizedBox(height: 8),
                  Text(
                    _tableLoading ? 'Loading…' : 'No detailed records found matching your filters',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 13, color: c.textMuted),
                  ),
                ],
              ),
            )
          else ...[
            for (final row in _rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _RecordCard(row: row, columns: _columns),
              ),
            PagerBar(
              page: _page,
              pageSize: _limit,
              total: _total,
              noun: ' records',
              sizes: const [10, 20, 50, 100],
              onPage: (p) => _setPage(p, _limit),
              onPageSize: (s) => _setPage(1, s),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickModule() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ModuleSheet(modules: _modules!, selected: _module),
    );
    if (picked != null && picked != _module) _selectModule(picked);
  }

  Future<void> _pickStatus(List<String> statuses) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => _OptionSheet(
        title: 'Status',
        options: ['', ...statuses],
        selected: _status ?? '',
        all: 'All Statuses',
      ),
    );
    if (picked == null) return;
    final next = picked.isEmpty ? null : picked;
    if (next == _status) return;
    setState(() => _status = next);
    _refresh();
  }

  void _clearRange() {
    setState(() {
      _range = null;
      _preset = null;
    });
    _refresh();
  }

  void _clearStatus() {
    setState(() => _status = null);
    _refresh();
  }

  Widget _filters() {
    final c = context.panel;
    final statuses = _types.where((t) => t.id == _type).firstOrNull?.statuses ?? const <String>[];
    final hasFilters = _range != null || _status != null || _search.trim().isNotEmpty;
    final module = _modules!.where((m) => m.key == _module).firstOrNull;
    final rangeText = _range == null
        ? 'From Date → To Date'
        : _preset ?? '${_rangeFormat.format(_range!.start)} → ${_rangeFormat.format(_range!.end)}';
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Module: one tile that opens the module list.
          Material(
            color: c.action.withValues(alpha: c.isDark ? 0.14 : 0.06),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: c.action.withValues(alpha: 0.35)),
            ),
            child: InkWell(
              key: const ValueKey('report-module'),
              borderRadius: BorderRadius.circular(12),
              onTap: _pickModule,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: c.action, borderRadius: BorderRadius.circular(10)),
                      child: Icon(reportModuleIcon(module?.icon ?? ''), size: 20, color: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Module', style: AppFonts.panel(size: 11, color: c.textMuted)),
                          Text(
                            module?.name ?? 'All Modules',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.unfold_more_rounded, color: c.action),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Report types as chips.
          if (_types.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                _typesLoading ? 'Loading report types…' : 'Report Type',
                style: AppFonts.panel(size: 12.5, color: c.textMuted),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final t in _types)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey('report-type-${t.id}'),
                        label: Text(t.name),
                        selected: t.id == _type,
                        showCheckmark: false,
                        selectedColor: c.action,
                        backgroundColor: c.bgCard,
                        side: BorderSide(color: t.id == _type ? c.action : c.border),
                        labelStyle: AppFonts.panel(
                          size: 12.5,
                          weight: t.id == _type ? FontWeight.w700 : FontWeight.w500,
                          color: t.id == _type ? Colors.white : c.textSecondary,
                        ),
                        onSelected: (_) {
                          if (t.id == _type) return;
                          setState(() {
                            _type = t.id;
                            _status = null;
                          });
                          _refresh();
                        },
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PanelSearchField(
                  key: ValueKey('report-search-$_searchGen'),
                  hint: 'Search by code, name…',
                  onChanged: (v) {
                    if (v == _search) return;
                    _search = v;
                    _refresh();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: 'Reset',
                child: OutlinedButton(
                  onPressed: hasFilters ? _reset : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    foregroundColor: c.action,
                    side: BorderSide(color: hasFilters ? c.action : c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.restart_alt_rounded, size: 18), SizedBox(width: 4), Text('Reset')],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _FilterPill(
                key: const ValueKey('report-range'),
                icon: Icons.date_range_outlined,
                label: rangeText,
                active: _range != null,
                onTap: _pickRange,
                onClear: _range == null ? null : _clearRange,
              ),
              if (statuses.isNotEmpty)
                _FilterPill(
                  key: const ValueKey('report-status'),
                  icon: Icons.flag_outlined,
                  label: _status ?? 'All Statuses',
                  active: _status != null,
                  onTap: () => _pickStatus(statuses),
                  onClear: _status == null ? null : _clearStatus,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chart(ReportChart ch) {
    final data = ch.data;
    const empty = 'No historical chart data for selected range';
    final labels = [for (final d in data) str(d, const ['name'])];
    // The web's tooltip: the label, then "<name || Value>: n" (en-IN) for
    // each series, even a single one.
    List<kit.ChartTipRow> Function(int) tipRows(List<kit.ChartSeries> series) => (i) => [
      for (final s in series)
        kit.ChartTipRow(Fmt.number(i < s.values.length ? s.values[i] : 0), name: s.name, color: s.colorAt(i)),
    ];
    if (ch.type == 'area') {
      final keys = ch.keys.isEmpty ? [('value', 'Value', ch.color.isEmpty ? '#3b82f6' : ch.color)] : ch.keys;
      final series = [
        for (final (i, k) in keys.indexed)
          kit.ChartSeries(
            k.$2.isEmpty ? k.$1 : k.$2,
            [for (final d in data) numOr(d, [k.$1])],
            parseHexColor(k.$3) ?? chartPalette[i % chartPalette.length],
          ),
      ];
      return ChartCard(
        title: ch.title,
        isEmpty: data.isEmpty,
        emptyText: empty,
        child: kit.CartesianChart(
          kind: kit.ChartKind.area,
          labels: labels,
          series: series,
          height: 200,
          tooltipRows: tipRows(series),
        ),
      );
    }
    if (ch.type == 'pie') {
      return ChartCard(
        title: ch.title,
        isEmpty: data.isEmpty,
        emptyText: empty,
        child: DonutChart(
          points: [
            // Slices take the palette in order.
            for (final (i, d) in data.indexed)
              ChartPoint(
                str(d, const ['name']),
                numOr(d, const ['value']),
                color: chartPalette[i % chartPalette.length],
              ),
          ],
        ),
      );
    }
    // Any other type: columns of `value` named "Count", each bar coloured
    // like the web's cells: the point's `color`, else palette[i].
    final series = [
      kit.ChartSeries(
        'Count',
        [for (final d in data) numOr(d, const ['value'])],
        parseHexColor(ch.color) ?? chartPalette.first,
        colors: [
          for (final (i, d) in data.indexed)
            parseHexColor(str(d, const ['color'])) ?? chartPalette[i % chartPalette.length],
        ],
      ),
    ];
    return ChartCard(
      title: ch.title,
      isEmpty: data.isEmpty,
      emptyText: empty,
      child: kit.CartesianChart(labels: labels, series: series, height: 200, tooltipRows: tipRows(series)),
    );
  }
}

/// The date range sheet: the web's presets, a custom From / To (no future
/// dates) and Clear. Pops (preset, range); (null, null) clears.
class _RangeSheet extends StatelessWidget {
  const _RangeSheet({required this.preset, required this.range});
  final String? preset;
  final DateTimeRange? range;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final f = DateFormat('dd-MMM-yyyy');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Date range', style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary)),
            const SizedBox(height: 8),
            for (final p in reportPresets)
              Builder(
                builder: (context) {
                  final r = reportPresetRange(p);
                  final on = p == preset;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      p,
                      style: AppFonts.panel(
                        size: 14,
                        weight: on ? FontWeight.w700 : FontWeight.w500,
                        color: on ? c.action : c.textPrimary,
                      ),
                    ),
                    trailing: on ? Icon(Icons.check_rounded, color: c.action) : null,
                    onTap: () => Navigator.of(context).pop((p, r)),
                  );
                },
              ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_calendar_outlined),
              title: Text(
                preset == null && range != null
                    ? 'Custom: ${f.format(range!.start)} → ${f.format(range!.end)}'
                    : 'Custom range…',
                style: AppFonts.panel(size: 14, color: c.textPrimary),
              ),
              onTap: () async {
                final now = DateTime.now();
                final r = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(now.year - 10),
                  lastDate: now,
                  initialDateRange: range != null && !range!.end.isAfter(now) ? range : null,
                );
                if (r != null && context.mounted) Navigator.of(context).pop((null, r));
              },
            ),
            if (range != null)
              TextButton(onPressed: () => Navigator.of(context).pop((null, null)), child: const Text('Clear')),
          ],
        ),
      ),
    );
  }
}

/// The web's module icons (lucide / Ant Design names from GET /reports/modules).
IconData reportModuleIcon(String name) => switch (name) {
  'Users' => Icons.people_alt_outlined,
  'ClipboardList' => Icons.assignment_outlined,
  'CreditCard' => Icons.credit_card_rounded,
  'Building2' => Icons.apartment_outlined,
  'Image' => Icons.image_outlined,
  'Award' => Icons.workspace_premium_outlined,
  'BarChart3' => Icons.bar_chart_rounded,
  'Boxes' => Icons.inventory_2_outlined,
  'FolderOpen' => Icons.folder_open_outlined,
  'Project' => Icons.view_kanban_outlined,
  'Experiment' => Icons.science_outlined,
  'Truck' => Icons.local_shipping_outlined,
  'UserCog' => Icons.manage_accounts_outlined,
  'Settings' => Icons.settings_outlined,
  _ => Icons.insights_outlined,
};

/// The module list: icon, name and description; the current one ticked.
class _ModuleSheet extends StatelessWidget {
  const _ModuleSheet({required this.modules, required this.selected});
  final List<ReportModule> modules;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Module', style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary)),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
              children: [
                for (final m in modules)
                  Builder(
                    builder: (context) {
                      final on = m.key == selected;
                      return ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        tileColor: on ? c.action.withValues(alpha: c.isDark ? 0.16 : 0.07) : null,
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: on ? c.action : c.bgMuted,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(reportModuleIcon(m.icon), size: 19, color: on ? Colors.white : c.textSecondary),
                        ),
                        title: Text(
                          m.name,
                          style: AppFonts.panel(
                            size: 14,
                            weight: on ? FontWeight.w700 : FontWeight.w600,
                            color: on ? c.action : c.textPrimary,
                          ),
                        ),
                        subtitle: m.description.isEmpty
                            ? null
                            : Text(
                                m.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 11.5, color: c.textMuted),
                              ),
                        trailing: on ? Icon(Icons.check_rounded, color: c.action) : null,
                        onTap: () => Navigator.of(context).pop(m.key),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A short single-choice list ('' = [all]).
class _OptionSheet extends StatelessWidget {
  const _OptionSheet({required this.title, required this.options, required this.selected, required this.all});
  final String title;
  final List<String> options;
  final String selected;
  final String all;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(title, style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary)),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
              children: [
                for (final o in options)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    title: Text(
                      o.isEmpty ? all : o,
                      style: AppFonts.panel(
                        size: 14,
                        weight: o == selected ? FontWeight.w700 : FontWeight.w500,
                        color: o == selected ? c.action : c.textPrimary,
                      ),
                    ),
                    trailing: o == selected ? Icon(Icons.check_rounded, color: c.action) : null,
                    onTap: () => Navigator.of(context).pop(o),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A compact filter button: icon and current value; orange with a clear ×
/// once something is picked.
class _FilterPill extends StatelessWidget {
  const _FilterPill({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.onClear,
  });
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tone = active ? c.action : c.textSecondary;
    return Material(
      color: active ? c.action.withValues(alpha: c.isDark ? 0.16 : 0.08) : c.bgCard,
      shape: StadiumBorder(side: BorderSide(color: active ? c.action : c.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 8, onClear == null ? 12 : 4, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: tone),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12.5, weight: active ? FontWeight.w700 : FontWeight.w500, color: tone),
                ),
              ),
              if (onClear == null) ...[
                const SizedBox(width: 2),
                Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: tone),
              ] else
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onClear,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 15, color: tone),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// KPI tiles two a row, each row as tall as its taller tile.
class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth > 640 ? 4 : 2;
        return Column(
          children: [
            for (var i = 0; i < tiles.length; i += cols) ...[
              if (i > 0) const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = i; j < i + cols; j++) ...[
                      if (j > i) const SizedBox(width: 10),
                      Expanded(child: j < tiles.length ? Reveal(index: j, child: tiles[j]) : const SizedBox()),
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

/// One KPI of GET /reports/summary: tinted icon, the figure, the full label.
class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.caption = '',
  });
  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppFonts.panel(size: 22, weight: FontWeight.w800, color: c.textPrimary)),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted, height: 1.25),
          ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 11, color: c.textSubtle),
            ),
          ],
        ],
      ),
    );
  }
}

/// One record of GET /reports/data: the first column is the title with the
/// status-like columns as tags beside it; the rest in two columns of label /
/// value, money-like values bold.
class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.row, required this.columns});
  final Json row;
  final List<ReportColumn> columns;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    // Only the server's columns, like the web table.
    final cols = columns;
    if (cols.isEmpty) return const SizedBox.shrink();
    final head = cols.first;
    final tags = [
      for (final col in cols.skip(1))
        if (reportIsTag(col.typeKey) && reportCell(row[col.key]) != '—') reportCell(row[col.key]),
    ];
    final rest = cols.skip(1).where((col) => !reportIsTag(col.typeKey)).toList();
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The title, with the tags on the right (up to half the width).
          LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    reportCell(row[head.key]),
                    style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.5),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 4,
                      runSpacing: 4,
                      children: [for (final t in tags) Pill(t, color: reportTagColor(c, t), dense: true)],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (rest.isNotEmpty) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final w = (box.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final col in rest)
                      SizedBox(
                        width: w,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(col.title, style: AppFonts.panel(size: 11, color: c.textMuted)),
                            const SizedBox(height: 2),
                            Text(
                              reportCell(row[col.key]),
                              style: AppFonts.panel(
                                size: 13,
                                weight: reportIsMoney(col.typeKey) ? FontWeight.w700 : FontWeight.w500,
                                color: reportCell(row[col.key]) == '—' ? c.textSubtle : c.textPrimary,
                              ),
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
