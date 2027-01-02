import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';
import 'lead_actions.dart';
import 'lead_inactivity_sheet.dart';
import 'leads_history_screens.dart';
import 'leads_views.dart';

// Lead Management — the live web page `erp/crm-sales/leads` (Leads.jsx).
// Like the web it loads GET /leads once, keeps the leads the user may see
// (CrmUserScope.seesListLead) minus converted ones, normalises them
// (leadListRecord) and does search, filters, KPIs, paging and the Table /
// Card / Kanban / Calendar views on the device.

/// LEAD_SOURCES fallback of Leads.jsx (GET /leads/enums `sources` wins).
const leadDefaultSources = ['whatsapp', 'indiamart', 'facebook', 'website', 'direct', 'referel'];

/// LEAD_TYPES fallback of Leads.jsx (GET /leads/enums `leadTypes` wins).
const leadDefaultTypes = ['New', 'existing'];

bool _js(Object? v) => switch (v) {
  null => false,
  bool b => b,
  num n => n != 0 && !n.isNaN,
  String s => s.isNotEmpty,
  _ => true,
};

/// `String(a || b || … || '')`.
String _jsStr(List<Object?> values) {
  for (final v in values) {
    if (_js(v)) return v is Map ? '[object Object]' : '$v';
  }
  return '';
}

// ─── "All Assigned Users" options (Leads.jsx `staffFilterOptions`) ──────────

/// One option of the "All Assigned Users" filter.
class LeadStaffOption {
  const LeadStaffOption({
    required this.label,
    required this.value,
    this.userId = '',
    this.userName = '',
    this.email = '',
  });

  final String label;
  final String value;
  final String userId;
  final String userName;
  final String email;

  @override
  bool operator ==(Object other) => other is LeadStaffOption && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// isSalesPurchaseUser of the web (lead assignment pickers): an active,
/// non-customer user whose designation is "Sales and Purchase".
bool isLeadSalesPurchaseUser(Json u) {
  if (u['isActive'] == false) return false;
  final role = u['role'] is Map ? asJson(u['role']) : null;
  final roleName = _jsStr([role?['name'], u['roleName'], u['role'] is String ? u['role'] : null]).toLowerCase().trim();
  final designation = _jsStr([u['designation'], role?['designation']]).toLowerCase().trim();
  if (roleName == 'customer' || designation == 'customer') return false;
  return designation.replaceAll('&', 'and').replaceAll(RegExp(r'[\s_-]+'), ' ').trim() == 'sales and purchase';
}

/// The staff the list's user filter offers:
///  * super admin — every active Sales and Purchase user, sales / purchase
///    designations first, then by name ([users]);
///  * agent login — the active users of the assignment rules of the user's
///    agents ([rules]), by name;
///  * anyone else — the user ("Me") and the staff of their Other Access.
List<LeadStaffOption> leadStaffOptions(
  CrmUserScope scope, {
  List<Json> users = const [],
  List<AssignmentRule> rules = const [],
}) {
  if (scope.isSuperAdmin) {
    String designation(Json u) =>
        _jsStr([u['designation'], u['role'] is Map ? (u['role'] as Map)['designation'] : null]).toLowerCase();
    String name(Json u) => _jsStr([u['fullName'], u['name'], u['email']]).toLowerCase();
    bool sales(Json u) => designation(u).contains('sales') || designation(u).contains('purchase');
    final list = users.where(isLeadSalesPurchaseUser).toList()
      ..sort((a, b) {
        if (sales(a) != sales(b)) return sales(a) ? -1 : 1;
        return name(a).compareTo(name(b));
      });
    return [
      for (final u in list)
        () {
          final label = _jsStr([u['fullName'], u['name'], u['email']]);
          final id = _jsStr([u['_id'], u['id']]);
          final l = label.isEmpty ? 'Staff' : label;
          return LeadStaffOption(
            label: l,
            value: id.isEmpty ? l : id,
            userId: id,
            userName: l,
            email: _jsStr([u['email']]),
          );
        }(),
    ];
  }
  if (scope.isAgentScoped) {
    final mine = {for (final id in scope.agentIds) 'agent:${id.toLowerCase()}'};
    final seen = <String>{};
    final out = <LeadStaffOption>[];
    for (final rule in rules) {
      final source = _jsStr([rule.raw['source']]).toLowerCase().trim();
      if (mine.isNotEmpty && !mine.contains(source)) continue;
      if (mine.isEmpty && !source.startsWith('agent:')) continue;
      for (final u in asJsonList(rule.raw['assignedUsers'])) {
        if (u['isActive'] == false) continue;
        final id = _jsStr([u['_id'], u['id']]).trim();
        final name = _jsStr([u['fullName'], u['name'], u['email']]).trim();
        if (id.isEmpty || !seen.add(id)) continue;
        out.add(
          LeadStaffOption(
            label: name.isEmpty ? 'Staff' : name,
            value: id,
            userId: id,
            userName: name,
            email: _jsStr([u['email']]),
          ),
        );
      }
    }
    return out..sort((a, b) => a.label.compareTo(b.label));
  }
  final raw = scope.user.raw;
  final id = _jsStr([raw['_id'], raw['id'], raw['userId']]).trim();
  final name = _jsStr([raw['fullName'], raw['name'], raw['email']]).trim();
  final out = <LeadStaffOption>[
    if (id.isNotEmpty || name.isNotEmpty)
      LeadStaffOption(
        label: name.isEmpty ? 'Me' : name,
        value: id.isNotEmpty ? id : name,
        userId: id,
        userName: name,
        email: _jsStr([raw['email']]),
      ),
  ];
  final seen = {for (final o in out) o.value};
  for (final p in OtherAccessSet.of(raw).people) {
    if (p is! Map) continue;
    final pid = _jsStr([p['_id'], p['id']]).trim();
    final pname = _jsStr([p['fullName'], p['name'], p['email']]).trim();
    final value = pid.isNotEmpty ? pid : pname;
    if (value.isEmpty || !seen.add(value)) continue;
    out.add(
      LeadStaffOption(
        label: pname.isEmpty ? 'Staff' : pname,
        value: value,
        userId: pid,
        userName: pname,
        email: _jsStr([p['email']]),
      ),
    );
  }
  return out;
}

// ─── Source filter options (Leads.jsx `sourceFilterOptions`) ────────────────

/// One option of the "All Sources" filter; [group] is "Standard Channels"
/// or "Registered Agents".
class LeadSourceOption {
  const LeadSourceOption(this.label, this.value, this.group);
  final String label;
  final String value;
  final String group;
}

/// Standard channels (the enum sources minus `agent`) then the active
/// registered agents by name; agent logins only get their own agents.
List<LeadSourceOption> leadSourceOptions({
  required CrmUserScope scope,
  List<String> sources = leadDefaultSources,
  List<Json> agents = const [],
}) {
  final registered = [
    for (final a in agents)
      if (a['status'] == 'active') a,
  ]..sort((a, b) => _jsStr([a['agentName']]).ifEmpty('Agent').compareTo(_jsStr([b['agentName']]).ifEmpty('Agent')));
  LeadSourceOption agentOption(Json a) {
    final code = _jsStr([a['agentId']]);
    // The web label is just "[code] "; the agent name stands in without a code.
    return LeadSourceOption(
      code.isNotEmpty ? '[$code]' : _jsStr([a['agentName']]).ifEmpty('Agent'),
      'agent:${_jsStr([a['_id'], a['id']])}',
      'Registered Agents',
    );
  }

  if (scope.isAgentScoped) {
    final ids = scope.agentIds;
    return [
      for (final a in registered)
        if (ids.isEmpty || ids.contains(_jsStr([a['_id'], a['id']]))) agentOption(a),
    ];
  }
  return [
    for (final s in sources)
      if (s.toLowerCase() != 'agent')
        LeadSourceOption(switch (s.toLowerCase()) {
          'referel' || 'referral' => 'Referral',
          'indiamart' => 'Indiamart',
          final t => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1),
        }, s, 'Standard Channels'),
    for (final a in registered) agentOption(a),
  ];
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

// ─── Filters, search and KPIs ────────────────────────────────────────────────

/// The filter bar of Leads.jsx. Every filter is multi-select; an empty set
/// means "All". Values inside one filter are OR-ed, filters are AND-ed.
class LeadListFilters {
  String query = '';

