import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/chart_kit.dart' show CartesianChart, ChartSeries, ChartTipRow;
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';

// Lead Assignment Rules — the live web page O3 (LeadAssignmentRules), its rule
// modal V$e (IndiamartDistrictAssignModal) and the "User Lead Allocation" tab
// G$e (LeadAllocationAnalyticsTab). The web page has two tabs only: its
// /lead-rules/indiamart and /lead-rules/whatsapp routes open "Assignment Rules".
// A rule routes leads of (source, lead type, district) to one user or a
// round-robin list. The backend has no enable / disable flag.

/// Staff for the lead form's pickers: active "Sales and Purchase" users of
/// GET /users/staff-options, or everyone the API returns if none match.
List<StaffOption> salesStaff(List<StaffOption> all) {
  final sp = all.where((s) => s.isSalesAndPurchase).toList();
  return sp.isEmpty ? all : sp;
}

String ruleSourceLabel(String source, List<CrmAgent> agents) {
  if (source.startsWith('agent:')) {
    final id = source.substring(6);
    for (final a in agents) {
      if (a.id.toLowerCase() == id) return 'Agent ${a.code}';
    }
    return 'Agent';
  }
  return CrmMeta.sourceLabel(source);
}

// ─── Web logic, ported literally ─────────────────────────────────────────────

/// T3: the integration-source tags of the rules page.
const ruleSourceTags = {'indiamart': 'Indiamart', 'website': 'Website', 'whatsapp': 'WhatsApp'};

/// E3: `existing` → "Exists", anything else → "New".
String ruleLeadTypeLabel(String type) => type == 'existing' ? 'Exists' : 'New';

/// D3 / W$e: the initials of the first two words.
String ruleInitials(String name) =>
    name.split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0].toUpperCase()).join();

/// j1 + N1 (buildStaffOptions over GET /users): active, non-customer users whose
/// designation reads "sales and purchase", Sales / Purchase first, then by name.
List<StaffOption> ruleStaffOptions(List<Json> users) {
  String designationOf(Json u) => str(u, const ['designation', 'role.designation']).toLowerCase().trim();
  bool keep(Json u) {
    if (u['isActive'] == false) return false;
    final role = u['role'];
    final roleName = [
      if (role is Map) str(asJson(role), const ['name']),
      str(u, const ['roleName']),
      if (role is String) role,
    ].firstWhere((s) => s.isNotEmpty, orElse: () => '').toLowerCase().trim();
    final d = designationOf(u);
    if (roleName == 'customer' || d == 'customer') return false;
    return d.replaceAll('&', 'and').replaceAll(RegExp(r'[\s_-]+'), ' ').trim() == 'sales and purchase';
  }

  String nameOf(Json u) => str(u, const ['fullName', 'name', 'email']).toLowerCase();
  bool salesFirst(Json u) => designationOf(u).contains('sales') || designationOf(u).contains('purchase');
  final kept = users.where(keep).toList()
    ..sort((a, b) {
      final sa = salesFirst(a), sb = salesFirst(b);
      if (sa != sb) return sa ? -1 : 1;
      return nameOf(a).compareTo(nameOf(b));
    });
  return [
    for (final u in kept)
      StaffOption({
        ...u,
        if (str(u, const ['_id', 'id']).isEmpty) '_id': str(u, const ['fullName', 'name', 'email'], 'Staff'),
      }),
  ];
}

String _agentCode(CrmAgent a) => str(a.raw, const ['agentId']).trim();
String _agentName(CrmAgent a) => str(a.raw, const ['agentName'], 'Agent').trim();

/// O3 `a`: `agent:<id lower-case>` → "AG-001 — Name" (or the name alone), for
/// the rules list and its source filter.
Map<String, String> ruleAgentLabels(List<CrmAgent> agents) => {
  for (final a in agents)
    'agent:${a.id.toLowerCase()}': _agentCode(a).isEmpty ? _agentName(a) : '${_agentCode(a)} — ${_agentName(a)}',
};

/// Source label of a rule row: the T3 tag, then the agent map, else the raw value.
String ruleRowSourceLabel(String source, Map<String, String> agentLabels) =>
    ruleSourceTags[source] ?? agentLabels[source] ?? source;

/// V$e `m`: the rule modal's source options — the three channels, then every
/// agent as `agent:<id>` labelled with its agent code (or name).
List<String> ruleFormSources(List<CrmAgent> agents) => [
  ...ruleSourceTags.keys,
  for (final a in agents) 'agent:${a.id}',
];

String ruleFormSourceLabel(String source, List<CrmAgent> agents) {
  final tag = ruleSourceTags[source];
  if (tag != null) return tag;
  if (source.startsWith('agent:')) {
    final id = source.substring(6).toLowerCase();
    for (final a in agents) {
      if (a.id.toLowerCase() == id) return _agentCode(a).isNotEmpty ? _agentCode(a) : _agentName(a);
    }
  }
  return source;
}

/// One assigned user of a rule row (O3 `le` users).
class RuleUserView {
  const RuleUserView(this.userId, this.userName, this.userEmail, this.userDesignation);
  final String userId;
  final String userName;
  final String userEmail;
  final String userDesignation;
}

/// One row of the web rules table (O3 `le`): populated users, or ids resolved
/// against the staff options ("Assigned Staff" when unknown).
class RuleView {
  RuleView(this.rule, List<StaffOption> staff)
    : users = [
        for (final e in rule.assignedEntries)
          if (_entryId(e).isNotEmpty) _userView(e, staff),
      ];

  final AssignmentRule rule;
  final List<RuleUserView> users;

  static String _entryId(Object e) => e is Map ? idOf(e) : e.toString();

  static RuleUserView _userView(Object e, List<StaffOption> staff) {
    final t = e is Map ? asJson(e) : const <String, dynamic>{};
    final id = _entryId(e);
    final s = staff.where((o) => o.id == id).firstOrNull;
    return RuleUserView(
      id,
      str(t, const ['fullName', 'name']).isNotEmpty ? str(t, const ['fullName', 'name']) : (s?.name ?? 'Assigned Staff'),
      str(t, const ['email']).isNotEmpty ? str(t, const ['email']) : (s?.email ?? ''),
      str(t, const ['designation']),
    );
  }

