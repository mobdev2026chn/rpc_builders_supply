import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'activities_screens.dart';
import 'crm_core_widgets.dart';
import 'lead_actions.dart';

// The non-list views of the web Leads page (SZe): Lead History (lZe —
// Converted / Inactive / Lead Activities), Deleted Leads History (B1),
// Sales Ranking (the "performance" tab), and the Converted Lead page (YZe).

final _d = DateFormat('dd MMM yyyy');
final _dt = DateFormat('dd MMM yyyy, hh:mm a');
String _fmtDate(DateTime? d) => d == null ? '—' : _d.format(d.toLocal());
String _fmtDateTime(DateTime? d) => d == null ? '—' : _dt.format(d.toLocal());

/// o0 / qZe: `referel` → Referral, otherwise the source capitalised (blank = Website).
String leadHistorySourceLabel(String s) {
  final v = s.isEmpty ? 'website' : s.toLowerCase();
  if (v == 'referel' || v == 'referral') return 'Referral';
  return v[0].toUpperCase() + v.substring(1);
}

String _orDash(String s) => s.isEmpty ? '—' : s;

/// JS truthiness for the `a || b` fallbacks of the web.
bool _truthy(Object? v) => v != null && v != false && v != '' && v != 0;

/// The first truthy value of [keys] in [m] as text ('' when none).
String _firstOf(Map m, List<String> keys) {
  for (final k in keys) {
    if (_truthy(m[k])) return '${m[k]}';
  }
  return '';
}

/// l0: the assigned staff name, '' when unassigned or an agent placeholder.
String _staffNameOf(Json rec) {
  final raw = rec['assignedTo'];
  final name = raw is Map ? _firstOf(raw, const ['fullName', 'name', 'email']) : (_truthy(raw) ? '$raw' : '');
  final s = name.trim();
  return s.isNotEmpty && !s.startsWith('Agent: ') ? s : '';
}

final _conversionRe = RegExp(
  'converted from lead|converted to customer|converted into customer|converted and removed',
  caseSensitive: false,
);
bool _isConversionLog(Json l) =>
    _conversionRe.hasMatch('${str(l, const ['action'])} ${str(l, const ['description'])}');

/// `m[k1] || m[k2] || …` as a date (ISO or the lead sub-document formats).
DateTime? _dateAt(Json m, List<String> keys) {
  for (final k in keys) {
    if (!_truthy(m[k])) continue;
    return dateOrNull(m, [k]) ?? parseLooseDate('${m[k]}');
  }
  return null;
}

List<Json> _logs(Json rec) => asJsonList(rec['activityLogs']);
DateTime? _ts(Json l) => dateOrNull(l, const ['timestamp']);

/// d0: the newest log matching [test].
Json? _latestLog(Json rec, bool Function(Json) test) {
  final list = _logs(rec).where(test).toList()
    ..sort((a, b) => (_ts(b) ?? DateTime(0)).compareTo(_ts(a) ?? DateTime(0)));
  return list.firstOrNull;
}

/// oZe: the oldest log with a timestamp.
Json? _earliestLog(Json rec) {
  final list = _logs(rec).where((l) => _ts(l) != null).toList()..sort((a, b) => _ts(a)!.compareTo(_ts(b)!));
  return list.firstOrNull;
}

// ─── Lead visibility (the `leads` memo of SZe that Lead History receives) ───

/// The leads the web hands to Lead History: not converted, not already a
/// customer (isLeadAlreadyConverted), and visible to the signed-in user
/// (super admin, Other Access, agent logins' agents, assigned to the user).
List<CrmLead> leadHistoryLeads(List<CrmLead> leads, List<Json> customers, CrmUserScope scope) => [
  for (final l in leads)
    if (!_truthy(l.raw['isConverted']) && !leadHasCustomer(l.raw, customers) && scope.seesListLead(l.raw)) l,
];

// ─── History rows (sZe / cZe) and filters (p0) ───────────────────────────────

/// One row of the Converted / Inactive lists.
class LeadHistoryRow {
  LeadHistoryRow({
    required this.id,
    required this.leadId,
    required this.name,
    required this.mobile,
    required this.source,
    required this.staff,
    required this.date,
    this.customerId = '',
    this.email = '',
    this.convertedBy = '',
    this.leadCreatedAt,
    this.leadDate,
    this.reason = '',
    this.automated = false,
    this.lead,
  });

  final String id;
  final String leadId;
  final String customerId;
  final String name;
  final String mobile;
  final String email;
  final String source;
  final String staff;

  /// convertedAt (Converted tab) / inactivatedAt (Inactive tab).
  final DateTime? date;
  final String convertedBy;
  final DateTime? leadCreatedAt;
  final DateTime? leadDate;
  final String reason;
  final bool automated;
  final CrmLead? lead;

  String get staffKey => staff.isEmpty ? 'Unassigned' : staff;

  /// sZe: customers that carry a Lead ID.
  static List<LeadHistoryRow> converted(List<Json> customers) => [
    for (final c in customers)
      if ('${c['leadId'] ?? ''}'.trim().isNotEmpty)
        () {
          final conv = _latestLog(c, _isConversionLog);
          final created = _earliestLog(c);
          return LeadHistoryRow(
            id: _firstOf(c, const ['_id', 'id']),
            leadId: '${c['leadId']}',
            customerId: _firstOf(c, const ['customerId']),
            name: _orDash(_firstOf(c, const ['name', 'customerName'])),
            mobile: _firstOf(c, const ['mobile', 'phone']),
            email: _firstOf(c, const ['email']),
            source: (_firstOf(c, const ['source']).isEmpty ? 'website' : _firstOf(c, const ['source'])).toLowerCase(),
            staff: _staffNameOf(c),
            convertedBy: conv != null && _truthy(conv['performedBy'])
                ? '${conv['performedBy']}'
                : (_truthy(c['assignedBy']) ? '${c['assignedBy']}' : '—'),
            date: (conv == null ? null : _ts(conv)) ?? dateOrNull(c, const ['createdAt']),
            leadCreatedAt: created != null && !identical(created, conv) ? _ts(created) : null,
          );
        }(),
  ];

  /// cZe: the inactive leads (isActive === false).
  static List<LeadHistoryRow> inactive(List<CrmLead> leads) => [
    for (final l in leads.where((l) => l.raw['isActive'] == false))
      () {
        final log = _latestLog(l.raw, (x) {
          final a = str(x, const ['action']);
          return RegExp('automated inactivation', caseSensitive: false).hasMatch(a) ||
              (RegExp('status changed', caseSensitive: false).hasMatch(a) &&
                  RegExp('inactive', caseSensitive: false).hasMatch(str(x, const ['description'])));
        });
        final staff = _staffNameOf(l.raw);
        final source = _firstOf(l.raw, const ['source']);
        return LeadHistoryRow(
          id: l.id,
          leadId: _firstOf(l.raw, const ['leadId']),
          name: _orDash(_firstOf(l.raw, const ['customerName'])),
          mobile: _firstOf(l.raw, const ['mobile']),
          source: (source.isEmpty ? 'website' : source).toLowerCase(),
          staff: staff,
          reason: l.inactivatedReason.isNotEmpty
              ? l.inactivatedReason
              : (log != null && str(log, const ['description']).isNotEmpty
                    ? str(log, const ['description'])
                    : (staff.isNotEmpty ? 'Marked inactive' : 'Unassigned beyond the inactivity period')),
          date: (log == null ? null : _ts(log)) ?? dateOrNull(l.raw, const ['updatedAt']),
          leadDate: dateOrNull(l.raw, const ['leadDate', 'createdAt', 'created_at']),
          automated:
              (log != null && RegExp('automated', caseSensitive: false).hasMatch(str(log, const ['action']))) ||
              RegExp('automatically', caseSensitive: false).hasMatch(l.inactivatedReason),
          lead: l,
        );
      }(),
  ];
}