  /// Source values: enum sources, `agent` or `agent:<agent _id>`.
  List<String> sources = [];

  /// Lead type values as GET /leads/enums lists them (compared lower-cased).
  List<String> types = [];
  Set<String> status = {}; // active / inactive
  Set<String> assignment = {}; // assigned / unassigned

  /// Values of [LeadStaffOption]s (or a user id from the URL).
  List<String> users = [];
  DateTimeRange? range;

  /// `hasActiveFilters` of the web (drives Clear / Reset).
  bool get any =>
      query.trim().isNotEmpty ||
      sources.isNotEmpty ||
      types.isNotEmpty ||
      status.isNotEmpty ||
      assignment.isNotEmpty ||
      users.isNotEmpty ||
      range != null;

  void clear() {
    query = '';
    sources = [];
    types = [];
    status = {};
    assignment = {};
    users = [];
    range = null;
  }

  /// `matchesFilters` of Leads.jsx for a [leadListRecord] (or, for the
  /// Converted KPI, a raw customer).
  bool matches(Json e, List<LeadStaffOption> options) {
    final t = query.trim().toLowerCase();
    final n = query.trim();
    bool has(String key) => e[key] != null && '${e[key]}'.toLowerCase().contains(t);
    final searchOk =
        t.isEmpty ||
        _jsStr([e['customerName'], e['name']]).toLowerCase().contains(t) ||
        _jsStr([e['mobile'], e['phone']]).contains(n) ||
        has('email') ||
        has('leadId') ||
        has('customerId') ||
        has('location') ||
        has('city') ||
        has('district') ||
        has('deliveryDistrict') ||
        has('address') ||
        has('company') ||
        has('state') ||
        has('assignedVendor') ||
        (e['pincode'] != null && '${e['pincode']}'.contains(n));
    if (!searchOk) return false;

    if (sources.isNotEmpty) {
      final source = _jsStr([e['source']]).toLowerCase();
      final agent = e['agent'];
      final agentRef = agent is Map ? _jsStr([agent['_id'], agent]) : _jsStr([agent]);
      final ok = sources.any((v) {
        if (v == 'agent') return source == 'agent' || _js(agent) || _js(e['agentName']);
        if (v.startsWith('agent:')) return agentRef == v.replaceFirst('agent:', '').trim();
        return source == v.toLowerCase();
      });
      if (!ok) return false;
    }

    if (types.isNotEmpty) {
      final type = _jsStr([e['leadType']]).toLowerCase();
      if (!types.any((x) => type == x.toLowerCase())) return false;
    }

    if (status.isNotEmpty &&
        !((status.contains('active') && e['isActive'] != false) ||
            (status.contains('inactive') && e['isActive'] == false))) {
      return false;
    }

    if (assignment.isNotEmpty) {
      final assigned = isLeadRecordAssigned(e);
      if (!((assignment.contains('assigned') && assigned) || (assignment.contains('unassigned') && !assigned))) {
        return false;
      }
    }

    if (users.isNotEmpty) {
      final ref = e['assignedToUser'];
      final m = (ref is Map ? _jsStr([ref['_id'], ref]) : _jsStr([ref])).trim();
      final h = _jsStr([e['assignedTo']]).trim().toLowerCase();
      final ok = users.any((t) {
        final opt = options.where((o) => o.value == t || o.userId == t).firstOrNull;
        final r = (opt == null ? '' : (opt.userName.isNotEmpty ? opt.userName : opt.label)).trim().toLowerCase();
        return (m.isNotEmpty && m == t) || (r.isNotEmpty && h.isNotEmpty && h == r);
      });
      if (!ok) return false;
    }

    final r = range;
    if (r != null) {
      final raw = [e['assignedAt'], e['createdAt'], e['convertedAt'], e['followUpDate']].firstWhere(
        _js,
        orElse: () => null,
      );
      final d = switch (raw) {
        num ms => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
        String s => DateTime.tryParse(s)?.toLocal(),
        _ => null,
      };
      if (d == null) return false;
      final start = DateTime(r.start.year, r.start.month, r.start.day);
      final end = DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59, 999);
      if (d.isBefore(start) || d.isAfter(end)) return false;
    }
    return true;
  }
}