  String get id => rule.id;
  String get source => rule.source;
  String get leadType => rule.leadType;
  String get district => rule.district;
  List<String> get userIds => [for (final u in users) u.userId];
  String get userName => users.map((u) => u.userName).join(', ');
  String get userEmail => users.map((u) => u.userEmail).where((e) => e.isNotEmpty).join(', ');
  bool get isRoundRobin => users.length > 1;
  String get method => isRoundRobin ? 'Round-Robin (${users.length})' : 'Direct';
}

/// O3 `ue`: the rules-tab filters and search (district, user names / emails,
/// source tag, lead-type tag).
List<RuleView> filterRuleViews(
  List<RuleView> rows, {
  String query = '',
  Set<String> sources = const {},
  Set<String> types = const {},
  Set<String> users = const {},
}) {
  final q = query.trim().toLowerCase();
  return rows.where((t) {
    if (sources.isNotEmpty && !sources.contains(t.source)) return false;
    if (types.isNotEmpty && !types.contains(t.leadType.isEmpty ? 'new' : t.leadType)) return false;
    if (users.isNotEmpty && !t.userIds.any(users.contains)) return false;
    if (q.isEmpty) return true;
    final source = ruleSourceTags[t.source]?.toLowerCase() ?? t.source;
    final type = switch (t.leadType) {
      'new' => 'new',
      'existing' => 'exists',
      final other => other,
    };
    return t.district.toLowerCase().contains(q) ||
        t.userName.toLowerCase().contains(q) ||
        t.userEmail.toLowerCase().contains(q) ||
        source.contains(q) ||
        type.contains(q);
  }).toList();
}

/// O3 `de`: the KPI counts, over every rule (filters don't apply).
({int total, int indiamart, int website, int whatsapp}) ruleCounts(List<RuleView> rows) {
  int of(String s) => rows.where((r) => r.source == s).length;
  return (total: rows.length, indiamart: of('indiamart'), website: of('website'), whatsapp: of('whatsapp'));
}

/// The rule modal's `assignedBySourceMap` (O3 `ce`) and `isTaken`: a
/// (source, district, lead type) is taken while a rule with users holds it.
class RuleAvailability {
  RuleAvailability(Iterable<AssignmentRule> rules) {
    for (final r in rules) {
      if (r.userIds.isEmpty || r.district.isEmpty) continue;
      _taken.putIfAbsent(r.source, () => {}).add('${r.district}__${r.leadType}');
    }
  }

  final _taken = <String, Set<String>>{};
  static const _bothTypes = {'new', 'existing'};

  bool taken(String source, String district, String leadType) {
    final keys = _taken[source] ?? const <String>{};
    return keys.contains('${district}__$leadType') || (leadType == 'new' && keys.contains(district));
  }

  static List<String> _base(Iterable<String> sources) =>
      sources.contains('whatsapp') ? [CrmMeta.allDistricts, ...tamilNaduDistricts] : tamilNaduDistricts;

  /// Create rows (`S`): districts with at least one free source × type pair
  /// (both types when none is picked).
  List<String> createDistricts(Set<String> sources, Set<String> types) {
    final t = types.isNotEmpty ? types : _bothTypes;
    return _base(sources).where((d) => sources.isEmpty || sources.any((s) => t.any((y) => !taken(s, d, y)))).toList();
  }

  /// Create rows (`D`): the picked districts still free after a source / type change.
  Set<String> keepDistricts(Set<String> districts, Set<String> sources, Set<String> types) {
    if (districts.isEmpty || sources.isEmpty) return districts;
    final t = types.isNotEmpty ? types : _bothTypes;
    return districts.where((d) => sources.any((s) => t.any((y) => !taken(s, d, y)))).toSet();
  }

  /// Edit (`C` / `w`): the rule's own district stays while its source and type
  /// are unchanged; otherwise the district must be free.
  bool keeps(AssignmentRule rule, String source, String leadType, String district) =>
      source.isEmpty ||
      (source == rule.source && leadType == rule.leadType && district == rule.district) ||
      !taken(source, district, leadType);

  List<String> editDistricts(AssignmentRule rule, String source, String leadType) =>
      _base([source]).where((d) => keeps(rule, source, leadType, d)).toList();
}

/// G$e `w`: the growth badge of "Leads Allocated Per User".
class AllocationGrowth {
  AllocationGrowth._(this.current, this.prev, this.pct, this.label);

  factory AllocationGrowth.of(AllocationStats s, {required bool hasDate}) {
    final current = hasDate ? s.totalAllocated : s.yesterdayCount;
    final prev = s.previousDayCount;
    final diff = current - prev;
    // Math.round: halves round up.
    final pct = prev > 0 ? (diff / prev * 100 + 0.5).floor() : (current > 0 ? 100 : 0);
    return AllocationGrowth._(current, prev, pct, hasDate ? 'vs prev day' : 'yesterday vs prev day');
  }

  final int current;
  final int prev;
  final int pct;
  final String label;
  int get diff => current - prev;
  bool get isUp => diff > 0;
  bool get isDown => diff < 0;
  String get text => '${diff > 0 ? '+$pct%' : '$pct%'} (${diff >= 0 ? '+$diff' : '$diff'})';
}

/// G$e `E`: the chart name — the first two words of the user name.
String allocationBarName(AllocationUser u) {
  final n = str(u.raw, const ['userName']).split(' ').take(2).join(' ');
  return n.isEmpty ? 'Staff' : n;
}

/// G$e `ee`: the Leads list query for one user (and an optional source).
Map<String, String> allocationLeadsQuery(
  AllocationUser u, {
  DateTime? date,
  String? source,
  Set<String> sources = const {},
}) {
  final userName = str(u.raw, const ['userName']);
  return {
    if (u.userId.isNotEmpty && !u.userId.startsWith('name:'))
      'userId': u.userId
    else if (userName.isNotEmpty)
      'userName': userName,
    if (date != null) 'date': DateFormat('yyyy-MM-dd').format(date),
    if (source != null)
      'source': source
    else if (sources.length == 1 && const ['indiamart', 'website'].contains(sources.first))
      'source': sources.first,
  };
}

// ─── Page ────────────────────────────────────────────────────────────────────

const _pageSubtitle = 'Configure automatic district-based round-robin lead routing for Indiamart and Website.';

class LeadRulesScreen extends StatefulWidget {
  const LeadRulesScreen({super.key, this.initialTab = 0});

  /// 0 = Assignment Rules, 1 = User Lead Allocation.
  final int initialTab;

  @override
  State<LeadRulesScreen> createState() => _LeadRulesScreenState();
}