/// p0 `filtered`: search (name, mobile, email, lead / customer ID), source,
/// staff ('Unassigned' for none) and the date range on convertedAt /
/// inactivatedAt; newest first like the table's default sort.
List<LeadHistoryRow> filterLeadHistoryRows(
  List<LeadHistoryRow> rows, {
  String query = '',
  Set<String> sources = const {},
  Set<String> staff = const {},
  DateTimeRange? range,
}) {
  final q = query.trim().toLowerCase();
  final list = rows.where((r) {
    if (q.isNotEmpty && ![r.name, r.mobile, r.email, r.leadId, r.customerId].any((v) => v.toLowerCase().contains(q))) {
      return false;
    }
    if (sources.isNotEmpty && !sources.contains(r.source)) return false;
    if (staff.isNotEmpty && !staff.contains(r.staffKey)) return false;
    if (range != null) {
      final d = r.date?.toLocal();
      if (d == null) return false;
      final s = DateTime(range.start.year, range.start.month, range.start.day);
      final e = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59, 999);
      if (d.isBefore(s) || d.isAfter(e)) return false;
    }
    return true;
  }).toList();
  list.sort((a, b) => (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0)));
  return list;
}

/// The web's CSV downloads (every cell quoted, `"` doubled).
String leadHistoryCsv(List<String> headers, List<List<Object?>> rows) {
  String cell(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
  return [headers.map(cell).join(','), for (final r in rows) r.map(cell).join(',')].join('\n');
}

/// Saves [headers] + [rows] as `<fileBase>_<YYYY-MM-DD>.csv`. True when saved.
Future<bool> _saveCsv(String fileBase, List<String> headers, List<List<Object?>> rows) async {
  final stamp = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  final uri = await fp.FilePicker.saveFile(
    fileName: '${fileBase}_$stamp.csv',
    bytes: Uint8List.fromList(utf8.encode(leadHistoryCsv(headers, rows))),
    mimeType: 'text/csv',
    dialogTitle: 'Save export',
  );
  return uri != null;
}

// ─── Leads History ───────────────────────────────────────────────────────────

class LeadsHistoryScreen extends StatefulWidget {
  const LeadsHistoryScreen({super.key, this.initialTab, this.embedded = false});

  /// `converted` (default), `inactive`, `activities` or `deleted`.
  final String? initialTab;
  final bool embedded;

  @override
  State<LeadsHistoryScreen> createState() => _LeadsHistoryScreenState();
}

class _LeadsHistoryScreenState extends State<LeadsHistoryScreen> {
  List<CrmLead>? _leads;
  List<Json> _customers = const [];
  Object? _error;
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final repo = CrmCoreRepository.of(context);
    setState(() => _loading = true);
    try {
      final leads = await repo.leads();
      // useGetCustomersQuery runs for every user; a refused call just lists no conversions.
      final customers = await repo.customers().catchError((_) => <Json>[]);
      if (!mounted) return;
      setState(() {
        _leads = leads;
        _customers = customers;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_leads == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _markChanged() {
    _changed = true;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = LeadPerms.of(context);
    // Deleted Leads History is the web's "Deleted History" button (canDelete).
    final tabs = [
      'converted',
      'inactive',
      'activities',
      if (!widget.embedded && perms.canDelete) 'deleted',
    ];
    final initial = tabs.indexOf(widget.initialTab ?? 'converted').clamp(0, tabs.length - 1);
    final leads = _leads == null ? null : leadHistoryLeads(_leads!, _customers, perms.scope);
    final converted = LeadHistoryRow.converted(_customers);
    final inactive = leads == null ? <LeadHistoryRow>[] : LeadHistoryRow.inactive(leads);

    final tabBar = TabBar(
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      labelPadding: const EdgeInsets.symmetric(horizontal: 14),
      tabs: [
        for (final t in tabs)
          Tab(
            text: switch (t) {
              'converted' => 'Converted to Customer (${converted.length})',
              'inactive' => 'Inactive Leads (${inactive.length})',
              'activities' => 'Lead Activities',
              _ => 'Deleted History',
            },
          ),
      ],
    );

    final tabBody = leads == null
        ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
        : TabBarView(
            children: [
              for (final t in tabs)
                switch (t) {
                  'converted' => _HistoryTab(
                    key: const PageStorageKey('converted'),
                    rows: converted,
                    converted: true,
                    onRefresh: _load,
                    canExport: perms.canExport,
                  ),
                  'inactive' => _HistoryTab(
                    key: const PageStorageKey('inactive'),
                    rows: inactive,
                    converted: false,
                    onRefresh: _load,
                    canExport: perms.canExport,
                    onMarkActive: perms.canUpdate
                        ? (lead) async {
                            if (await markLeadActive(context, lead)) _markChanged();
                          }
                        : null,
                  ),
                  'activities' => const ActivitiesScreen(scope: 'lead', embedded: true),
                  _ => _DeletedTab(onRestored: _markChanged),
                },
            ],
          );

    if (widget.embedded) {
      return DefaultTabController(
        length: tabs.length,
        initialIndex: initial,
        child: Column(
          children: [
            Material(
              color: c.bgCard,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [tabBar, Divider(height: 1, color: c.borderSubtle)],
              ),
            ),
            Expanded(child: tabBody),
          ],
        ),
      );
    }

    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'leads',
      title: 'Lead History',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) context.pop(_changed);
        },
        child: DefaultTabController(
          length: tabs.length,
          initialIndex: initial,
          child: Scaffold(
            appBar: AppBar(
              title: const LiveTitle(Text('Lead History')),
              flexibleSpace: const AppBarSkyline(),
              actions: [
                IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
              ],
              bottom: tabBar,
            ),
            body: tabBody,
          ),
        ),
      ),
    );
  }
}

class _HistoryTab extends StatefulWidget {
  const _HistoryTab({
    super.key,
    required this.rows,
    required this.converted,
    required this.onRefresh,
    this.onMarkActive,
    this.canExport = false,
  });

  final List<LeadHistoryRow> rows;
  final bool converted;
  final Future<void> Function() onRefresh;
  final Future<void> Function(CrmLead lead)? onMarkActive;

  /// The tab bar's Export (Converted / Inactive tabs only).
  final bool canExport;

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  String _q = '';
  Set<String> _sources = {};
  Set<String> _staff = {};
  DateTimeRange? _range;
  int _page = 1;
  int _pageSize = 10;
  int _searchEpoch = 0;

  bool get _hasFilters => _q.trim().isNotEmpty || _sources.isNotEmpty || _staff.isNotEmpty || _range != null;

  void _set(VoidCallback f) => setState(() {
    f();
    _page = 1;
  });

  List<LeadHistoryRow> get _filtered =>
      filterLeadHistoryRows(widget.rows, query: _q, sources: _sources, staff: _staff, range: _range);