/// A lead counts as assigned when `assignedTo` is set and is not an
/// "Agent: …" placeholder.
bool isLeadRecordAssigned(Json e) {
  final a = _jsStr([e['assignedTo']]);
  return a.trim().isNotEmpty && !a.startsWith('Agent: ');
}

/// `leadStats` of Leads.jsx over the filtered leads; Converted counts the
/// customers with a Lead ID that pass the same filters and search.
class LeadListStats {
  const LeadListStats({
    required this.total,
    required this.active,
    required this.inactive,
    required this.assigned,
    required this.unassigned,
    required this.converted,
  });

  factory LeadListStats.of(
    List<Json> rows,
    List<Json> customers,
    LeadListFilters f,
    List<LeadStaffOption> options,
  ) {
    final assigned = rows.where(isLeadRecordAssigned).length;
    return LeadListStats(
      total: rows.length,
      active: rows.where((e) => e['isActive'] != false).length,
      inactive: rows.where((e) => e['isActive'] == false).length,
      assigned: assigned,
      unassigned: rows.length - assigned,
      converted: customers
          .where((c) => _jsStr([c['leadId']]).trim().isNotEmpty && f.matches(c, options))
          .length,
    );
  }

  final int total;
  final int active;
  final int inactive;
  final int assigned;
  final int unassigned;
  final int converted;

  /// `(converted / (total + converted) * 100).toFixed(0)`.
  int get conversionRate => total + converted > 0 ? (converted / (total + converted) * 100).round() : 0;
}

/// handleExport of Leads.jsx: the filtered leads as CSV, every cell quoted.
String leadsCsv(List<Json> rows) {
  String cell(Object? v) => '"${_js(v) ? (v is Map ? '[object Object]' : '$v') : ''}"';
  final lines = <List<Object?>>[
    const [
      'Lead ID',
      'Customer Name',
      'Mobile',
      'Email',
      'Delivery District',
      'Address',
      'Source',
      'Agent',
      'Type',
      'Stage',
      'Assigned Staff',
      'Follow-up Date',
    ],
    for (final e in rows)
      [
        e['leadId'],
        e['customerName'],
        e['mobile'],
        e['email'],
        _js(e['district']) ? e['district'] : e['location'],
        _js(e['address']) ? e['address'] : '',
        e['source'] == 'agent' ? (_js(e['agentName']) ? e['agentName'] : 'Agent') : e['source'],
        _jsStr([e['agentName'], e['agent'] is Map ? (e['agent'] as Map)['agentName'] : null]),
        e['leadType'],
        e['stage'],
        _jsStr([e['assignedTo']]).startsWith('Agent: ') ? '' : e['assignedTo'],
        e['followUpDate'],
      ],
  ];
  return lines.map((r) => r.map(cell).join(',')).join('\n');
}

// ─── Screen ──────────────────────────────────────────────────────────────────

class LeadsListScreen extends StatefulWidget {
  const LeadsListScreen({super.key, this.initialQuery = const {}});

  /// `view`, `source`, `userId`, `userName`, `date` (YYYY-MM-DD) — the same
  /// query params the web list reads (links from the allocation analytics).
  final Map<String, String> initialQuery;

  @override
  State<LeadsListScreen> createState() => _LeadsListScreenState();
}

class _LeadsListScreenState extends State<LeadsListScreen> with TickerProviderStateMixin {
  TabController? _mainTabs;
  bool _canSeePerformance = false;
  List<CrmLead>? _leads;

  /// The leads the user may see, converted ones dropped, as [leadListRecord]s.
  List<Json> _records = const [];
  List<Json> _customers = const [];
  List<LeadStaffOption> _staffOptions = const [];
  List<LeadSourceOption> _sourceOptions = const [];
  List<String> _sources = leadDefaultSources;
  List<String> _leadTypes = leadDefaultTypes;
  Json? _crmSettings;
  Object? _error;
  bool _loading = true;
  bool _exporting = false;
  final _f = LeadListFilters();
  String _pendingUserName = '';
  int _searchEpoch = 0;
  String _initialSearch = '';
  int _page = 1;
  int _pageSize = 10;
  bool? _idDescending;

  /// The web opens on Table; `?view=` picks any view.
  LeadView _view = LeadView.table;

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    final viewParam = q['view'] ?? '';
    final view = LeadView.values.where((v) => v.name == viewParam).firstOrNull;
    if (view != null && view != LeadView.performance && view != LeadView.history) _view = view;
    final source = (q['source'] ?? '').trim().toLowerCase();
    if (source.isNotEmpty) _f.sources = [source];
    final userId = (q['userId'] ?? '').trim();
    if (userId.isNotEmpty) _f.users = [userId];
    final date = DateTime.tryParse((q['date'] ?? '').trim());
    if (date != null) _f.range = DateTimeRange(start: date, end: date);
    _pendingUserName = (q['userName'] ?? '').trim().toLowerCase();
    // Sales Ranking "View Leads" fills the search box with the user name (table view).
    _initialSearch = (q['search'] ?? '').trim();
    _f.query = _initialSearch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load(first: true);
      final perms = LeadPerms.of(context, listen: false);
      if (viewParam == 'deleted') {
        _pushAndReload('/staff/leads/history?tab=deleted');
      } else if (viewParam == 'performance' && perms.canSeePerformance) {
        _mainTabs?.animateTo(1);
      } else if (viewParam == 'history') {
        _mainTabs?.animateTo(perms.canSeePerformance ? 2 : 1);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final canPerf = LeadPerms.of(context).canSeePerformance;
    final len = canPerf ? 3 : 2;
    if (_mainTabs == null || _canSeePerformance != canPerf || _mainTabs!.length != len) {
      final oldIdx = _mainTabs?.index ?? 0;
      _mainTabs?.dispose();
      _canSeePerformance = canPerf;
      final qTab = (widget.initialQuery['tab'] ?? widget.initialQuery['view'] ?? '').trim().toLowerCase();
      var initialIdx = oldIdx.clamp(0, len - 1);
      if (qTab == 'performance' && canPerf) {
        initialIdx = 1;
      } else if (qTab == 'history') {
        initialIdx = canPerf ? 2 : 1;
      }
      _mainTabs = TabController(length: len, initialIndex: initialIdx, vsync: this);
    }
  }