class _LeadRulesScreenState extends State<LeadRulesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 1),
  );
  // Loaded once for both tabs, as O3 does (useGetUsersQuery + useGetAgentsQuery).
  List<StaffOption> _staff = const [];
  List<CrmAgent> _agents = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPickers());
  }

  Future<void> _loadPickers() async {
    final repo = CrmCoreRepository.of(context);
    final staff = repo.ruleUsers().then(ruleStaffOptions).catchError((_) => <StaffOption>[]);
    final agents = repo.ruleAgents().catchError((_) => <CrmAgent>[]);
    final s = await staff;
    final a = await agents;
    if (mounted) {
      setState(() {
        _staff = s;
        _agents = a;
      });
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return RequireAccess(
      module: ModuleKeys.crm,
      title: 'Lead Assignment Rules',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Lead Assignment Rules')),
flexibleSpace: const AppBarSkyline(),
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: c.action,
            labelColor: c.action,
            unselectedLabelColor: c.textMuted,
            tabs: const [
              Tab(text: 'Assignment Rules'),
              Tab(text: 'User Lead Allocation'),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _RulesTab(staff: _staff, agents: _agents),
            AllocationTab(staff: _staff),
          ],
        ),
      ),
    );
  }
}

// ─── Rules tab ───────────────────────────────────────────────────────────────

class _RulesTab extends StatefulWidget {
  const _RulesTab({required this.staff, required this.agents});
  final List<StaffOption> staff;
  final List<CrmAgent> agents;

  @override
  State<_RulesTab> createState() => _RulesTabState();
}