  bool _exporting = false;

  /// The tab Export: GET /leads/history/export?type=…, then the rows matching
  /// the filters with the table's columns (`lead_history_<type>_YYYY-MM-DD.csv`).
  Future<void> _export(List<LeadHistoryRow> rows) async {
    setState(() => _exporting = true);
    final converted = widget.converted;
    try {
      await CrmCoreRepository.of(context).exportLeadHistory(converted ? 'converted' : 'inactive');
      if (!mounted) return;
      if (rows.isEmpty) {
        showSnack(context, 'No lead history records to export.');
        return;
      }
      final saved = await _saveCsv(
        converted ? 'lead_history_converted' : 'lead_history_inactive',
        converted
            ? const [
                'Lead ID',
                'Customer ID',
                'Customer Name',
                'Mobile',
                'Source',
                'Assigned Staff',
                'Lead Created',
                'Converted By',
                'Converted On',
              ]
            : const [
                'Lead ID',
                'Customer Name',
                'Mobile',
                'Source',
                'Assigned Staff',
                'Lead Date',
                'Inactive Since',
                'Reason',
              ],
        [
          for (final r in rows)
            converted
                ? [
                    r.leadId,
                    r.customerId,
                    r.name,
                    r.mobile,
                    leadHistorySourceLabel(r.source),
                    r.staffKey,
                    _fmtDate(r.leadCreatedAt),
                    r.convertedBy,
                    _fmtDateTime(r.date),
                  ]
                : [
                    r.leadId,
                    r.name,
                    r.mobile,
                    leadHistorySourceLabel(r.source),
                    r.staffKey,
                    _fmtDate(r.leadDate),
                    _fmtDateTime(r.date),
                    r.reason,
                  ],
        ],
      );
      if (saved && mounted) showSnack(context, 'Lead history exported successfully.');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final rows = _filtered;
    final dateLabel = widget.converted ? 'Converted' : 'Inactive';
    final sourceOptions = widget.rows.map((r) => r.source).toSet().toList()..sort();
    final staffOptions = widget.rows.map((r) => r.staffKey).toSet().toList()
      ..sort((a, b) => a == 'Unassigned' ? 1 : (b == 'Unassigned' ? -1 : a.compareTo(b)));
    final now = DateTime.now();
    bool thisMonth(DateTime? d) => d != null && d.toLocal().year == now.year && d.toLocal().month == now.month;
    final fmt = DateFormat('dd-MMM-yyyy');

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
        children: [
          if (widget.canExport)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CrmHeaderButton(
                  label: 'Export',
                  icon: Icons.download_outlined,
                  loading: _exporting,
                  onPressed: () => _export(rows),
                ),
              ),
            ),
          PanelSearchField(
            key: ValueKey('history-search-$_searchEpoch'),
            hint: 'Search by name, mobile, lead / customer ID…',
            onChanged: (v) => _set(() => _q = v),
          ),
          FilterChipRow(
            canReset: _hasFilters,
            onReset: () => _set(() {
              _q = '';
              _searchEpoch++;
              _sources = {};
              _staff = {};
              _range = null;
            }),
            chips: [
              DropdownFilterChip(
                label: filterLabel('All Sources', _sources.map(leadHistorySourceLabel)),
                active: _sources.isNotEmpty,
                onTap: () async {
                  final v = await pickFilter(
                    context,
                    title: 'Source',
                    options: sourceOptions,
                    selected: _sources,
                    labelOf: leadHistorySourceLabel,
                  );
                  if (v != null) _set(() => _sources = v);
                },
              ),
              DropdownFilterChip(
                label: filterLabel('All Staff', _staff),
                active: _staff.isNotEmpty,
                onTap: () async {
                  final v = await pickFilter(context, title: 'Staff', options: staffOptions, selected: _staff);
                  if (v != null) _set(() => _staff = v);
                },
              ),
              DropdownFilterChip(
                label: _range == null
                    ? '$dateLabel From – To'
                    : '${fmt.format(_range!.start)} – ${fmt.format(_range!.end)}',
                active: _range != null,
                onTap: () async {
                  final res = await showCompactDateRangePicker(
                    context,
                    firstDate: DateTime(now.year - 5),
                    lastDate: DateTime(now.year + 1),
                    initialRange: _range,
                  );
                  if (res != null) _set(() => _range = res.cleared ? null : res.range);
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          KpiGrid(
            tiles: widget.converted
                ? [
                    CrmKpiCard(
                      title: 'Converted Leads',
                      value: '${rows.length}',
                      subtext: 'Matching filters',
                      icon: Icons.person_add_alt_1_outlined,
                      color: c.success,
                    ),
                    CrmKpiCard(
                      title: 'This Month',
                      value: '${rows.where((r) => thisMonth(r.date)).length}',
                      subtext: 'Converted this month',
                      icon: Icons.calendar_month_outlined,
                      color: c.action,
                    ),
                    CrmKpiCard(
                      title: 'Staff Involved',
                      value: '${rows.map((r) => r.staff).where((s) => s.isNotEmpty).toSet().length}',
                      subtext: 'Assigned staff',
                      icon: Icons.groups_outlined,
                      color: c.primary,
                    ),
                  ]
                : [
                    CrmKpiCard(
                      title: 'Inactive Leads',
                      value: '${rows.length}',
                      subtext: 'Matching filters',
                      icon: Icons.block_outlined,
                      color: c.action,
                    ),
                    CrmKpiCard(
                      title: 'Auto-Inactivated',
                      value: '${rows.where((r) => r.automated).length}',
                      subtext: 'By inactivity rule',
                      icon: Icons.timer_off_outlined,
                      color: c.warning,
                    ),
                    CrmKpiCard(
                      title: 'Unassigned',
                      value: '${rows.where((r) => r.staff.isEmpty).length}',
                      subtext: 'No staff assigned',
                      icon: Icons.person_off_outlined,
                      color: c.primary,
                    ),
                  ],
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            CrmEmptyCard(widget.converted ? 'No converted leads found' : 'No inactive leads')
          else ...[
            for (final r in PagerBar.slice(rows, _page, _pageSize))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: widget.converted ? _convertedCard(r) : _inactiveCard(r),
              ),
            PagerBar(
              total: rows.length,
              page: _page,
              pageSize: _pageSize,
              sizes: const [10, 20, 50, 100],
              noun: widget.converted ? 'converted leads' : 'inactive leads',
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _pageSize = s;
                _page = 1;
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _convertedCard(LeadHistoryRow r) {
    final c = context.panel;
    return PanelCard(
      onTap: () => context.push('/staff/leads/converted/${r.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IdChip(r.leadId.isEmpty ? '—' : r.leadId),
              const SizedBox(width: 6),
              MiniTag(r.customerId.isEmpty ? '—' : r.customerId, color: c.success),
              const Spacer(),
              MiniTag(leadHistorySourceLabel(r.source), color: c.info),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            r.name,
            style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 4),
          _line(RpcIcons.call, r.mobile.isEmpty ? '—' : r.mobile),
          _line(Icons.person_outline_rounded, r.staff.isEmpty ? 'Unassigned' : r.staff),
          _line(Icons.event_outlined, 'Lead Created: ${_fmtDate(r.leadCreatedAt)}'),
          _line(Icons.how_to_reg_outlined, 'Converted By: ${r.convertedBy}'),
          _line(Icons.check_circle_outline_rounded, 'Converted On: ${_fmtDateTime(r.date)}'),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => context.push('/staff/leads/converted/${r.id}'),
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('View lead'),
              ),
              TextButton.icon(
                onPressed: () => context.push('/staff/customers/${r.id.isEmpty ? r.customerId : r.id}'),
                icon: const Icon(Icons.person_add_alt_outlined, size: 18),
                label: const Text('Open customer profile'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _inactiveCard(LeadHistoryRow r) {
    final c = context.panel;
    final lead = r.lead!;
    return PanelCard(
      onTap: () => context.push('/staff/leads/${r.id}', extra: lead),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IdChip(r.leadId.isEmpty ? '—' : r.leadId),
              const Spacer(),
              MiniTag(leadHistorySourceLabel(r.source), color: c.info),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            r.name,
            style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 4),
          _line(RpcIcons.call, r.mobile.isEmpty ? '—' : r.mobile),
          _line(Icons.person_outline_rounded, r.staff.isEmpty ? 'Unassigned' : r.staff),
          _line(Icons.event_outlined, 'Lead Date: ${_fmtDate(r.leadDate)}'),
          _line(Icons.timer_off_outlined, 'Inactive Since: ${_fmtDateTime(r.date)}'),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (r.automated) ...[MiniTag('Auto', color: c.action), const SizedBox(width: 6)],
              Expanded(
                child: Text(r.reason, style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => context.push('/staff/leads/${r.id}', extra: lead),
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('View lead'),
              ),
              if (widget.onMarkActive != null)
                TextButton.icon(
                  onPressed: () => widget.onMarkActive!(lead),
                  icon: Icon(Icons.check_circle_outline, size: 18, color: c.success),
                  label: Text('Mark Active', style: TextStyle(color: c.success)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(IconData icon, String text) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Icon(icon, size: 14, color: c.textSubtle),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 12.5, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Deleted Leads History (B1: GET /deleted-records) ────────────────────────

/// B1's search: label, sub-label, status at deletion and the deleter.
bool deletedLeadMatches(DeletedRecord r, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return [
    str(r.raw, const ['label']),
    str(r.raw, const ['subLabel']),
    str(r.raw, const ['status']),
    str(r.raw, const ['deletedBy.name']),
    str(r.raw, const ['deletedBy.formatted']),
  ].where((s) => s.isNotEmpty).any((s) => s.toLowerCase().contains(q));
}

class _DeletedTab extends StatefulWidget {
  const _DeletedTab({required this.onRestored});
  final VoidCallback onRestored;

  @override
  State<_DeletedTab> createState() => _DeletedTabState();
}

class _DeletedTabState extends State<_DeletedTab> {
  late Future<List<DeletedRecord>> _future;
  String _q = '';
  int _page = 1;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _future = CrmCoreRepository.of(context).deletedLeads();
  }

  Future<void> _reload() async {
    setState(() => _future = CrmCoreRepository.of(context).deletedLeads());
    await _future.catchError((_) => <DeletedRecord>[]);
  }

  Future<void> _restore(DeletedRecord r) async {
    final ok = await confirmAction(
      context,
      title: 'Restore Lead',
      message: 'Restore "${r.label}" back to the list?',
      confirmLabel: 'Restore',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(r.id));
    try {
      final msg = await CrmCoreRepository.of(context).restoreDeletedMessage(r.id);
      if (!mounted) return;
      showSnack(context, msg.isEmpty ? '${r.label} restored successfully.' : msg);
      widget.onRestored();
      await _reload();
    } catch (e) {
      if (!mounted) return;
      showErrorSnack(context, e);
      await _reload();
    } finally {
      if (mounted) setState(() => _busy.remove(r.id));
    }
  }

  Future<void> _purge(DeletedRecord r) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Permanently',
      message: '"${r.label}" will be erased forever and cannot be restored. Continue?',
      confirmLabel: 'Delete Forever',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(r.id));
    try {
      final msg = await CrmCoreRepository.of(context).purgeDeletedMessage(r.id);
      if (!mounted) return;
      showSnack(context, msg.isEmpty ? '${r.label} permanently deleted.' : msg);
      await _reload();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy.remove(r.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final superAdmin = staffPermissions(context).isSuperAdmin;
    return FutureBuilder<List<DeletedRecord>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const LoadingView();
        if (snap.hasError) return MessageView.error(snap.error!, onRetry: _reload);
        final list = (snap.data ?? const <DeletedRecord>[]).where((r) => deletedLeadMatches(r, _q)).toList()
          ..sort((a, b) => (b.deletedAt ?? DateTime(0)).compareTo(a.deletedAt ?? DateTime(0)));
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
            children: [
              PanelSearchField(
                hint: 'Search deleted leads...',
                onChanged: (v) => setState(() {
                  _q = v;
                  _page = 1;
                }),
              ),
              const SizedBox(height: 8),
              Text(
                'Restored records go back to the lead list with all their original details.'
                '${superAdmin ? ' Permanent deletion cannot be undone.' : ' Only Super Admin can delete records '
                    'permanently.'}',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
              const SizedBox(height: 10),
              if (list.isEmpty)
                const CrmEmptyCard('No deleted leads', icon: Icons.delete_outline_rounded)
              else ...[
                for (final r in PagerBar.slice(list, _page, 10))
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: _card(r, superAdmin)),
                // pageSize 10, hideOnSinglePage.
                if (list.length > 10)
                  PagerBar(
                    total: list.length,
                    page: _page,
                    pageSize: 10,
                    sizes: const [10],
                    onPage: (p) => setState(() => _page = p),
                    onPageSize: (_) {},
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _card(DeletedRecord r, bool superAdmin) {
    final c = context.panel;
    final status = str(r.raw, const ['status']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            str(r.raw, const ['label']),
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          if (str(r.raw, const ['subLabel']).isNotEmpty)
            Text(str(r.raw, const ['subLabel']), style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 6),
          InfoRow('Status at Deletion', status.isEmpty ? '—' : status),
          InfoRow('Deleted By', str(r.raw, const ['deletedBy.formatted', 'deletedBy.name'], '—')),
          InfoRow('Deleted On', _fmtDateTime(dateOrNull(r.raw, const ['deletedAt']))),
          const SizedBox(height: 4),
          if (_busy.contains(r.id))
            const LinearProgressIndicator(minHeight: 2)
          else
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => _restore(r),
                  icon: Icon(Icons.restore_rounded, size: 18, color: c.success),
                  label: Text('Restore', style: TextStyle(color: c.success)),
                ),
                if (superAdmin)
                  TextButton.icon(
                    onPressed: () => _purge(r),
                    icon: Icon(Icons.delete_forever_outlined, size: 18, color: c.danger),
                    label: Text('Delete Permanently', style: TextStyle(color: c.danger)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// ─── Converted Lead view (YZe: GET /customers/:id + GET /rfqs) ───────────────

class LeadJourneyItem {
  LeadJourneyItem({
    required this.kind,
    required this.phase,
    required this.title,
    required this.detail,
    required this.by,
    required this.at,
  });
  final String kind; // created / converted / log / followup / reminder
  final String phase; // lead / converted / customer
  final String title;
  final String detail;
  final String by;
  final DateTime? at;
}

/// The journey memo of YZe for [customer] (+ the RFQs list).
class ConvertedLeadJourney {
  ConvertedLeadJourney._({
    required this.conversionTime,
    required this.convLog,
    required this.followups,
    required this.reminders,
    required this.journey,
    required this.leadCreatedAt,
  });

  final DateTime? conversionTime;
  final Json? convLog;

  /// Lead-period follow-ups (newest first) and task reminders (latest due first).
  final List<Json> followups;
  final List<Json> reminders;
  final List<LeadJourneyItem> journey;
  final DateTime? leadCreatedAt;

  int get afterCount => journey.where((j) => j.phase == 'customer').length;

  factory ConvertedLeadJourney.of(Json cu, List<Json> rfqs) {
    final logs = _logs(cu);
    // p1: the earliest conversion log, else the customer's createdAt.
    final convLogs = logs.where(_isConversionLog).toList()
      ..sort((a, b) => (_ts(a) ?? DateTime(0)).compareTo(_ts(b) ?? DateTime(0)));
    final convTimes = convLogs.map(_ts).whereType<DateTime>().toList()..sort();
    final conversionTime = convTimes.isNotEmpty ? convTimes.first : dateOrNull(cu, const ['createdAt']);
    final convLog = convLogs.firstOrNull;
    final hasLeadId = '${cu['leadId'] ?? ''}'.trim().isNotEmpty;

    // AXe: explicit fromLead, else created up to 5 s after the conversion.
    bool inLead(Json item, String key) {
      if (item['fromLead'] == true) return true;
      if (item['fromLead'] == false || !hasLeadId || conversionTime == null) return false;
      final t = dateOrNull(item, [key]);
      return t != null && !t.isAfter(conversionTime.add(const Duration(seconds: 5)));
    }

    const at = _dateAt;

    final journey = <LeadJourneyItem>[];
    for (final l in logs) {
      final isConv = identical(l, convLog);
      final isCreated = RegExp('lead created', caseSensitive: false).hasMatch(str(l, const ['action']));
      journey.add(
        LeadJourneyItem(
          kind: isConv ? 'converted' : (isCreated ? 'created' : 'log'),
          phase: isConv ? 'converted' : (inLead(l, 'timestamp') ? 'lead' : 'customer'),
          title: _truthy(l['action']) ? '${l['action']}' : 'Activity',
          detail: _firstOf(l, const ['description']).replaceAll(RegExp(r'<br\s*/?>'), '\n'),
          by: _truthy(l['performedBy']) ? '${l['performedBy']}' : 'System',
          at: _ts(l),
        ),
      );
    }
    final allFollowups = asJsonList(cu['followups']);
    final allReminders = asJsonList(cu['reminders']);
    for (final f in allFollowups) {
      final status = _firstOf(f, const ['status']);
      journey.add(
        LeadJourneyItem(
          kind: 'followup',
          phase: inLead(f, 'createdAt') ? 'lead' : 'customer',
          title: '${_truthy(f['type']) ? f['type'] : 'Follow-up'} follow-up${status.isEmpty ? '' : ' · $status'}',
          detail: _firstOf(f, const ['note']),
          by: _truthy(f['by']) ? '${f['by']}' : 'Staff',
          at: at(f, const ['date', 'createdAt']),
        ),
      );
    }
    for (final r in allReminders) {
      final title = _firstOf(r, const ['title']);
      final desc = _firstOf(r, const ['description']);
      final pr = _firstOf(r, const ['priority']);
      journey.add(
        LeadJourneyItem(
          kind: 'reminder',
          phase: inLead(r, 'createdAt') ? 'lead' : 'customer',
          title: 'Reminder: ${title.isEmpty ? 'Task' : title} · ${_truthy(r['status']) ? r['status'] : 'Pending'}',
          detail: [if (desc.isNotEmpty && desc != title) desc, if (pr.isNotEmpty) 'Priority: $pr'].join(' · '),
          by: _truthy(r['createdByName']) ? '${r['createdByName']}' : 'Staff',
          at: at(r, const ['dueDateTime', 'date', 'createdAt']),
        ),
      );
    }
    // RFQs raised while this was still a lead (and not already in the log text).
    final leadKeys = {'${cu['leadId'] ?? ''}'.trim().toLowerCase()}..remove('');
    final custKeys = {
      '${cu['customerId'] ?? ''}'.trim().toLowerCase(),
      '${cu['_id'] ?? ''}'.trim().toLowerCase(),
    }..remove('');
    final leadText = journey.where((j) => j.phase != 'customer').map((j) => '${j.title} ${j.detail}').join(' ');
    for (final r in rfqs) {
      final lk = '${r['leadId'] ?? ''}'.trim().toLowerCase();
      final ck = '${r['customerId'] ?? ''}'.trim().toLowerCase();
      if (!((lk.isNotEmpty && leadKeys.contains(lk)) || (ck.isNotEmpty && custKeys.contains(ck)))) continue;
      final created = dateOrNull(r, const ['createdAt']);
      if (conversionTime == null ||
          created == null ||
          created.isAfter(conversionTime.add(const Duration(seconds: 5)))) {
        continue;
      }
      final number = _firstOf(r, const ['rfqNumber']);
      if (number.isNotEmpty && leadText.contains(number)) continue;
      final items = asJsonList(r['items'] is List ? r['items'] : r['products']);
      final names = items.map((i) => _firstOf(i, const ['productName', 'name', 'product'])).where((n) => n.isNotEmpty);
      final createdBy = r['createdBy'];
      journey.add(
        LeadJourneyItem(
          kind: 'log',
          phase: 'lead',
          title: 'Lead RFQ Created',
          detail: 'RFQ $number raised for the lead${names.isEmpty ? '' : '. Products: ${names.join(', ')}'}.',
          by: _truthy(r['createdByName'])
              ? '${r['createdByName']}'
              : (createdBy is Map && _truthy(createdBy['fullName'])
                    ? '${createdBy['fullName']}'
                    : _firstOf(r, const ['assignedTo'])),
          at: created,
        ),
      );
    }
    if (!journey.any((j) => j.kind == 'created')) {
      final earliest = journey.where((j) => j.phase == 'lead' && j.at != null).toList()
        ..sort((a, b) => a.at!.compareTo(b.at!));
      journey.add(
        LeadJourneyItem(
          kind: 'created',
          phase: 'lead',
          title: 'Lead Created',
          detail: 'Lead "${cu['leadId'] ?? ''}" created.${earliest.isEmpty ? ' (creation date not recorded)' : ''}',
          by: '',
          at: earliest.firstOrNull?.at,
        ),
      );
    }
    const phaseOrder = {'lead': 0, 'converted': 1, 'customer': 2};
    journey.sort((a, b) {
      final p = phaseOrder[a.phase]!.compareTo(phaseOrder[b.phase]!);
      if (p != 0) return p;
      final k = (a.kind == 'created' ? 0 : 1).compareTo(b.kind == 'created' ? 0 : 1);
      if (k != 0) return k;
      return (a.at ?? DateTime(0)).compareTo(b.at ?? DateTime(0));
    });

    // Fallback Lead Created: the lead-period "lead created" log, else its oldest log.
    final leadLogs = logs.where((l) => inLead(l, 'timestamp')).toList()
      ..sort((a, b) => (_ts(b) ?? DateTime(0)).compareTo(_ts(a) ?? DateTime(0)));
    bool isCreatedLog(Json l) => RegExp('lead created', caseSensitive: false).hasMatch(str(l, const ['action']));
    final createdLog =
        leadLogs.where(isCreatedLog).firstOrNull ??
        leadLogs.reversed.where((l) => _ts(l) != null && !identical(l, convLog)).firstOrNull;

    DateTime sortKey(Json m, List<String> keys) => at(m, keys) ?? DateTime(0);
    const fuKeys = ['date', 'createdAt'];
    const remKeys = ['dueDateTime', 'date'];
    return ConvertedLeadJourney._(
      conversionTime: conversionTime,
      convLog: convLog,
      followups: allFollowups.where((f) => inLead(f, 'createdAt')).toList()
        ..sort((a, b) => sortKey(b, fuKeys).compareTo(sortKey(a, fuKeys))),
      reminders: allReminders.where((r) => inLead(r, 'createdAt')).toList()
        ..sort((a, b) => sortKey(b, remKeys).compareTo(sortKey(a, remKeys))),
      journey: journey,
      leadCreatedAt:
          journey.where((j) => j.kind == 'created').firstOrNull?.at ??
          (createdLog != null && !identical(createdLog, convLog) ? _ts(createdLog) : null),
    );
  }
}

class ConvertedLeadScreen extends StatefulWidget {
  const ConvertedLeadScreen({super.key, required this.customerId});
  final String customerId;

  @override
  State<ConvertedLeadScreen> createState() => _ConvertedLeadScreenState();
}

class _ConvertedLeadScreenState extends State<ConvertedLeadScreen> {
  Json? _customer;
  List<Json> _rfqs = const [];
  Object? _error;
  bool _loading = true;
  int _fuPage = 1;
  int _remPage = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final repo = CrmCoreRepository.of(context);
    setState(() => _loading = true);
    try {
      final customer = await repo.customer(widget.customerId);
      final rfqs = await repo.rfqs().catchError((_) => <Json>[]);
      if (!mounted) return;
      setState(() {
        _customer = customer;
        _rfqs = rfqs;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// "Back to Leads History" (leads?view=history).
  void _backToHistory() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/staff/leads/history');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cu = _customer;
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'leads',
      title: 'Converted Lead',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(cu == null ? 'Converted Lead' : str(cu, const ['leadId'], 'Converted Lead'))),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
          ],
        ),
        body: _loading && cu == null
            ? const LoadingView()
            : (_error != null || cu == null || '${cu['leadId'] ?? ''}'.trim().isEmpty)
            ? MessageView(
                icon: Icons.person_search_outlined,
                title: 'Converted lead not found, or you do not have access to it.',
                actionLabel: 'Back to Leads History',
                onAction: _backToHistory,
              )
            : RefreshIndicator(onRefresh: _load, child: _content(cu)),
      ),
    );
  }

  Widget _content(Json cu) {
    final c = context.panel;
    final j = ConvertedLeadJourney.of(cu, _rfqs);
    final leadId = '${cu['leadId']}';
    final customerId = _firstOf(cu, const ['customerId']);
    final name = _orDash(_firstOf(cu, const ['name', 'customerName']));
    final assigned = _staffNameOf(cu);
    final address = <String>{
      for (final v in [
        _firstOf(cu, const ['address']),
        _firstOf(cu, const ['district', 'location']),
        _firstOf(cu, const ['state']),
        _firstOf(cu, const ['pincode']),
      ])
        if (v.trim().isNotEmpty) v.trim(),
    }.join(', ');
    final customerDbId = _firstOf(cu, const ['_id']).isEmpty ? widget.customerId : _firstOf(cu, const ['_id']);
    final convLog = j.convLog;
    final convertedOn = convLog != null && _ts(convLog) != null ? _ts(convLog) : j.conversionTime;
    final convertedBy = convLog != null && _truthy(convLog['performedBy'])
        ? '${convLog['performedBy']}'
        : (_truthy(cu['assignedBy']) ? '${cu['assignedBy']}' : '—');
    String opt(String key) => _firstOf(cu, [key]);

    // The timeline with the web's phase headers.
    final groups = <List<LeadJourneyItem>>[];
    for (final item in j.journey) {
      if (groups.isEmpty || groups.last.first.phase != item.phase) groups.add([]);
      groups.last.add(item);
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    name,
                    style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  Pill('Converted to Customer', color: c.success, dense: true),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  IdChip(leadId),
                  if (customerId.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(Icons.arrow_forward_rounded, size: 16, color: c.textMuted),
                    ),
                    MiniTag(customerId, color: const Color(0xFF7C3AED)),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => context.push('/staff/customers/$customerDbId'),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Open Customer Profile'),
                ),
              ),
            ],
          ),
        ),
        const PanelSectionTitle('Lead Details'),
        PanelCard(
          child: Column(
            children: [
              InfoRow('Lead ID', leadId),
              InfoRow('Name', name),
              InfoRow('Mobile', opt('mobile').isEmpty ? '—' : opt('mobile')),
              InfoRow('Email', opt('email').isEmpty ? '—' : opt('email')),
              if (opt('company').isNotEmpty) InfoRow('Company', opt('company')),
              InfoRow('Address', address.isEmpty ? '—' : address, icon: Icons.location_on_outlined),
              InfoRow('Source', leadHistorySourceLabel(opt('source'))),
              InfoRow('Lead Type', opt('customerType').isEmpty ? '—' : opt('customerType')),
              InfoRow('Assigned Staff', assigned.isEmpty ? 'Unassigned' : assigned),
              if (opt('agentName').isNotEmpty) InfoRow('Agent', opt('agentName')),
              if (opt('requirement').isNotEmpty) InfoRow('Requirement', opt('requirement')),
              if (opt('remarks').isNotEmpty) InfoRow('Remarks', opt('remarks')),
            ],
          ),
        ),
        const PanelSectionTitle('Lead Journey'),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InfoRow('Lead Created', _fmtDate(j.leadCreatedAt)),
              InfoRow('Converted On', _fmtDateTime(convertedOn)),
              InfoRow('Converted By', convertedBy),
              InfoRow(
                'Duration',
                j.leadCreatedAt != null && j.conversionTime != null
                    ? '${j.conversionTime!.difference(j.leadCreatedAt!).inDays.clamp(0, 1 << 30)} day(s)'
                    : '—',
              ),
              InfoRow('Follow-ups', '${j.followups.length}'),
              InfoRow('Reminders', '${j.reminders.length}'),
              const SizedBox(height: 6),
              Text(
                'The activity log below covers the full journey — lead created, lead activities, conversion, '
                'and the customer activities after it.',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            ],
          ),
        ),
        PanelSectionTitle('Lead Follow-ups (${j.followups.length})'),
        if (j.followups.isEmpty)
          const CrmEmptyCard('No follow-ups during the lead period')
        else ...[
          for (final f in PagerBar.slice(j.followups, _fuPage, 5))
            _rowCard(
              title: _truthy(f['type']) ? '${f['type']}' : 'Follow-up',
              titleColor: c.info,
              body: _truthy(f['note']) ? '${f['note']}' : '—',
              meta: [
                _fmtDateTime(_dateAt(f, const ['date', 'createdAt'])),
                _truthy(f['by']) ? '${f['by']}' : 'Staff',
              ].join(' · '),
              status: _truthy(f['status']) ? '${f['status']}' : 'Completed',
              statusColor: f['status'] == 'Pending' ? c.warning : c.success,
            ),
          if (j.followups.length > 5) _pager(j.followups.length, _fuPage, (p) => setState(() => _fuPage = p)),
        ],
        PanelSectionTitle('Lead Task Reminders (${j.reminders.length})'),
        if (j.reminders.isEmpty)
          const CrmEmptyCard('No reminders during the lead period')
        else ...[
          for (final r in PagerBar.slice(j.reminders, _remPage, 5))
            _rowCard(
              title: _firstOf(r, const ['title']),
              titleColor: c.textPrimary,
              body: _truthy(r['description']) && r['description'] != r['title'] ? '${r['description']}' : '',
              meta: [
                'Due ${_fmtDateTime(_dateAt(r, const ['dueDateTime', 'date']))}',
                _truthy(r['priority']) ? '${r['priority']}' : 'Medium',
                _truthy(r['createdByName']) ? '${r['createdByName']}' : 'Staff',
              ].join(' · '),
              status: _truthy(r['status']) ? '${r['status']}' : 'Pending',
              statusColor: r['status'] == 'Completed' ? c.success : c.warning,
            ),
          if (j.reminders.length > 5) _pager(j.reminders.length, _remPage, (p) => setState(() => _remPage = p)),
        ],
        PanelSectionTitle('Lead Activity Log (${j.journey.length})'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            MiniTag('Lead period', color: c.info),
            MiniTag('Converted', color: c.success),
            MiniTag('After conversion (${j.afterCount})', color: const Color(0xFF7C3AED)),
          ],
        ),
        const SizedBox(height: 10),
        for (final g in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
            child: Text(
              switch (g.first.phase) {
                'lead' => 'LEAD PERIOD',
                'converted' => 'CONVERTED TO CUSTOMER',
                _ => 'AFTER CONVERSION (CUSTOMER ACTIVITIES)',
              },
              style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textMuted),
            ),
          ),
          CrmTimeline(
            empty: '—',
            entries: [
              for (final item in g)
                TimelineEntry(
                  icon: switch (item.kind) {
                    'created' => Icons.flag_outlined,
                    'converted' => Icons.verified_outlined,
                    'followup' => Icons.forum_outlined,
                    'reminder' => Icons.alarm_outlined,
                    _ => Icons.history_rounded,
                  },
                  color: switch (item.phase) {
                    'lead' => item.kind == 'created' ? const Color(0xFF0891B2) : c.info,
                    'converted' => c.success,
                    _ => const Color(0xFF7C3AED),
                  },
                  title: item.phase == 'customer' ? '${item.title} · Customer' : item.title,
                  body: item.detail,
                  meta: _journeyMeta(item),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  /// `[by, date].filter(Boolean).join(' · ') || '—'`.
  String _journeyMeta(LeadJourneyItem item) {
    final s = [if (item.by.isNotEmpty) item.by, if (item.at != null) _fmtDateTime(item.at)].join(' · ');
    return s.isEmpty ? '—' : s;
  }

  Widget _pager(int total, int page, ValueChanged<int> onPage) => PagerBar(
    total: total,
    page: page,
    pageSize: 5,
    sizes: const [5],
    onPage: onPage,
    onPageSize: (_) {},
  );

  Widget _rowCard({
    required String title,
    required Color titleColor,
    required String body,
    required String meta,
    required String status,
    required Color statusColor,
  }) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: titleColor),
                  ),
                ),
                Pill(status, color: statusColor, dense: true),
              ],
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(body, style: AppFonts.panel(size: 13, color: c.textSecondary)),
            ],
            const SizedBox(height: 4),
            Text(meta, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          ],
        ),
      ),
    );
  }
}

// ─── Sales Ranking (GET /leads/sales-performance) ────────────────────────────

/// A number the way JS prints it (`40`, `40.5`; null → `0`).
String _jsNum(Object? v) {
  if (v is num) return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
  if (v == null || v == '') return '0';
  return '$v';
}

/// The Sales Ranking export rows (handleExportSalesRanking).
List<List<Object?>> salesRankingExportRows(List<Json> rows) => [
  for (final r in rows)
    [
      r['rank'] ?? '',
      r['teamSize'] ?? '',
      _truthy(r['name']) ? r['name'] : 'Unnamed User',
      _truthy(r['email']) ? r['email'] : '',
      r['totalAssigned'] ?? 0,
      r['inProgressCount'] ?? 0,
      r['convertedCount'] ?? 0,
      r['conversionRate'] ?? 0,
      r['rankingPoints'] ?? 0,
      numOr(r, const ['rating']) > 0 ? numOr(r, const ['rating']).toStringAsFixed(1) : 'Unrated',
    ],
];

class SalesPerformanceScreen extends StatefulWidget {
  const SalesPerformanceScreen({super.key, this.embedded = false, this.onViewLeads});

  final bool embedded;
  final ValueChanged<String>? onViewLeads;

  @override
  State<SalesPerformanceScreen> createState() => _SalesPerformanceScreenState();
}

class _SalesPerformanceScreenState extends State<SalesPerformanceScreen> {
  late Future<SalesPerformance> _future;
  SalesPerformance? _data;

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  Future<SalesPerformance> _fetch() async {
    final d = await CrmCoreRepository.of(context).salesPerformance();
    _data = d;
    return d;
  }

  Future<void> _reload() async {
    setState(() => _future = _fetch());
    await _future.then((_) {}, onError: (_) {});
  }

  bool _exporting = false;

  /// handleExportSalesRanking: GET /leads/sales-performance/export (falls back to
  /// the loaded leaderboard when it carries no `performance`), saved as
  /// sales_ranking_YYYY-MM-DD.csv.
  Future<void> _export() async {
    if (!LeadPerms.of(context, listen: false).canExport) {
      showSnack(context, 'You do not have permission to export sales ranking.');
      return;
    }
    setState(() => _exporting = true);
    try {
      final exported = await CrmCoreRepository.of(context).exportSalesPerformance();
      final rows = exported.raw['performance'] is List ? exported.rows : (_data?.rows ?? const <Json>[]);
      if (!mounted) return;
      if (rows.isEmpty) {
        showSnack(context, 'No sales ranking records to export.');
        return;
      }
      final saved = await _saveCsv('sales_ranking', const [
        'Rank',
        'Team Size',
        'Sales User',
        'Email',
        'Total Assigned',
        'In Progress',
        'Converted Leads',
        'Conversion Rate (%)',
        'Ranking Points',
        'Rating',
      ], salesRankingExportRows(rows));
      if (saved && mounted) showSnack(context, 'Sales ranking exported successfully.');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = LeadPerms.of(context);
    // Agent logins have no Sales Ranking tab; the web falls back to the leads list.
    if (!perms.canSeePerformance) {
      if (widget.embedded) return const SizedBox.shrink();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) GoRouter.maybeOf(context)?.go('/staff/leads');
      });
      return const Scaffold(body: LoadingView());
    }

    final content = FutureBuilder<SalesPerformance>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const LoadingView();
        if (snap.hasError) return MessageView.error(snap.error!, onRetry: _reload);
        final data = snap.data!;
        final s = data.summary;
        final rows = data.rows;
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 32),
            children: [
              KpiGrid(
                tiles: [
                  CrmKpiCard(
                    title: 'Eligible Sales Users',
                    value: _jsNum(_truthy(s['totalSalesUsers']) ? s['totalSalesUsers'] : 0),
                    subtext: 'Active sales reps',
                    icon: Icons.groups_outlined,
                    color: c.primary,
                  ),
                  CrmKpiCard(
                    title: 'Total Converted Leads',
                    value: _jsNum(_truthy(s['totalConverted']) ? s['totalConverted'] : 0),
                    subtext: 'Won customers',
                    icon: Icons.verified_outlined,
                    color: c.success,
                  ),
                  CrmKpiCard(
                    title: 'Avg Conversion Rate',
                    value: '${_jsNum(_truthy(s['averageConversionRate']) ? s['averageConversionRate'] : 0)}%',
                    subtext: 'Team conversion avg',
                    icon: Icons.trending_up_rounded,
                    color: c.action,
                  ),
                  CrmKpiCard(
                    title: 'Total Leads Assigned',
                    value: _jsNum(_truthy(s['totalAssigned']) ? s['totalAssigned'] : 0),
                    subtext: 'Assigned pipeline',
                    icon: Icons.assignment_ind_outlined,
                    color: c.info,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PanelCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.emoji_events_outlined, size: 18, color: c.action),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Sales User Conversion Performance, Ratings & Leaderboard',
                                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            children: [
                              if (perms.canExport)
                                CrmHeaderButton(
                                  label: 'Export',
                                  icon: Icons.download_outlined,
                                  loading: _exporting,
                                  onPressed: _export,
                                ),
                              CrmHeaderButton(
                                label: 'Refresh',
                                icon: Icons.refresh_rounded,
                                onPressed: _reload,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: CrmEmptyCard(
                          'No sales performance data available yet',
                          icon: Icons.emoji_events_outlined,
                        ),
                      )
                    else
                      _PerformanceLeaderboardTable(rows: rows, onViewLeads: widget.onViewLeads),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );

    if (widget.embedded) return content;

    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'leads',
      title: 'Sales Ranking',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Sales Ranking')),
          flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _reload),
          ],
        ),
        body: content,
      ),
    );
  }
}