  @override
  void dispose() {
    _mainTabs?.dispose();
    super.dispose();
  }

  Future<void> _load({bool first = false}) async {
    final repo = CrmCoreRepository.of(context);
    final scope = LeadPerms.of(context, listen: false).scope;
    setState(() => _loading = true);
    try {
      final leads = await repo.leads();
      final customers = await repo.customers().catchError((_) => <Json>[]);
      if (!mounted) return;
      setState(() {
        _leads = leads;
        _customers = customers;
        _records = [
          for (final l in leads)
            if (!l.isConverted && !leadHasCustomer(l.raw, customers) && scope.seesListLead(l.raw))
              leadListRecord(l.raw),
        ];
        _error = null;
      });
      if (scope.isSuperAdmin) _loadCrmSettings();
      if (first) await _loadOptions(scope);
    } catch (e) {
      if (!mounted) return;
      if (_leads != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Filter options: staff (GET /users/staff-options for super admins, the
  /// assignment rules for agent logins), agents and the lead enums. Failures
  /// only shorten those option lists.
  Future<void> _loadOptions(CrmUserScope scope) async {
    final repo = CrmCoreRepository.of(context);
    final staff = scope.isSuperAdmin
        ? await repo.staffOptions().catchError((_) => <StaffOption>[])
        : const <StaffOption>[];
    final rules = scope.isAgentScoped
        ? await repo.assignmentRules().catchError((_) => <AssignmentRule>[])
        : const <AssignmentRule>[];
    final agents = await repo.agents().catchError((_) => <CrmAgent>[]);
    final enums = await repo.leadEnums().catchError((_) => <String, dynamic>{});
    if (!mounted) return;
    List<String>? enumList(List<String> keys) {
      for (final k in keys) {
        final v = pick(enums, k);
        if (v is List && v.isNotEmpty) return [for (final x in v) '$x'];
      }
      return null;
    }

    setState(() {
      _sources = enumList(const ['sources', 'data.sources']) ?? leadDefaultSources;
      _leadTypes = enumList(const ['leadTypes', 'data.leadTypes', 'data.types']) ?? leadDefaultTypes;
      _staffOptions = leadStaffOptions(scope, users: [for (final s in staff) s.raw], rules: rules);
      _sourceOptions = leadSourceOptions(scope: scope, sources: _sources, agents: [for (final a in agents) a.raw]);
      // ?userName= picks the matching staff option once the options exist.
      if (_pendingUserName.isNotEmpty && _f.users.isEmpty && _staffOptions.isNotEmpty) {
        final match = _staffOptions
            .where((o) => (o.userName.isNotEmpty ? o.userName : o.label).trim().toLowerCase() == _pendingUserName)
            .firstOrNull;
        if (match != null) _f.users = [match.value];
      }
      _pendingUserName = '';
    });
  }

  /// GET /settings/crm (super admin) for the "Inactivity: Nd" button.
  Future<void> _loadCrmSettings() async {
    try {
      final s = await CrmCoreRepository.of(context).crmSettings();
      if (mounted) setState(() => _crmSettings = s);
    } catch (_) {
      // The button then reads "Inactivity: Off" like the web without data.
    }
  }

  int? get _inactivityDays => _crmSettings == null ? null : leadInactivityDays(_crmSettings!);

  int? get _conversionDays => _crmSettings == null ? null : leadConversionDays(_crmSettings!);

  String? get _conversionTime => _crmSettings == null ? null : leadConversionTime(_crmSettings!);

  bool get _hasConversionConfig =>
      _crmSettings != null &&
      (leadConversionRawDays(_crmSettings!) != null || _crmSettings!.containsKey('longFollowUpConversionTime'));

  bool get _conversionActive => _crmSettings != null && isLeadConversionLimitActive(_crmSettings!);

  String get _activeNotice =>
      'Active leads cannot be manually deactivated. They become inactive automatically when there are '
      '${leadInactivityRuleText(_inactivityDays)}.';

  void _setFilter(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  /// clearFilters of the web: every filter and the search, then a refetch.
  void _clearFilters() {
    _setFilter(() {
      _initialSearch = '';
      _f.clear();
      _searchEpoch++;
    });
    _load();
  }

  /// The web opens the detail by id (no state); the original lead is the
  /// placeholder until the detail loads.
  Future<void> _openLead(CrmLead lead) async {
    final original = _leads?.where((l) => l.id == lead.id).firstOrNull ?? lead;
    final changed = await context.push<bool>('/staff/leads/${lead.id}', extra: original);
    if (changed == true) _load();
  }

  Future<void> _pushAndReload(String path) async {
    final changed = await context.push<bool>(path);
    if (changed == true && mounted) _load();
  }

  /// Sales Ranking and Lead History are full pages on mobile.
  void _openView(LeadView v) {
    switch (v) {
      case LeadView.performance:
        _pushAndReload('/staff/leads/performance');
      case LeadView.history:
        _pushAndReload('/staff/leads/history');
      default:
        setState(() {
          _view = v;
          _page = 1;
        });
    }
  }

  String _sourceLabel(String v) =>
      _sourceOptions.where((o) => o.value == v).firstOrNull?.label ?? CrmMeta.sourceLabel(v);

  String _userLabel(String v) =>
      _staffOptions.where((o) => o.value == v || o.userId == v).firstOrNull?.label ?? v;

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final res = await showCompactDateRangePicker(
      context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialRange: _f.range,
    );
    if (res == null) return;
    _setFilter(() => _f.range = res.cleared ? null : res.range);
  }

  Future<void> _activate(CrmLead lead, {bool confirm = false}) async {
    if (await markLeadActive(context, lead, confirm: confirm, activeMessage: _activeNotice)) _load();
  }

  Future<void> _openStageModal(CrmLead lead, {required String performedBy}) async {
    const stages = [
      'Untouched',
      'Quotation Raised',
      'Possible to Convert',
      'Long Follow-up',
      'Unqualified',
    ];
    var selected = stages.contains(lead.stage) ? lead.stage : 'Untouched';
    var saving = false;
    final updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.panel.bgCard,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final c = ctx.panel;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Update Lead Stage — ${str(lead.raw, const ['customerName']).isEmpty ? lead.leadId : str(lead.raw, const ['customerName'])}',
                  style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  decoration: const InputDecoration(labelText: 'Lead Stage', isDense: true),
                  items: [for (final s in stages) DropdownMenuItem(value: s, child: Text(s))],
                  onChanged: saving ? null : (v) => setSheet(() => selected = v ?? selected),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: saving ? null : () => Navigator.of(ctx).pop(false),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: saving
                            ? null
                            : () async {
                                setSheet(() => saving = true);
                                try {
                                  await CrmCoreRepository.of(
                                    context,
                                  ).updateStage(lead.id, selected, performedBy: performedBy);
                                  if (!ctx.mounted) return;
                                  showSnack(ctx, 'Lead stage updated to "$selected".');
                                  Navigator.of(ctx).pop(true);
                                } catch (e) {
                                  if (ctx.mounted) {
                                    setSheet(() => saving = false);
                                    showErrorSnack(ctx, e);
                                  }
                                }
                              },
                        style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                        child: saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Update Stage'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (updated == true && mounted) _load();
  }

  Future<void> _moveLead(CrmLead lead, String typeKey) async {
    if (isKanbanMoveBlocked(lead, typeKey)) {
      showSnack(context, existingToNewBlocked);
      return;
    }
    final label = kanbanTypes.where((t) => t.$1 == typeKey).firstOrNull?.$2 ?? typeKey;
    try {
      await CrmCoreRepository.of(context).updateLeadType(lead.id, typeKey);
      if (!mounted) return;
      showSnack(context, 'Lead moved to "$label"');
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  /// handleExport of the web: `leads_<UTC date>.csv` of the filtered leads.
  Future<void> _export(List<Json> rows) async {
    setState(() => _exporting = true);
    try {
      final stamp = DateTime.now().toUtc().toIso8601String().substring(0, 10);
      final uri = await fp.FilePicker.saveFile(
        fileName: 'leads_$stamp.csv',
        bytes: Uint8List.fromList(utf8.encode(leadsCsv(rows))),
        mimeType: 'text/csv',
        dialogTitle: 'Save export',
      );
      if (uri != null && mounted) showSnack(context, 'Leads exported successfully.');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = LeadPerms.of(context);
    final tabs = _mainTabs!;
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'leads',
      title: 'Lead Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Lead Management')),
          flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: TabBar(
            controller: tabs,
            isScrollable: false,
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            tabs: [
              const Tab(
                icon: Icon(Icons.table_rows_outlined, size: 17),
                iconMargin: EdgeInsets.only(bottom: 2),
                child: Text('Leads', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (perms.canSeePerformance)
                const Tab(
                  icon: Icon(Icons.emoji_events_outlined, size: 17),
                  iconMargin: EdgeInsets.only(bottom: 2),
                  child: Text('Sales Ranking', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              const Tab(
                icon: Icon(Icons.history_rounded, size: 17),
                iconMargin: EdgeInsets.only(bottom: 2),
                child: Text('Lead History', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
        body: TabBarView(
          controller: tabs,
          children: [
            _body(perms),
            if (perms.canSeePerformance)
              SalesPerformanceScreen(
                embedded: true,
                onViewLeads: (name) {
                  setState(() {
                    _view = LeadView.table;
                    _initialSearch = name;
                    _f.query = name;
                    _searchEpoch++;
                    _page = 1;
                  });
                  tabs.animateTo(0);
                },
              ),
            const LeadsHistoryScreen(embedded: true),
          ],
        ),
      ),
    );
  }

  List<LeadView> _views() => const [LeadView.table, LeadView.card, LeadView.kanban, LeadView.calendar];

  Widget _viewBar() {
    final c = context.panel;
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
        children: [
          for (final v in _views())
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                avatar: Icon(v.icon, size: 16, color: v == _view ? c.primary : c.textMuted),
                showCheckmark: false,
                label: Text(v.label),
                selected: v == _view,
                onSelected: (_) => _openView(v),
              ),
            ),
        ],
      ),
    );
  }

  /// Page header actions of the Leads tab (permission-gated like the web).
  Widget _headerActions(LeadPerms perms, List<Json> rows) {
    final c = context.panel;
    final days = _inactivityDays;
    return CrmHeaderActions(
      children: [
        if (perms.canDelete)
          CrmHeaderButton(
            label: 'Deleted History',
            icon: Icons.restore_from_trash_outlined,
            onPressed: () => _pushAndReload('/staff/leads/history?tab=deleted'),
          ),
        if (perms.scope.isSuperAdmin) ...[
          Tooltip(
            message: _conversionActive
                ? 'Common lead-to-customer target: ${_conversionDays ?? 0} day(s) at ${formatConversionTime12h(_conversionTime ?? '00:00')}'
                : 'Configure common lead-to-customer conversion target',
            child: CrmHeaderButton(
              label: !_hasConversionConfig
                  ? 'Conversion Setup'
                  : (_conversionActive
                      ? 'Conversion Setup: ${_conversionDays ?? 0}d · ${formatConversionTime12h(_conversionTime ?? '00:00')}'
                      : 'Conversion Setup: Off'),
              icon: Icons.schedule_rounded,
              onPressed: () async {
                if (await showCrmConversionSetupSheet(context) && mounted) {
                  _loadCrmSettings();
                }
              },
            ),
          ),
          Tooltip(
            message: 'CRM Inactivity rule: inactive when there are ${leadInactivityRuleText(days)}',
            child: CrmHeaderButton(
              label: 'Inactivity: ${days == null ? 'Off' : '${days}d'}',
              icon: Icons.schedule_rounded,
              onPressed: () async {
                if (await showCrmInactivitySheet(context) && mounted) {
                  _loadCrmSettings();
                  _load();
                }
              },
            ),
          ),
        ],
        if (perms.canImport)
          CrmHeaderButton(
            label: 'Import',
            icon: Icons.upload_file_outlined,
            onPressed: () => _pushAndReload('/staff/leads/import'),
          ),
        if (perms.canExport)
          CrmHeaderButton(
            label: 'Export',
            icon: Icons.download_outlined,
            loading: _exporting,
            onPressed: () => _export(rows),
          ),
        if (perms.canCreate)
          CrmHeaderButton(
            label: 'Add Lead',
            icon: Icons.add_rounded,
            primaryColor: c.action,
            onPressed: () => _pushAndReload('/staff/leads/new'),
          ),
      ],
    );
  }

  Widget _filters(LeadListStats stats) {
    String assignmentLabel(String s) =>
        s == 'assigned' ? 'Assigned (${stats.assigned})' : 'Unassigned (${stats.unassigned})';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
          child: _LeadSearchField(
            key: ValueKey('lead-search-$_searchEpoch'),
            initial: _initialSearch,
            hint: 'Search by name, mobile, email, ID, district…',
            onChanged: (v) => _setFilter(() => _f.query = v),
          ),
        ),
        FilterChipRow(
          canReset: _f.any,
          onReset: _clearFilters,
          chips: [
            DropdownFilterChip(
              label: filterLabel('All Sources', _f.sources.map(_sourceLabel)),
              active: _f.sources.isNotEmpty,
              onTap: () async {
                final v = await pickFilter(
                  context,
                  title: 'Lead Source',
                  options: [for (final o in _sourceOptions) o.value],
                  selected: _f.sources.toSet(),
                  labelOf: _sourceLabel,
                );
                if (v != null) _setFilter(() => _f.sources = v.toList());
              },
            ),
            DropdownFilterChip(
              label: filterLabel('All Types', _f.types.map((t) => t.toUpperCase())),
              active: _f.types.isNotEmpty,
              onTap: () async {
                final v = await pickFilter(
                  context,
                  title: 'Lead Type',
                  options: _leadTypes,
                  selected: _f.types.toSet(),
                  labelOf: (t) => t.toUpperCase(),
                );
                if (v != null) _setFilter(() => _f.types = v.toList());
              },
            ),
            DropdownFilterChip(
              label: filterLabel('All Status', _f.status.map(Fmt.label)),
              active: _f.status.isNotEmpty,
              onTap: () async {
                final v = await pickFilter(
                  context,
                  title: 'Status',
                  options: const ['active', 'inactive'],
                  selected: _f.status,
                  labelOf: Fmt.label,
                );
                if (v != null) _setFilter(() => _f.status = v);
              },
            ),
            DropdownFilterChip(
              label: filterLabel('All Staff Assignment', _f.assignment.map(assignmentLabel)),
              active: _f.assignment.isNotEmpty,
              onTap: () async {
                final v = await pickFilter(
                  context,
                  title: 'Staff Assignment',
                  options: const ['assigned', 'unassigned'],
                  selected: _f.assignment,
                  labelOf: assignmentLabel,
                );
                if (v != null) _setFilter(() => _f.assignment = v);
              },
            ),
            DropdownFilterChip(
              label: filterLabel('All Assigned Users', _f.users.map(_userLabel)),
              active: _f.users.isNotEmpty,
              onTap: () async {
                final v = await pickMany<LeadStaffOption>(
                  context,
                  title: 'Assigned Users',
                  options: _staffOptions,
                  selected: [
                    for (final o in _staffOptions)
                      if (_f.users.contains(o.value) || (o.userId.isNotEmpty && _f.users.contains(o.userId))) o,
                  ],
                  labelOf: (o) => o.label,
                  subtitleOf: (o) => o.email,
                );
                if (v != null) _setFilter(() => _f.users = [for (final o in v) o.value]);
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _dateRangeChip() {
    final fmt = DateFormat('dd-MMM-yyyy');
    return DropdownFilterChip(
      label: _f.range == null
          ? 'From Date – To Date'
          : '${fmt.format(_f.range!.start)} – ${fmt.format(_f.range!.end)}',
      active: _f.range != null,
      trailingMargin: 0,
      onTap: _pickDates,
    );
  }

  Widget _body(LeadPerms perms) {
    final leads = _leads;
    if (leads == null) {
      if (_loading) return const LoadingView();
      return MessageView.error(_error ?? 'Error', onRetry: _load);
    }
    final c = context.panel;
    final rows = _records.where((e) => _f.matches(e, _staffOptions)).toList();
    final stats = LeadListStats.of(rows, _customers, _f, _staffOptions);
    final visible = rows.map(CrmLead.new).toList();
    final tableRows = [...visible];
    if (_idDescending != null) {
      tableRows.sort((a, b) {
        final r = _naturalCompare(str(a.raw, const ['leadId']), str(b.raw, const ['leadId']));
        return _idDescending! ? -r : r;
      });
    }

    Widget pager() => PagerBar(
      total: visible.length,
      page: _page,
      pageSize: _pageSize,
      onPage: (p) => setState(() => _page = p),
      onPageSize: (s) => setState(() {
        _pageSize = s;
        _page = 1;
      }),
    );
    const empty = Padding(
      padding: EdgeInsets.only(top: 30),
      child: MessageView(icon: Icons.person_search_outlined, title: 'No leads found'),
    );
    void Function(CrmLead)? activate = perms.canUpdate ? (l) => _activate(l) : null;

    final Widget content = switch (_view) {
      LeadView.table => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          children: [
            LeadsTableView(
              rows: PagerBar.slice(tableRows, _page, _pageSize),
              onOpen: _openLead,
              menuOf: (l) => _rowMenu(perms, l),
              idDescending: _idDescending,
              // Lead ID sorter: descend → ascend → off (sortDirections of the web).
              onSortId: () => setState(
                () => _idDescending = switch (_idDescending) {
                  null => true,
                  true => false,
                  false => null,
                },
              ),
              onActivate: activate,
              trailing: _dateRangeChip(),
            ),
            if (visible.isNotEmpty) pager(),
          ],
        ),
      ),
      LeadView.kanban => LeadsKanbanView(
        leads: visible,
        canUpdate: perms.canUpdate,
        onOpen: _openLead,
        onMove: _moveLead,
        menuOf: (l) => _rowMenu(perms, l, style: 'kanban'),
        onActivate: activate,
      ),
      LeadView.calendar => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: LeadsCalendarView(leads: visible, onOpen: _openLead),
      ),
      _ => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          children: [
            if (visible.isEmpty)
              empty
            else ...[
              for (final lead in PagerBar.slice(visible, _page, _pageSize))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LeadCard(
                    lead: lead,
                    onTap: () => _openLead(lead),
                    onActivate: activate == null ? null : () => activate(lead),
                    menu: _rowMenu(perms, lead, style: 'card'),
                  ),
                ),
              pager(),
            ],
          ],
        ),
      ),
    };

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          _viewBar(),
          _headerActions(perms, rows),
          _filters(stats),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: KpiGrid(
              tiles: [
                CrmKpiCard(
                  title: 'Total Leads',
                  value: Fmt.number(stats.total),
                  subtext: '${stats.active} Active · ${stats.inactive} Inactive',
                  icon: Icons.groups_outlined,
                  color: c.primary,
                  // Tapping resets the status filter.
                  onTap: () {
                    if (_f.status.isNotEmpty) _setFilter(() => _f.status = {});
                  },
                ),
                CrmKpiCard(
                  title: 'Lead Sources',
                  value: Fmt.number(stats.total),
                  tag: _f.sources.isEmpty ? 'All Sources' : '${_f.sources.length} Selected',
                  subtext: _f.sources.isEmpty ? '${_sources.length} Channels' : 'Filtered',
                  icon: Icons.hub_outlined,
                  color: c.action,
                ),
                _AssignmentKpi(
                  assigned: stats.assigned,
                  unassigned: stats.unassigned,
                  selected: _f.assignment,
                  onToggle: (key) => _setFilter(() {
                    _f.assignment = {..._f.assignment};
                    if (!_f.assignment.remove(key)) _f.assignment.add(key);
                  }),
                ),
                CrmKpiCard(
                  title: 'Converted to Customer',
                  value: Fmt.number(stats.converted),
                  tag: 'Customer Won',
                  subtext: '${stats.conversionRate}% Conversion',
                  icon: Icons.person_add_alt_1_outlined,
                  color: c.success,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
            child: Row(
              children: [
                Text('Leads', style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                const SizedBox(width: 8),
                MiniTag(
                  '${visible.length} ${visible.length == 1 ? 'lead' : 'leads'}',
                  color: const Color(0xFF0891B2),
                ),
                const Spacer(),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                if (_f.any)
                  TextButton.icon(
                    onPressed: _clearFilters,
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                    label: const Text('Clear'),
                  ),
                if (_view != LeadView.table) ...[
                  const SizedBox(width: 4),
                  Flexible(child: _dateRangeChip()),
                ],
              ],
            ),
          ),
          content,
        ],
      ),
    );
  }

  /// The web row menu: Edit Lead, Mark Active, the convert entry (disabled
  /// with the reason when the lead cannot be converted) and Delete Lead;
  /// null (the web's "—") when the user has none of them. [style] `card` /
  /// `kanban` are the action buttons of the card and kanban views instead:
  /// Edit, Convert (titled with the reason it is blocked; tapping a blocked
  /// one only warns) and Delete.
  Widget? _rowMenu(LeadPerms perms, CrmLead lead, {String style = 'table'}) {
    final table = style == 'table';
    final blocked = LeadPerms.convertBlockLabel(lead);
    final items = <PopupMenuEntry<String>>[
      if (perms.canUpdate) PopupMenuItem(value: 'edit', child: Text(table ? 'Edit Lead' : 'Edit')),
      if (perms.canUpdate) const PopupMenuItem(value: 'stage', child: Text('Update Stage')),
      if (table && perms.canUpdate && !lead.isActive) const PopupMenuItem(value: 'active', child: Text('Mark Active')),
      if (perms.canConvertFromList)
        table
            ? PopupMenuItem(
                value: 'convert',
                enabled: blocked == null,
                child: Text(blocked ?? 'Convert into Customer'),
              )
            : PopupMenuItem(value: 'convert', child: Text(LeadPerms.cardConvertTitle(lead))),
    ];
    if (perms.canDelete) {
      if (table && items.isNotEmpty) items.add(const PopupMenuDivider());
      items.add(PopupMenuItem(value: 'delete', child: Text(table ? 'Delete Lead' : 'Delete')));
    }
    if (items.isEmpty) return null;
    return PopupMenuButton<String>(
      tooltip: 'Actions',
      itemBuilder: (_) => items,
      onSelected: (v) async {
        switch (v) {
          case 'edit':
            // The web hands the list record to the edit page (state.lead).
            final saved = await context.push<bool>('/staff/leads/${lead.id}/edit', extra: lead);
            if (saved == true) _load();
          case 'stage':
            await _openStageModal(lead, performedBy: perms.scope.name);
          case 'active':
            await _activate(lead, confirm: true);
          case 'convert':
            final id = await convertLeadFlow(context, lead, performedBy: perms.scope.name, fromList: true);
            if (id != null && mounted) {
              _load();
              context.push('/staff/customers');
            }
          case 'delete':
            if (await deleteLeadFlow(context, lead, fromList: true, kanban: style == 'kanban')) _load();
        }
      },
    );
  }
}

/// `localeCompare(..., {numeric: true})` of the web Lead ID sorter.
int _naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final pa = re.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final pb = re.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]);
    final nb = int.tryParse(pb[i]);
    final r = na != null && nb != null ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
    if (r != 0) return r;
  }
  return pa.length.compareTo(pb.length);
}

/// "Assigned / Unassigned" KPI: both counts filter the list (toggles).
class _AssignmentKpi extends StatelessWidget {
  const _AssignmentKpi({
    required this.assigned,
    required this.unassigned,
    required this.selected,
    required this.onToggle,
  });