class _RulesTabState extends State<_RulesTab> with AutomaticKeepAliveClientMixin {
  List<AssignmentRule>? _rules;
  Object? _error;
  bool _loading = true;
  String _query = '';
  int _searchEpoch = 0;
  Set<String> _sources = {};
  Set<String> _types = {};
  Set<String> _users = {};
  int _page = 1;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rules = await CrmCoreRepository.of(context).assignmentRules();
      if (!mounted) return;
      setState(() {
        _rules = rules;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rules != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm({AssignmentRule? rule}) async {
    if (_rules == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => RuleFormScreen(rule: rule, existing: _rules!, staff: widget.staff, agents: widget.agents),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _delete(RuleView row) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.panel.bgCard,
      builder: (_) => _RuleDeleteSheet(row: row, staff: widget.staff, repo: CrmCoreRepository.of(context)),
    );
    if (done == true) await _load();
  }

  bool get _hasFilters => _query.trim().isNotEmpty || _sources.isNotEmpty || _types.isNotEmpty || _users.isNotEmpty;

  void _setFilter(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rules = _rules;
    if (rules == null) {
      if (_loading) return const LoadingView(message: 'Loading lead assignment rules...');
      return MessageView.error(_error ?? 'Error', onRetry: _load);
    }
    final c = context.panel;
    final agentLabels = ruleAgentLabels(widget.agents);
    final rows = [for (final r in rules) RuleView(r, widget.staff)];
    final visible = filterRuleViews(rows, query: _query, sources: _sources, types: _types, users: _users);
    final counts = ruleCounts(rows);
    final pageRows = PagerBar.slice(visible, _page, _pageSize);
    final sourceOptions = [...ruleSourceTags.keys, ...agentLabels.keys];
    String sourceOptionLabel(String s) => ruleRowSourceLabel(s, agentLabels);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          const PageSubtitle(_pageSubtitle),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
            child: PanelSearchField(
              key: ValueKey(_searchEpoch),
              hint: 'Search by source, lead type, district, or user…',
              onChanged: (v) => _setFilter(() => _query = v),
            ),
          ),
          FilterChipRow(
            canReset: _hasFilters,
            onReset: () {
              _setFilter(() {
                _query = '';
                _searchEpoch++;
                _sources = {};
                _types = {};
                _users = {};
              });
              _load();
            },
            chips: [
              DropdownFilterChip(
                label: filterLabel('All Sources', _sources.map(sourceOptionLabel)),
                active: _sources.isNotEmpty,
                onTap: () async {
                  final v = await pickFilter(
                    context,
                    title: 'Sources',
                    options: sourceOptions,
                    selected: _sources,
                    labelOf: sourceOptionLabel,
                  );
                  if (v != null) _setFilter(() => _sources = v);
                },
              ),
              DropdownFilterChip(
                label: filterLabel('All Lead Types', _types.map(ruleLeadTypeLabel)),
                active: _types.isNotEmpty,
                onTap: () async {
                  final v = await pickFilter(
                    context,
                    title: 'Lead types',
                    options: const ['new', 'existing'],
                    selected: _types,
                    labelOf: ruleLeadTypeLabel,
                  );
                  if (v != null) _setFilter(() => _types = v);
                },
              ),
              DropdownFilterChip(
                label: filterLabel(
                  'All Assigned Users',
                  widget.staff.where((s) => _users.contains(s.id)).map((s) => s.name),
                ),
                active: _users.isNotEmpty,
                onTap: () async {
                  final v = await pickMany<StaffOption>(
                    context,
                    title: 'Assigned Users',
                    options: widget.staff,
                    selected: widget.staff.where((s) => _users.contains(s.id)).toList(),
                    labelOf: (s) => s.name,
                    subtitleOf: (s) => s.email,
                  );
                  if (v != null) _setFilter(() => _users = {for (final s in v) s.id});
                },
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: KpiGrid(
              tiles: [
                CrmKpiCard(
                  title: 'Total Rules',
                  value: '${counts.total}',
                  subtext: 'Active source-district rules',
                  icon: Icons.account_tree_outlined,
                  color: const Color(0xFF7C3AED),
                ),
                CrmKpiCard(
                  title: 'Indiamart Rules',
                  value: '${counts.indiamart}',
                  subtext: 'Districts mapped for Indiamart',
                  icon: Icons.storefront_outlined,
                  color: CrmMeta.sourceColor('indiamart'),
                ),
                CrmKpiCard(
                  title: 'Website Rules',
                  value: '${counts.website}',
                  subtext: 'Districts mapped for Website',
                  icon: Icons.language_rounded,
                  color: const Color(0xFF0891B2),
                ),
                CrmKpiCard(
                  title: 'WhatsApp Rules',
                  value: '${counts.whatsapp}',
                  subtext: 'Districts mapped for WhatsApp',
                  icon: RpcIcons.whatsapp,
                  color: CrmMeta.sourceColor('whatsapp'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 6, 0),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 16,
                  decoration: BoxDecoration(color: c.action, borderRadius: BorderRadius.circular(4)),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Lead Assignment',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 15.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: MiniTag(
                    '${visible.length} ${visible.length == 1 ? 'rule' : 'rules'}',
                    color: const Color(0xFF0891B2),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: c.action),
                onPressed: _openForm,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Create Assignment Rule'),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
            child: Column(
              children: [
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 30),
                    child: MessageView(
                      icon: Icons.account_tree_outlined,
                      title: _hasFilters
                          ? 'No matching assignment rules found.'
                          : 'No lead assignment rules configured yet.',
                      message:
                          'Click "Create Assignment Rule" to map an integration source and district to sales users.',
                    ),
                  )
                else ...[
                  for (var i = 0; i < pageRows.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _RuleCard(
                        index:
                            (_page.clamp(1, PagerBar.pages(visible.length, _pageSize)) - 1) * _pageSize +
                            i +
                            1,
                        row: pageRows[i],
                        sourceLabel: ruleRowSourceLabel(pageRows[i].source, agentLabels),
                        onEdit: () => _openForm(rule: pageRows[i].rule),
                        onDelete: () => _delete(pageRows[i]),
                      ),
                    ),
                  PagerBar(
                    total: visible.length,
                    page: _page,
                    pageSize: _pageSize,
                    sizes: const [10, 20, 38, 50],
                    noun: 'assignment rules',
                    onPage: (p) => setState(() => _page = p),
                    onPageSize: (s) => setState(() {
                      _pageSize = s;
                      _page = 1;
                    }),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A round avatar with the web's two-word initials (or a person icon).
class _RuleAvatar extends StatelessWidget {
  const _RuleAvatar(this.name, {this.size = 28});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tone = context.panel.primary;
    final initials = ruleInitials(name);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tone.withValues(alpha: context.panel.isDark ? 0.25 : 0.12),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: initials.isEmpty
          ? Icon(Icons.person_outline_rounded, size: size * 0.55, color: tone)
          : Text(initials, style: AppFonts.panel(size: size * 0.36, weight: FontWeight.w800, color: tone)),
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({
    required this.index,
    required this.row,
    required this.sourceLabel,
    required this.onEdit,
    required this.onDelete,
  });
  final int index;
  final RuleView row;
  final String sourceLabel;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final users = row.users;
    final single = users.isEmpty ? const RuleUserView('', '', '', '') : users.first;
    final singleSub = single.userDesignation.isNotEmpty ? single.userDesignation : single.userEmail;
    return PanelCard(
      onTap: onEdit,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(sourceLabel, color: CrmMeta.sourceColor(row.source), dense: true),
                    Pill(
                      ruleLeadTypeLabel(row.leadType),
                      color: row.leadType == 'existing' ? const Color(0xFF2F54EB) : const Color(0xFF16A34A),
                      dense: true,
                    ),
                    Pill(
                      row.method,
                      color: row.isRoundRobin ? const Color(0xFF7C3AED) : const Color(0xFF0891B2),
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('#$index ', style: AppFonts.panel(size: 12, color: c.textSubtle)),
                    Icon(Icons.location_on_outlined, size: 16, color: c.action),
                    const SizedBox(width: 3),
                    Expanded(
                      child: Text(
                        row.district,
                        style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                  ],
                ),
                Text(
                  row.rule.updatedAt == null ? 'Tamil Nadu' : 'Updated ${Fmt.date(row.rule.updatedAt)}',
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
                const SizedBox(height: 8),
                if (users.length <= 1)
                  Row(
                    children: [
                      _RuleAvatar(single.userName, size: 30),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (single.userName.isNotEmpty)
                              Text(
                                single.userName,
                                style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                              ),
                            if (singleSub.isNotEmpty)
                              Text(
                                singleSub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 11.5, color: c.textMuted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < users.length; i++)
                        Container(
                          padding: const EdgeInsets.fromLTRB(3, 3, 9, 3),
                          decoration: BoxDecoration(
                            color: c.bgMuted,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: c.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _RuleAvatar(users[i].userName, size: 20),
                              const SizedBox(width: 6),
                              Text(
                                '${i + 1}. ${users[i].userName}',
                                style: AppFonts.panel(size: 12, weight: FontWeight.w500, color: c.textPrimary),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit Assignment Rule')),
              PopupMenuItem(value: 'delete', child: Text('Delete Rule')),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Delete with reassignment ────────────────────────────────────────────────

class _RuleDeleteSheet extends StatefulWidget {
  const _RuleDeleteSheet({required this.row, required this.staff, required this.repo});
  final RuleView row;
  final List<StaffOption> staff;
  final CrmCoreRepository repo;

  @override
  State<_RuleDeleteSheet> createState() => _RuleDeleteSheetState();
}

class _RuleDeleteSheetState extends State<_RuleDeleteSheet> {
  RuleImpact? _impact;
  Object? _error;
  List<StaffOption> _reassign = [];
  String? _pickError;
  bool _saving = false;

  /// Legacy district rows (no document id) skip the impact check, as on the web.
  bool get _checked => widget.row.id.isEmpty || _impact != null;

  @override
  void initState() {
    super.initState();
    if (widget.row.id.isNotEmpty) _check();
  }

  Future<void> _check() async {
    setState(() => _error = null);
    try {
      final impact = await widget.repo.ruleImpact(widget.row.id);
      if (mounted) setState(() => _impact = impact);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Staff outside the rule, or everyone when that leaves nobody.
  List<StaffOption> get _options {
    final others = widget.staff.where((s) => !widget.row.userIds.contains(s.id)).toList();
    return others.isEmpty ? widget.staff : others;
  }

  String get _sourceLabel => ruleSourceTags[widget.row.source] ?? widget.row.source;

  Future<void> _submit() async {
    final row = widget.row;
    final affected = _impact?.affectedLeadCount ?? 0;
    if (affected > 0 && _reassign.isEmpty) {
      setState(() => _pickError = 'Please select at least one user to reassign the allocated leads');
      return;
    }
    final fallback = 'Deleted assignment rule for ${row.district} ($_sourceLabel).';
    setState(() => _saving = true);
    try {
      String message;
      if (row.id.isNotEmpty) {
        final res = await widget.repo.deleteAssignmentRule(
          row.id,
          reassignToUserIds: affected > 0 ? [for (final s in _reassign) s.id] : const [],
        );
        message = str(res, const ['message'], fallback);
      } else {
        await widget.repo.saveAssignmentRule({
          'source': row.source,
          'district': row.district,
          'userIds': <String>[],
          'userId': null,
        });
        message = fallback;
      }
      if (!mounted) return;
      showSnack(context, message);
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorSnack(context, e is ApiException ? e : 'Failed to delete assignment rule');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = widget.row;
    final impact = _impact;
    final affected = impact?.affectedLeadCount ?? 0;
    Widget content;
    if (_error != null) {
      content = Column(
        children: [
          CrmErrorBanner(
            _error is ApiException ? (_error as ApiException).message : 'Failed to check allocated leads',
          ),
          OutlinedButton(onPressed: _check, child: const Text('Try again')),
        ],
      );
    } else if (!_checked) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            const CircularProgressIndicator(strokeWidth: 2.4),
            const SizedBox(height: 12),
            Text(
              'Checking allocated leads for this rule...',
              style: AppFonts.panel(size: 13, color: c.textMuted),
            ),
          ],
        ),
      );
    } else if (affected > 0) {
      final preview = impact!.leadsPreview;
      final leads = preview.isEmpty
          ? ''
          : 'Leads: ${preview.map((l) => '${str(l, const ['leadId'], 'Lead')} (${str(l, const ['customerName'], '—')})').join(', ')}'
                '${affected > preview.length ? '…' : ''}';
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CrmNote(
            '$affected active lead(s) are currently allocated to the assigned user(s)\n'
            'Select replacement user(s) to reassign these leads and update this assignment rule.'
            '${leads.isEmpty ? '' : '\n$leads'}',
            color: c.warning,
            icon: Icons.warning_amber_rounded,
          ),
          const SizedBox(height: 12),
          PickerField(
            label: 'Reassign Allocated Leads To',
            required: true,
            icon: Icons.group_add_outlined,
            text: _reassign.map((s) => s.name).join(', '),
            errorText: _pickError,
            helper: 'Select one or multiple users. Multiple users will receive the allocated leads in round-robin order.',
            onTap: () async {
              final picked = await pickMany<StaffOption>(
                context,
                title: 'Reassign Allocated Leads To',
                options: _options,
                selected: _reassign,
                labelOf: (s) => s.name,
                subtitleOf: (s) => s.email,
              );
              if (picked != null) {
                setState(() {
                  _reassign = picked;
                  _pickError = null;
                });
              }
            },
          ),
        ],
      );
    } else {
      content = CrmNote(
        'No active leads are currently allocated to this rule. Deleting it will make ${r.district} available again '
        'under $_sourceLabel.',
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Delete Assignment Rule',
              style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
            ),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(
                text: 'Rule: ',
                children: [
                  TextSpan(
                    text: r.district,
                    style: TextStyle(fontWeight: FontWeight.w700, color: c.textPrimary),
                  ),
                  TextSpan(text: ' ($_sourceLabel)'),
                ],
              ),
              style: AppFonts.panel(size: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 14),
            content,
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: c.danger),
                    onPressed: !_checked || _saving ? null : _submit,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(affected > 0 ? 'Reassign & Update' : 'Delete Rule'),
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

// ─── Create / edit (IndiamartDistrictAssignModal) ────────────────────────────

class _RuleRow {
  Set<String> sources = {};
  Set<String> leadTypes = {};
  Set<String> districts = {};
  List<StaffOption> users = [];
  Map<String, String> errors = {};
}

class RuleFormScreen extends StatefulWidget {
  const RuleFormScreen({
    super.key,
    this.rule,
    required this.existing,
    required this.staff,
    required this.agents,
  });
  final AssignmentRule? rule;
  final List<AssignmentRule> existing;
  final List<StaffOption> staff;
  final List<CrmAgent> agents;

  @override
  State<RuleFormScreen> createState() => _RuleFormScreenState();
}

class _RuleFormScreenState extends State<RuleFormScreen> {
  final _rows = <_RuleRow>[_RuleRow()];
  late final RuleAvailability _availability = RuleAvailability(widget.existing);
  // Edit mode
  late String _source;
  late String _leadType;
  late String _district;
  late List<StaffOption> _users;
  final Map<String, String> _errors = {};
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.rule != null;

  List<String> get _sourceOptions => ruleFormSources(widget.agents);

  String _sourceLabel(String s) => ruleFormSourceLabel(s, widget.agents);

  @override
  void initState() {
    super.initState();
    final r = widget.rule;
    _source = r?.source ?? 'indiamart';
    _leadType = r == null || r.leadType.isEmpty ? 'new' : r.leadType;
    _district = r?.district ?? '';
    final view = r == null ? null : RuleView(r, widget.staff);
    _users = view == null
        ? []
        : [
            for (final u in view.users)
              widget.staff.firstWhere(
                (s) => s.id == u.userId,
                orElse: () => StaffOption({'_id': u.userId, 'fullName': u.userName, 'email': u.userEmail}),
              ),
          ];
  }

  /// Selections keep the option values; the taken checks compare lower-case (`y`).
  static Set<String> _lc(Set<String> s) => {for (final v in s) v.toLowerCase()};

  /// Edit mode (`w`): drop the district once the source / type makes it taken.
  void _editChanged() {
    final rule = widget.rule!;
    if (_district.isNotEmpty && !_availability.keeps(rule, _source.toLowerCase(), _leadType, _district)) {
      _district = '';
    }
  }

  Future<Set<String>?> _pickSet(
    String title,
    List<String> options,
    Set<String> selected,
    String Function(String) label,
  ) async {
    final res = await pickMany<String>(
      context,
      title: title,
      options: options,
      selected: selected.toList(),
      labelOf: label,
    );
    return res?.toSet();
  }

  Future<List<StaffOption>?> _pickUsers(List<StaffOption> selected) => pickMany<StaffOption>(
    context,
    title: 'Assign To Users',
    options: widget.staff,
    selected: selected,
    labelOf: (s) => s.name,
    subtitleOf: (s) => s.email,
  );

  bool _validateRows() {
    var ok = true;
    for (final r in _rows) {
      r.errors = {
        if (r.sources.isEmpty) 'sources': 'Select source(s)',
        if (r.leadTypes.isEmpty) 'leadTypes': 'Select type(s)',
        if (r.districts.isEmpty) 'districts': 'Select district(s)',
        if (r.users.isEmpty) 'users': 'Select user(s)',
      };
      if (r.errors.isNotEmpty) ok = false;
    }
    setState(() {});
    return ok;
  }

  Future<void> _saveCreate() async {
    if (!_validateRows()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = CrmCoreRepository.of(context);
    var created = 0;
    var skipped = 0;
    var lastMessage = '';
    try {
      for (final r in _rows) {
        try {
          final res = await repo.saveAssignmentRule({
            'sources': r.sources.toList(),
            'leadTypes': r.leadTypes.toList(),
            'districts': r.districts.toList(),
            'userIds': [for (final u in r.users) u.id],
            'mode': 'create',
          });
          created += numOrNull(res, const ['createdCount'])?.toInt() ?? (res['assignment'] != null ? 1 : 0);
          skipped += numOr(res, const ['skippedCount']).toInt();
          final m = str(res, const ['message']);
          if (m.isNotEmpty) lastMessage = m;
        } on ApiException catch (e) {
          if (e.statusCode == 409 && _rows.length > 1) {
            skipped++;
          } else {
            rethrow;
          }
        }
      }
      if (!mounted) return;
      if (_rows.length == 1 && lastMessage.isNotEmpty) {
        showSnack(context, lastMessage);
      } else if (created > 0) {
        showSnack(
          context,
          skipped > 0
              ? 'Created $created assignment rule(s) ($skipped already existed and were skipped).'
              : 'Created $created assignment rule(s) successfully.',
        );
      } else {
        showSnack(context, 'All selected assignment rule combinations already exist.');
      }
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Failed to save assignment rule');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveEdit() async {
    _errors
      ..clear()
      ..addAll({
        if (_source.isEmpty) 'source': 'Please select an integration source',
        if (_leadType.isEmpty) 'leadType': 'Please select a lead type',
        if (_district.isEmpty) 'district': 'Please choose a district',
        if (_users.isEmpty) 'users': 'Please select at least one user to assign',
      });
    setState(() {});
    if (_errors.isNotEmpty) return;
    final r = widget.rule!;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await CrmCoreRepository.of(context).saveAssignmentRule({
        'ruleId': r.id.isEmpty ? null : r.id,
        'previousSource': r.source,
        'previousDistrict': r.district,
        'previousLeadType': r.leadType.isEmpty ? 'new' : r.leadType,
        'source': _source,
        'leadType': _leadType,
        'district': _district,
        'userIds': [for (final u in _users) u.id],
        'mode': 'edit',
      });
      if (!mounted) return;
      showSnack(context, str(res, const ['message'], 'Lead assignment rule updated successfully.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Failed to save assignment rule');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_isEdit ? 'Edit Lead Assignment Rule' : 'Create Lead Assignment Rule')),
        flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _isEdit ? 'Update Rule' : 'Save Rule',
        loading: _saving,
        onPressed: _isEdit ? _saveEdit : _saveCreate,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Automatically route incoming leads by integration source and district',
              style: AppFonts.panel(size: 12.5, color: context.panel.textMuted),
            ),
          ),
          if (_error != null) CrmErrorBanner(_error!),
          if (_isEdit) ..._editFields() else ..._createRows(),
          if (!_isEdit)
            OutlinedButton.icon(
              onPressed: () => setState(() => _rows.add(_RuleRow())),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Another Rule'),
            ),
        ],
      ),
    );
  }

  List<Widget> _editFields() {
    final rule = widget.rule!;
    final districts = _availability.editDistricts(rule, _source.toLowerCase(), _leadType);
    final types = {'new', 'existing', _leadType}.toList();
    return [
      FormSection(
        title: 'Rule',
        icon: Icons.rule_rounded,
        children: [
          PickerField(
            label: 'Integration Source',
            required: true,
            icon: Icons.hub_outlined,
            text: _source.isEmpty ? '' : _sourceLabel(_source),
            errorText: _errors['source'],
            onTap: () async {
              final v = await pickOne<String>(
                context,
                title: 'Integration Source',
                options: _sourceOptions,
                selected: _source,
                labelOf: _sourceLabel,
              );
              if (v == null) return;
              setState(() {
                _source = v;
                _editChanged();
              });
            },
          ),
          PanelDropdown<String>(
            label: 'Lead Type',
            required: true,
            value: _leadType,
            items: types,
            itemLabel: ruleLeadTypeLabel,
            onChanged: (v) => setState(() {
              _leadType = v ?? _leadType;
              _editChanged();
            }),
          ),
          PickerField(
            label: 'District (Tamil Nadu)',
            required: true,
            icon: Icons.location_on_outlined,
            enabled: _source.isNotEmpty,
            helper: _source.isEmpty ? 'Select an integration source first' : null,
            text: _district,
            errorText: _errors['district'],
            onTap: () async {
              if (districts.isEmpty) {
                showSnack(context, 'All Tamil Nadu districts are already assigned for the selected source(s)');
                return;
              }
              final v = await pickOne<String>(
                context,
                title: 'Select Tamil Nadu district',
                options: districts,
                selected: _district,
                labelOf: (s) => s,
              );
              if (v != null) setState(() => _district = v);
            },
          ),
          PickerField(
            label: 'Assign To Users',
            required: true,
            icon: Icons.group_outlined,
            text: _users.map((u) => u.name).join(', '),
            errorText: _errors['users'],
            helper: 'Select one or multiple users. Multiple users receive incoming leads in round-robin order.',
            onTap: () async {
              final v = await _pickUsers(_users);
              if (v != null) setState(() => _users = v);
            },
          ),
        ],
      ),
    ];
  }

  List<Widget> _createRows() => [
    for (var i = 0; i < _rows.length; i++)
      FormSection(
        title: 'Rule #${i + 1}',
        icon: Icons.rule_rounded,
        trailing: _rows.length > 1
            ? TextButton.icon(
                onPressed: () => setState(() => _rows.removeAt(i)),
                style: TextButton.styleFrom(foregroundColor: context.panel.danger),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Remove'),
              )
            : null,
        children: [
          PickerField(
            label: 'Integration Source',
            required: true,
            icon: Icons.hub_outlined,
            text: _rows[i].sources.map(_sourceLabel).join(', '),
            errorText: _rows[i].errors['sources'],
            onTap: () async {
              final v = await _pickSet('Integration Source', _sourceOptions, _rows[i].sources, _sourceLabel);
              if (v == null) return;
              setState(() {
                _rows[i].sources = v;
                _rows[i].districts = _availability.keepDistricts(_rows[i].districts, _lc(v), _rows[i].leadTypes);
              });
            },
          ),
          PickerField(
            label: 'Lead Type',
            required: true,
            icon: Icons.category_outlined,
            helper: _rows[i].leadTypes.isEmpty ? 'New / Exists' : null,
            text: _rows[i].leadTypes.map(ruleLeadTypeLabel).join(', '),
            errorText: _rows[i].errors['leadTypes'],
            onTap: () async {
              final v = await _pickSet('Lead Type', const ['new', 'existing'], _rows[i].leadTypes, ruleLeadTypeLabel);
              if (v == null) return;
              setState(() {
                _rows[i].leadTypes = v;
                _rows[i].districts = _availability.keepDistricts(_rows[i].districts, _lc(_rows[i].sources), v);
              });
            },
          ),
          PickerField(
            label: 'District (Tamil Nadu)',
            required: true,
            icon: Icons.location_on_outlined,
            enabled: _rows[i].sources.isNotEmpty,
            helper: _rows[i].sources.isEmpty ? 'Select source first' : null,
            text: _rows[i].districts.join(', '),
            errorText: _rows[i].errors['districts'],
            onTap: () async {
              final options = _availability.createDistricts(_lc(_rows[i].sources), _rows[i].leadTypes);
              if (options.isEmpty) {
                showSnack(context, 'All districts assigned');
                return;
              }
              final v = await _pickSet('Select district(s)', options, _rows[i].districts, (s) => s);
              if (v != null) setState(() => _rows[i].districts = v);
            },
          ),
          PickerField(
            label: 'Assign To Users',
            required: true,
            icon: Icons.group_outlined,
            text: _rows[i].users.map((u) => u.name).join(', '),
            errorText: _rows[i].errors['users'],
            onTap: () async {
              final v = await _pickUsers(_rows[i].users);
              if (v != null) setState(() => _rows[i].users = v);
            },
          ),
        ],
      ),
  ];
}

// ─── User lead allocation (G$e / LeadAllocationAnalyticsTab) ─────────────────

/// Source colours of the allocation tab (C3).
const _allocColors = {
  'indiamart': Color(0xFFEA580C),
  'website': Color(0xFF2563EB),
  'manual': Color(0xFF10B981),
};

/// U$e: the allocation tab's source filter.
const _allocSources = {'indiamart': 'Indiamart', 'website': 'Website', 'manual': 'Manual'};

class AllocationTab extends StatefulWidget {
  const AllocationTab({super.key, this.staff = const []});

  /// The page's staff options (O3 `r`), for "All Assigned Users".
  final List<StaffOption> staff;

  @override
  State<AllocationTab> createState() => _AllocationTabState();
}

class _AllocationTabState extends State<AllocationTab> with AutomaticKeepAliveClientMixin {
  AllocationStats? _stats;
  Object? _error;
  bool _loading = true;
  DateTime? _date = DateTime.now();
  Set<String> _sources = {};
  Set<String> _users = {};
  String _query = '';
  int _searchEpoch = 0;
  int _page = 1;
  int _pageSize = 10;

  bool get _isToday {
    final d = _date;
    if (d == null) return false;
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String? get _dateParam => _date == null ? null : DateFormat('yyyy-MM-dd').format(_date!);

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final s = await CrmCoreRepository.of(
        context,
      ).allocationStats(date: _dateParam, sources: _sources.toList(), userIds: _users.toList());
      if (!mounted) return;
      setState(() {
        _stats = s;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_stats != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(VoidCallback change, {bool reload = true}) {
    setState(() {
      change();
      _page = 1;
    });
    if (reload) _load();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (d != null) _apply(() => _date = d);
  }

  void _openLeads(AllocationUser u, {String? source}) {
    final params = allocationLeadsQuery(u, date: _date, source: source, sources: _sources);
    context.push(Uri(path: '/staff/leads', queryParameters: params).toString());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final stats = _stats;
    if (stats == null) {
      if (_loading) return const LoadingView();
      return MessageView.error(_error ?? 'Error', onRetry: _load);
    }
    final c = context.panel;
    final label = _date == null ? 'All Time' : DateFormat('dd MMM yyyy').format(_date!);
    final q = _query.trim().toLowerCase();
    final users = stats.users
        .where(
          (u) =>
              q.isEmpty ||
              str(u.raw, const ['userName']).toLowerCase().contains(q) ||
              u.email.toLowerCase().contains(q),
        )
        .toList();
    final growth = AllocationGrowth.of(stats, hasDate: _date != null);
    final growthColor = growth.isUp ? c.success : (growth.isDown ? c.danger : c.textMuted);
    final slices = [
      for (final e in {
        'indiamart': stats.indiamartCount,
        'website': stats.websiteCount,
        'manual': stats.manualCount,
      }.entries)
        if (e.value > 0) BarDatum(_allocSources[e.key]!, e.value, _allocColors[e.key]!),
    ];
    final start = (_page.clamp(1, PagerBar.pages(users.length, _pageSize)) - 1) * _pageSize;
    final pageUsers = PagerBar.slice(users, _page, _pageSize);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const PageSubtitle(_pageSubtitle),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
            child: PanelSearchField(
              key: ValueKey(_searchEpoch),
              hint: 'Search staff name or email…',
              onChanged: (v) => _apply(() => _query = v, reload: false),
            ),
          ),
          FilterChipRow(
            canReset: true,
            onReset: () => _apply(() {
              _date = DateTime.now();
              _sources = {};
              _users = {};
              _query = '';
              _searchEpoch++;
            }),
            chips: [
              DropdownFilterChip(
                label: filterLabel('All Sources', _sources.map((s) => _allocSources[s] ?? s)),
                active: _sources.isNotEmpty,
                onTap: () async {
                  final v = await pickFilter(
                    context,
                    title: 'Sources',
                    options: _allocSources.keys.toList(),
                    selected: _sources,
                    labelOf: (s) => _allocSources[s] ?? s,
                  );
                  if (v != null) _apply(() => _sources = v);
                },
              ),
              DropdownFilterChip(
                label: filterLabel(
                  'All Assigned Users',
                  widget.staff.where((s) => _users.contains(s.id)).map((s) => s.name),
                ),
                active: _users.isNotEmpty,
                onTap: () async {
                  final picked = await pickMany<StaffOption>(
                    context,
                    title: 'Assigned Users',
                    options: widget.staff,
                    selected: widget.staff.where((s) => _users.contains(s.id)).toList(),
                    labelOf: (s) => s.name,
                    subtitleOf: (s) => s.email,
                  );
                  if (picked != null) _apply(() => _users = {for (final s in picked) s.id});
                },
              ),
              DropdownFilterChip(label: _date == null ? 'All Dates' : label, active: _date != null, onTap: _pickDate),
              ChoiceChip(
                label: const Text('Today'),
                selected: _isToday,
                selectedColor: c.actionSoft,
                onSelected: (_) => _apply(() => _date = DateTime.now()),
              ),
              ChoiceChip(
                label: const Text('All'),
                selected: _date == null,
                selectedColor: c.actionSoft,
                onSelected: (_) => _apply(() => _date = null),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: KpiGrid(
              tiles: [
                CrmKpiCard(
                  title: 'Total Allocated',
                  value: Fmt.number(stats.totalAllocated),
                  subtext: 'For $label',
                  icon: Icons.groups_outlined,
                  color: const Color(0xFF7C3AED),
                ),
                CrmKpiCard(
                  title: 'Indiamart Leads',
                  value: Fmt.number(stats.indiamartCount),
                  subtext: 'Indiamart ($label)',
                  icon: Icons.storefront_outlined,
                  color: CrmMeta.sourceColor('indiamart'),
                ),
                CrmKpiCard(
                  title: 'Website Leads',
                  value: Fmt.number(stats.websiteCount),
                  subtext: 'Website ($label)',
                  icon: Icons.language_rounded,
                  color: const Color(0xFF0891B2),
                ),
                CrmKpiCard(
                  title: 'Manual Leads',
                  value: Fmt.number(stats.manualCount),
                  subtext: 'Manual ($label)',
                  icon: Icons.person_add_alt_outlined,
                  color: const Color(0xFF2563EB),
                ),
                CrmKpiCard(
                  title: 'Yesterday Assigned',
                  value: Fmt.number(stats.yesterdayCount),
                  subtext: DateFormat('dd MMM yyyy').format(DateTime.now().subtract(const Duration(days: 1))),
                  icon: Icons.calendar_month_outlined,
                  color: c.success,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PanelSectionTitle(
                  'Leads Allocated Per User ($label)',
                  trailing: Pill('${growth.text} ${growth.label}', color: growthColor, dense: true),
                ),
                PanelCard(
                  child: _AllocationChart(users: users.take(12).toList(), empty: 'No allocated leads found for $label'),
                ),
                PanelSectionTitle('Source Breakdown ($label)'),
                PanelCard(
                  child: slices.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'No source data for selected filters',
                            style: AppFonts.panel(size: 13, color: c.textMuted),
                          ),
                        )
                      : DonutChart(data: slices),
                ),
                PanelSectionTitle(
                  'Individual User Lead Allocation',
                  trailing: MiniTag(
                    '${users.length} ${users.length == 1 ? 'user' : 'users'}',
                    color: const Color(0xFF0891B2),
                  ),
                ),
                const SizedBox(height: 8),
                if (users.isEmpty)
                  CrmEmptyCard('No allocated leads found for $label', icon: Icons.groups_outlined)
                else ...[
                  for (var i = 0; i < pageUsers.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _AllocationUserCard(
                        index: start + i + 1,
                        user: pageUsers[i],
                        onOpen: ({String? source}) => _openLeads(pageUsers[i], source: source),
                      ),
                    ),
                  PagerBar(
                    total: users.length,
                    page: _page,
                    pageSize: _pageSize,
                    sizes: const [10, 20, 50],
                    noun: 'users',
                    onPage: (p) => setState(() => _page = p),
                    onPageSize: (s) => setState(() {
                      _pageSize = s;
                      _page = 1;
                    }),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Leads Allocated Per User": the web's column chart (#ea580c), each column
/// named by the first two words of the user (slanted when crowded), its count
/// on top, whole-number counts up the side, and a tooltip with the full name
/// over "N Allocated Leads".
class _AllocationChart extends StatelessWidget {
  const _AllocationChart({required this.users, required this.empty});
  final List<AllocationUser> users;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (users.isEmpty || users.every((u) => u.total <= 0)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(empty, style: AppFonts.panel(size: 13, color: c.textMuted)),
      );
    }
    final color = _allocColors['indiamart']!;
    return CartesianChart(
      height: 260,
      labels: [for (final u in users) allocationBarName(u)],
      series: [
        ChartSeries('Allocated Leads', [for (final u in users) u.total], color),
      ],
      showValues: true,
      // Crowded names slant so every column keeps its label.
      labelAngle: -35,
      tooltipTitle: (i) => str(users[i].raw, const ['userName'], allocationBarName(users[i])),
      tooltipRows: (i) => [ChartTipRow(Fmt.number(users[i].total), name: 'Allocated Leads', color: color)],
    );
  }
}

class _AllocationUserCard extends StatelessWidget {
  const _AllocationUserCard({required this.index, required this.user, required this.onOpen});
  final int index;
  final AllocationUser user;
  final void Function({String? source}) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final name = str(user.raw, const ['userName']);
    Widget count(String text, Color color, {VoidCallback? onTap}) {
      final side = BorderSide(color: color.withValues(alpha: 0.4));
      final bg = color.withValues(alpha: 0.1);
      final label = Text(text, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: color));
      return onTap == null
          ? Chip(visualDensity: VisualDensity.compact, side: side, backgroundColor: bg, label: label)
          : ActionChip(
              visualDensity: VisualDensity.compact,
              side: side,
              backgroundColor: bg,
              label: label,
              onPressed: onTap,
            );
    }
    return PanelCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('$index', style: AppFonts.panel(size: 12, color: c.textSubtle)),
              const SizedBox(width: 8),
              _RuleAvatar(name, size: 30),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (user.email.isNotEmpty)
                      Text(
                        user.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                  ],
                ),
              ),
              Pill('${user.total}', color: const Color(0xFF7C3AED), dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              count('Indiamart ${user.indiamart}', _allocColors['indiamart']!, onTap: () => onOpen(source: 'indiamart')),
              count('Website ${user.website}', _allocColors['website']!, onTap: () => onOpen(source: 'website')),
              count('Manual ${user.manual}', _allocColors['manual']!),
            ],
          ),
        ],
      ),
    );
  }
}