class _PerformanceLeaderboardTable extends StatelessWidget {
  const _PerformanceLeaderboardTable({required this.rows, this.onViewLeads});
  final List<Json> rows;
  final ValueChanged<String>? onViewLeads;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final headStyle = AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textSecondary, letterSpacing: 0.3);

    Widget hCell(String label, double width, {Alignment align = Alignment.centerLeft}) => SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Align(
          alignment: align,
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: headStyle),
        ),
      ),
    );

    Widget dCell(double width, Widget child) => SizedBox(
      width: width,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10), child: child),
    );

    const wRank = 76.0;
    const wUser = 175.0;
    const wAssigned = 108.0;
    const wProgress = 105.0;
    const wConverted = 122.0;
    const wRate = 148.0;
    const wPoints = 108.0;
    const wRating = 138.0;
    const wAction = 102.0;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            color: c.bgMuted,
            child: Row(
              children: [
                hCell('RANK', wRank, align: Alignment.center),
                hCell('SALES USER', wUser),
                hCell('TOTAL ASSIGNED', wAssigned, align: Alignment.center),
                hCell('IN PROGRESS', wProgress, align: Alignment.center),
                hCell('CONVERTED LEADS', wConverted, align: Alignment.center),
                hCell('CONVERSION RATE', wRate),
                hCell('RANKING POINTS', wPoints, align: Alignment.center),
                hCell('RATING', wRating),
                hCell('ACTION', wAction, align: Alignment.center),
              ],
            ),
          ),
          for (final row in rows)
            () {
              final rank = row['rank'];
              final team = numOr(row, const ['teamSize']).toInt();
              final rate = numOr(row, const ['conversionRate']).toDouble();
              final rating = numOr(row, const ['rating']).toDouble();
              final name = _truthy(row['name']) ? '${row['name']}' : 'Unnamed User';
              final email = _firstOf(row, const ['email']);
              final (badge, badgeColor) = switch (rank) {
                1 => ('🏆 #1', const Color(0xFFF59E0B)),
                2 => ('🥈 #2', const Color(0xFF94A3B8)),
                3 => ('🥉 #3', const Color(0xFFD97706)),
                _ => ('#${rank ?? ''}', c.textMuted),
              };
              final top = rank == 1 || rank == 2 || rank == 3;
              final rateColor =
                  rate >= 50 ? const Color(0xFF16A34A) : (rate >= 25 ? const Color(0xFFEA580C) : c.textMuted);

              return Container(
                decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
                child: Row(
                  children: [
                    dCell(
                      wRank,
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: top ? badgeColor.withValues(alpha: 0.16) : c.bgMuted,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              badge,
                              style: AppFonts.panel(
                                size: 11.5,
                                weight: FontWeight.w700,
                                color: top ? badgeColor : c.textSecondary,
                              ),
                            ),
                          ),
                          if (team > 0)
                            Text('of ${_jsNum(row['teamSize'])}', style: AppFonts.panel(size: 10, color: c.textMuted)),
                        ],
                      ),
                    ),
                    dCell(
                      wUser,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          if (email.isNotEmpty)
                            Text(
                              email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 11, color: c.textMuted),
                            ),
                        ],
                      ),
                    ),
                    dCell(
                      wAssigned,
                      Center(child: MiniTag('${_jsNum(row['totalAssigned'])} leads', color: const Color(0xFF2563EB))),
                    ),
                    dCell(
                      wProgress,
                      Center(
                        child: MiniTag('${_jsNum(row['inProgressCount'])} active', color: const Color(0xFFEA580C)),
                      ),
                    ),
                    dCell(
                      wConverted,
                      Center(
                        child: MiniTag('${_jsNum(row['convertedCount'])} converted', color: const Color(0xFF16A34A)),
                      ),
                    ),
                    dCell(
                      wRate,
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: (rate / 100).clamp(0, 1),
                                minHeight: 6,
                                color: rateColor,
                                backgroundColor: c.bgMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${_jsNum(row['conversionRate'])}%',
                            style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ],
                      ),
                    ),
                    dCell(
                      wPoints,
                      Center(child: MiniTag('${_jsNum(row['rankingPoints'])} pts', color: const Color(0xFFD4380D))),
                    ),
                    dCell(
                      wRating,
                      Row(
                        children: [
                          for (var i = 1; i <= 5; i++)
                            Icon(
                              rating >= i
                                  ? Icons.star_rounded
                                  : (rating >= i - 0.5 ? Icons.star_half_rounded : Icons.star_outline_rounded),
                              size: 14,
                              color: rating > 0 ? const Color(0xFFF59E0B) : c.border,
                            ),
                          const SizedBox(width: 4),
                          Text(
                            rating > 0 ? rating.toStringAsFixed(1) : 'Unrated',
                            style: AppFonts.panel(
                              size: 11.5,
                              weight: FontWeight.w600,
                              color: rating > 0 ? const Color(0xFFEA580C) : c.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    dCell(
                      wAction,
                      Center(
                        child: TextButton(
                          onPressed: () {
                            final q = _firstOf(row, const ['name']);
                            if (onViewLeads != null) {
                              onViewLeads!(q);
                            } else {
                              context.push('/staff/leads?view=table&search=${Uri.encodeQueryComponent(q)}');
                            }
                          },
                          child: Text(
                            'View Leads',
                            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.action),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }(),
        ],
      ),
    );
  }
}