  final int assigned;
  final int unassigned;
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    const color = Color(0xFFA16207);
    Widget count(String key, int n, String label, Color tone) => InkWell(
      onTap: () => onToggle(key),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: selected.contains(key) ? tone.withValues(alpha: 0.12) : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$n',
                style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: tone, height: 1.1),
              ),
              TextSpan(
                text: ' $label',
                style: AppFonts.panel(size: 9.5, weight: FontWeight.w600, color: tone),
              ),
            ],
          ),
        ),
      ),
    );
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'ASSIGNED / UNASSIGNED',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, letterSpacing: 0.4, color: color),
                ),
              ),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.assignment_ind_outlined, size: 15, color: color),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                count('assigned', assigned, 'Assigned', c.success),
                Text(' / ', style: AppFonts.panel(size: 13, color: c.textSubtle)),
                count('unassigned', unassigned, 'Unassigned', unassigned > 0 ? c.danger : c.textMuted),
              ],
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Flexible(
                child: MiniTag(
                  unassigned > 0 ? '30d Auto-Expire' : 'All Assigned',
                  color: unassigned > 0 ? c.warning : c.success,
                ),
              ),
              const SizedBox(width: 6),
              Text('Staff Status', style: AppFonts.panel(size: 11, color: c.textMuted)),
            ],
          ),
        ],
      ),
    );
  }
}

/// One lead of the web card view (LeadCard): Lead ID, the stage dot, the
/// status tag, customer name with the Lead Existed / Repeated tags, source
/// and type tags, mobile, email, district, address, follow-up date, the
/// assigned staff and the assigned vendor.
class LeadCard extends StatelessWidget {
  const LeadCard({super.key, required this.lead, required this.onTap, this.menu, this.onActivate});
  final CrmLead lead;
  final VoidCallback onTap;
  final Widget? menu;
  final VoidCallback? onActivate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final raw = lead.raw;
    // The card dot uses the raw stage (an existing lead at New Lead stays indigo).
    final stage = str(raw, const ['stage'], 'New Lead');
    final type = lead.listLeadType;
    final followUp = str(raw, const ['followUpDate']);
    final email = str(raw, const ['email']);
    final place = leadPlace(lead);
    final address = leadCardAddress(lead);
    final assignee = lead.isAssigned ? lead.assignedTo : '';
    final agent = leadCardIsAgent(lead);
    final source = lead.sourceKey;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: IdChip(lead.leadId)),
                    const SizedBox(width: 6),
                    const Spacer(),
                    Tooltip(
                      message: stage,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: leadStageColor(stage), shape: BoxShape.circle),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: lead.isActive ? null : onActivate,
                      borderRadius: BorderRadius.circular(99),
                      child: Pill(
                        lead.isActive ? 'Active' : 'Inactive',
                        color: lead.isActive ? c.success : c.danger,
                        dense: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  str(raw, const ['customerName'], '—'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                ),
                if (type == 'existing' || lead.isRepeatLead) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      if (type == 'existing') const MiniTag('Lead Existed', color: Color(0xFF2563EB)),
                      if (lead.isRepeatLead) MiniTag(leadRepeatedLabel(lead), color: const Color(0xFF7C3AED)),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                _field(context, RpcIcons.call, str(raw, const ['mobile'])),
                if (email.isNotEmpty) _field(context, RpcIcons.mail, email),
                if (place.isNotEmpty && place != '—') _field(context, Icons.location_on_outlined, place),
                if (address.isNotEmpty)
                  address == 'WhatsApp (Address to be collected)'
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Row(
                            children: [
                              Icon(Icons.location_on_outlined, size: 14, color: c.textSubtle),
                              const SizedBox(width: 5),
                              MiniTag('Address to be collected', color: c.warning),
                            ],
                          ),
                        )
                      : _field(context, Icons.home_outlined, address),
                if (followUp.isNotEmpty) _field(context, Icons.calendar_today_outlined, followUp),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    if (agent)
                      MiniTag(
                        leadAgentTag(lead).isEmpty ? 'Agent' : leadAgentTag(lead),
                        color: const Color(0xFF0891B2),
                        icon: Icons.person_outline_rounded,
                      )
                    else
                      MiniTag(
                        source == 'referel' || source == 'referral' ? 'referral' : source,
                        color: leadSourceTagColor(source),
                      ),
                    MiniTag(type, color: leadTypeTagColor(type)),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Icon(
                      Icons.person_outline_rounded,
                      size: 14,
                      color: assignee.isNotEmpty ? c.info : c.warning,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        assignee.isNotEmpty ? assignee : 'Unassigned',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(
                          size: 12,
                          weight: FontWeight.w600,
                          color: assignee.isNotEmpty ? c.textSecondary : c.warning,
                        ),
                      ),
                    ),
                  ],
                ),
                if (lead.assignedVendor.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  _field(context, Icons.storefront_outlined, lead.assignedVendor),
                ],
              ],
            ),
          ),
          ?menu,
        ],
      ),
    );
  }

  Widget _field(BuildContext context, IconData icon, String text) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Icon(icon, size: 14, color: c.textSubtle),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              text.isEmpty ? '—' : text,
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

/// The list's search box: [PanelSearchField] with an initial text (the
/// `?search=` of a Sales Ranking "View Leads" link).
class _LeadSearchField extends StatefulWidget {
  const _LeadSearchField({super.key, required this.onChanged, required this.hint, this.initial = ''});
  final ValueChanged<String> onChanged;
  final String hint;
  final String initial;

  @override
  State<_LeadSearchField> createState() => _LeadSearchFieldState();
}

class _LeadSearchFieldState extends State<_LeadSearchField> {
  late final _controller = TextEditingController(text: widget.initial);
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: widget.hint,
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _controller.clear();
                  setState(() {});
                  widget.onChanged('');
                },
              ),
      ),
      onChanged: (v) {
        setState(() {});
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 350), () => widget.onChanged(v.trim()));
      },
      onSubmitted: (v) {
        _timer?.cancel();
        widget.onChanged(v.trim());
      },
    );
  }
}
