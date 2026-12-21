import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';

// Activities — live web components z$e (erp/crm-sales/activities: tasks of
// leads, customers and companies) and i0 (the lead / customer scoped
// "Activities & Task Reminders" tab of Lead History and Customers), with the
// shared task modal B0 ([TaskFormScreen]) and i0's reminder modal. Tasks are
// reminders stored on leads / customers / companies; "logs" are lead /
// customer follow-ups.

const _tabs = ['all', 'overdue', 'upcoming', 'completed'];

String _tabLabel(String t) => switch (t) {
  'overdue' => 'Overdue',
  'upcoming' => 'Upcoming',
  'completed' => 'Completed',
  _ => 'All Activities',
};

// ─── Web list logic (pure) ───────────────────────────────────────────────────

/// What z$e's "All Targets" filter compares: company (companyRecord /
/// lead.isCompany), customer (customerRecord only), else lead.
String activityFilterTarget(CrmActivity a) {
  if (boolOr(a.raw, const ['companyRecord']) || boolOr(a.target, const ['isCompany'])) return 'company';
  if (boolOr(a.raw, const ['customerRecord'])) return 'customer';
  return 'lead';
}

/// The search of z$e, or of i0 when [scoped]: each field is matched on its
/// own (i0 reads only `leadId` and `notes`; z$e `leadId || customerId` and
/// `notes || description`).
bool activityMatchesSearch(CrmActivity a, String query, {bool scoped = false}) {
  final t = query.toLowerCase().trim();
  if (t.isEmpty) return true;
  final lead = a.target;
  final fields = [
    str(lead, const ['customerName']),
    scoped ? str(lead, const ['leadId']) : str(lead, const ['leadId', 'customerId']),
    str(lead, const ['mobile']),
    str(a.raw, const ['title']),
    scoped ? str(a.raw, const ['notes']) : str(a.raw, const ['notes', 'description']),
    str(lead, const ['assignedTo']),
    str(lead, const ['district']),
  ];
  return fields.any((f) => f.toLowerCase().contains(t));
}

/// Search + filters of both web views (before the tab). For i0 the single
/// selects are passed as one-value sets; i0 has no target filter.
List<CrmActivity> filterActivities(
  Iterable<CrmActivity> items, {
  String query = '',
  Set<String> targets = const {},
  Set<String> types = const {},
  Set<String> priorities = const {},
  Set<String> staff = const {},
  bool scoped = false,
}) => items.where((a) {
  if (targets.isNotEmpty && !targets.contains(activityFilterTarget(a))) return false;
  if (types.isNotEmpty && !types.contains(a.activityType)) return false;
  if (priorities.isNotEmpty && !priorities.contains(a.priority)) return false;
  if (staff.isNotEmpty &&
      !staff.contains(str(a.target, const ['assignedTo'])) &&
      !staff.contains(str(a.raw, const ['createdByName']))) {
    return false;
  }
  return activityMatchesSearch(a, query, scoped: scoped);
}).toList();

/// z$e's order: overdue, upcoming, completed, then anything else; inside a
/// group by `dueDateTime || createdAt` (completed newest first). Stable.
List<CrmActivity> sortActivities(Iterable<CrmActivity> items) {
  int rank(CrmActivity a) => switch (str(a.raw, const ['category'])) {
    'overdue' => 0,
    'upcoming' => 1,
    'completed' => 2,
    _ => 3,
  };
  int time(CrmActivity a) => dateOrNull(a.raw, const ['dueDateTime', 'createdAt'])?.millisecondsSinceEpoch ?? 0;
  final list = items.toList();
  final order = {for (var i = 0; i < list.length; i++) list[i]: i};
  list.sort((a, b) {
    final r = rank(a) - rank(b);
    if (r != 0) return r;
    final ta = time(a);
    final tb = time(b);
    final c = str(a.raw, const ['category']) == 'completed' ? tb.compareTo(ta) : ta.compareTo(tb);
    return c != 0 ? c : order[a]!.compareTo(order[b]!);
  });
  return list;
}

/// "All Staff" options: assignees (not "Unassigned") and creators (not
/// "Staff") in first-seen order.
List<String> activityStaffOptions(Iterable<CrmActivity> items) {
  final out = <String>{};
  for (final a in items) {
    final assigned = str(a.target, const ['assignedTo']);
    if (assigned.isNotEmpty && assigned != 'Unassigned') out.add(assigned);
    final by = str(a.raw, const ['createdByName']);
    if (by.isNotEmpty && by != 'Staff') out.add(by);
  }
  return out.toList();
}

/// dayjs `fromNow(true)` in English: "a few seconds", "5 minutes", "an hour",
/// "3 days", "2 months", "a year"…
String dayjsRelative(DateTime when, {DateTime? now}) {
  final secs = when.difference(now ?? DateTime.now()).inMilliseconds.abs() / 1000;
  final s = secs.round();
  if (s <= 44) return 'a few seconds';
  if (s <= 89) return 'a minute';
  final minutes = (secs / 60).round();
  if (minutes <= 44) return minutes <= 1 ? 'a minute' : '$minutes minutes';
  if (minutes <= 89) return 'an hour';
  final hours = (secs / 3600).round();
  if (hours <= 21) return hours <= 1 ? 'an hour' : '$hours hours';
  if (hours <= 35) return 'a day';
  final days = (secs / 86400).round();
  if (days <= 25) return days <= 1 ? 'a day' : '$days days';
  if (days <= 45) return 'a month';
  final months = (secs / 86400 / 30.4375).round();
  if (months <= 10) return months <= 1 ? 'a month' : '$months months';
  if (months <= 17) return 'a year';
  final years = (secs / 86400 / 365.25).round();
  return years <= 1 ? 'a year' : '$years years';
}

/// The due tag of both web tables: none without a valid date, else
/// "Completed" / "Overdue by …" / "In …" by the activity's category.
String? activityDueTag(CrmActivity a, {DateTime? now}) {
  final due = a.due;
  if (due == null) return null;
  if (a.status == 'Completed') return 'Completed';
  final span = dayjsRelative(due, now: now);
  return a.category == 'overdue' ? 'Overdue by $span' : 'In $span';
}

// ─── Screen ───────────────────────────────────────────────────────────────────

class ActivitiesScreen extends StatefulWidget {
  const ActivitiesScreen({super.key, this.scope, this.embedded = false});

  /// `lead` / `customer`: the i0 view (GET /leads/activities?scope=…); null:
  /// the z$e page (GET /leads/activities + GET /companies/activities).
  final String? scope;

  /// Shown inside another page (Lead History's "Lead Activities" tab) without its own app bar.
  final bool embedded;

  @override
  State<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends State<ActivitiesScreen> {
  List<CrmActivity>? _items;
  Object? _error;
  bool _loading = true;
  String _tab = 'all';
  String _query = '';
  int _searchEpoch = 0;

  // z$e multi-selects.
  Set<String> _targets = {};
  Set<String> _types = {};
  Set<String> _priorities = {};
  Set<String> _staff = {};

  // i0 single selects ('all' = no filter).
  String _type = 'all';
  String _priority = 'all';
  String _staffOne = 'all';

  final Set<String> _busy = {};
  int _page = 1;
  int _pageSize = 10;

  bool get _scoped => widget.scope != null;
  String get _noun => widget.scope == 'customer' ? 'Customer' : 'Lead';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await CrmCoreRepository.of(context).activities(scope: widget.scope, withCompanies: !_scoped);
      if (!mounted) return;
      setState(() {
        // z$e sorts the merged lists; i0 keeps the server order.
        _items = _scoped ? res.items : sortActivities(res.items);
        _error = null;
      });
      if (res.companyError != null) {
        showSnack(context, 'Could not load company tasks. Check company viewing permissions and try refreshing.');
      }
    } catch (e) {
      if (!mounted) return;
      if (_items != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Rows after search + filters (before the tab), like the web.
  List<CrmActivity> get _filtered {
    final items = _items ?? const <CrmActivity>[];
    if (!_scoped) {
      return filterActivities(
        items,
        query: _query,
        targets: _targets,
        types: _types,
        priorities: _priorities,
        staff: _staff,
      );
    }
    Set<String> one(String v) => v == 'all' ? const {} : {v};
    return filterActivities(
      items,
      query: _query,
      types: one(_type),
      priorities: one(_priority),
      staff: one(_staffOne),
      scoped: true,
    );
  }

  Future<void> _toggle(CrmActivity a) async {
    final next = a.status == 'Completed' ? 'Pending' : 'Completed';
    final noun = _scoped
        ? (a.isReminder ? 'Reminder' : 'Follow-up')
        : (a.isReminder ? 'Task' : 'Activity');
    final targetName = str(a.target, const ['customerName']).trim();
    final itemTitle = a.title.trim().isNotEmpty ? a.title.trim() : noun;
    final label = targetName.isNotEmpty ? '$itemTitle ($targetName)' : itemTitle;
    final yes = await confirmAction(
      context,
      title: next == 'Completed' ? 'Mark as completed?' : 'Reopen as pending?',
      message: next == 'Completed'
          ? 'Do you want to mark "$label" as completed?'
          : 'Do you want to reopen "$label" as pending?',
      confirmLabel: next == 'Completed' ? 'Complete' : 'Reopen',
    );
    if (!yes || !mounted) return;
    setState(() => _busy.add(a.id));
    final ok = await runAction(
      context,
      () => CrmCoreRepository.of(
        context,
      ).updateTask(a.targetType, a.targetDbId, a.id, {'status': next}, followup: !a.isReminder),
      success: next == 'Completed' ? '$noun marked as completed!' : '$noun reopened as pending.',
    );
    if (mounted) setState(() => _busy.remove(a.id));
    if (ok) await _load();
  }

  Future<void> _delete(CrmActivity a) async {
    final noun = _scoped ? 'reminder' : 'task';
    final yes = await confirmAction(
      context,
      title: 'Delete this $noun?',
      // The web's Popconfirm has only the title.
      message: '',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!yes || !mounted) return;
    final ok = await runAction(
      context,
      () => CrmCoreRepository.of(context).deleteTask(a.targetType, a.targetDbId, a.id),
      success: _scoped ? 'Reminder deleted successfully.' : 'Task deleted successfully.',
    );
    if (ok) await _load();
  }

  Future<void> _openForm({CrmActivity? edit}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _scoped
            ? ReminderFormScreen(scope: widget.scope!, initial: edit)
            : TaskFormScreen(initial: edit),
      ),
    );
    if (saved == true) await _load();
  }

  void _openTarget(CrmActivity a) {
    if (a.targetDbId.isEmpty) return;
    switch (a.targetType) {
      case 'company':
        context.push('/staff/companies/${a.targetDbId}');
      case 'customer':
        context.push('/staff/customers/${a.targetDbId}');
      default:
        context.push('/staff/leads/${a.targetDbId}');
    }
  }

  bool get _hasFilters =>
      _query.trim().isNotEmpty ||
      _targets.isNotEmpty ||
      _types.isNotEmpty ||
      _priorities.isNotEmpty ||
      _staff.isNotEmpty;

  void _setFilter(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  Future<void> _pick(
    String title,
    List<String> options,
    Set<String> current,
    String Function(String) label,
    void Function(Set<String>) apply,
  ) async {
    final v = await pickFilter(context, title: title, options: options, selected: current, labelOf: label);
    if (v != null) _setFilter(() => apply(v));
  }

  Future<void> _pickSingle(
    String title,
    List<String> options,
    String current,
    String Function(String) label,
    void Function(String) apply,
  ) async {
    final v = await pickOne<String>(context, title: title, options: options, selected: current, labelOf: label);
    if (v != null) _setFilter(() => apply(v));
  }

  static String _targetLabel(String s) => switch (s) {
    'customer' => 'Customers',
    'company' => 'Companies',
    _ => 'Leads',
  };

  static String _typeLabel(String s) => s == 'reminder' ? 'Tasks' : 'Logs';

  static String _scopedTypeLabel(String s) => switch (s) {
    'reminder' => 'Reminders Only',
    'followup' => 'Follow-ups Only',
    _ => 'All Types',
  };

  static String _scopedPriorityLabel(String s) => s == 'all' ? 'All Priorities' : '$s Priority';

  @override
  Widget build(BuildContext context) {
    final title = _scoped ? '$_noun Activities & Task Reminders' : 'Activities & Tasks';
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              title,
              style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: context.panel.textPrimary),
            ),
          ),
          Expanded(child: _body()),
        ],
      );
    }
    final screen = Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(title)),
flexibleSpace: const AppBarSkyline(),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _body(),
    );
    // Lead / customer scoped views live under those submodules; the page uses Activities.
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: widget.scope == 'lead' ? 'leads' : (widget.scope == 'customer' ? 'customers' : 'activities'),
      title: title,
      child: screen,
    );
  }

  Widget _body() {
    if (_items == null) {
      if (_loading) return const LoadingView();
      return MessageView.error(_error ?? 'Error', onRetry: _load);
    }
    final c = context.panel;
    final all = _items!;
    final rows = _filtered;
    // z$e counts the filtered rows; i0 shows the server counts (all rows).
    final counted = _scoped ? all : rows;
    int count(String cat) => counted.where((a) => a.category == cat).length;
    final counts = {
      'all': counted.length,
      'overdue': count('overdue'),
      'upcoming': count('upcoming'),
      'completed': count('completed'),
    };
    final visible = _tab == 'all' ? rows : rows.where((a) => a.category == _tab).toList();
    final pageRows = PagerBar.slice(visible, _page, _pageSize);

    final kpis = Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      child: KpiGrid(
        tiles: [
          CrmKpiCard(
            title: _scoped ? 'Overdue Reminders' : 'Overdue Tasks',
            value: '${counts['overdue']}',
            subtext: counts['overdue']! > 0 ? 'Requires Immediate Action' : 'All Caught Up',
            icon: Icons.warning_amber_rounded,
            color: c.danger,
            onTap: () => _setFilter(() => _tab = 'overdue'),
          ),
          CrmKpiCard(
            title: _scoped ? 'Upcoming Reminders' : 'Upcoming Tasks',
            value: '${counts['upcoming']}',
            subtext: 'Scheduled For Future',
            icon: Icons.schedule_rounded,
            color: const Color(0xFF2563EB),
            onTap: () => _setFilter(() => _tab = 'upcoming'),
          ),
          CrmKpiCard(
            title: _scoped ? 'Completed Activities' : 'Completed Tasks',
            value: '${counts['completed']}',
            subtext: 'Finished Tasks & Logs',
            icon: Icons.task_alt_rounded,
            color: c.success,
            onTap: () => _setFilter(() => _tab = 'completed'),
          ),
          CrmKpiCard(
            title: 'Total Tracked',
            value: '${counts['all']}',
            subtext: switch (widget.scope) {
              'customer' => 'Across Customers',
              'lead' => 'Across Leads',
              _ => 'Leads & Customers',
            },
            icon: Icons.track_changes_rounded,
            color: const Color(0xFF7C3AED),
            onTap: () => _setFilter(() => _tab = 'all'),
          ),
        ],
      ),
    );
    final tabs = ChipFilterBar(
      options: _tabs,
      selected: _tab,
      labelOf: (t) => '${_tabLabel(t)} (${counts[t]})',
      onSelected: (t) => _setFilter(() => _tab = t),
    );
    final search = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
      child: PanelSearchField(
        key: ValueKey(_searchEpoch),
        hint: _scoped ? 'Search by customer, lead ID, phone, title...' : 'Search by name, ID, phone, task...',
        onChanged: (v) => _setFilter(() => _query = v),
      ),
    );
    final staffOptions = activityStaffOptions(all);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          const SizedBox(height: 10),
          CrmHeaderActions(
            children: [
              CrmHeaderButton(
                label: _scoped ? 'Create Reminder' : 'Create Task',
                icon: Icons.add_rounded,
                primaryColor: _scoped ? c.primary : const Color(0xFF2563EB),
                onPressed: () => _openForm(),
              ),
            ],
          ),
          if (!_scoped) ...[
            // z$e: filter card, then KPIs, then the tabbed table.
            search,
            FilterChipRow(
              canReset: _hasFilters,
              onReset: () => _setFilter(() {
                _query = '';
                _searchEpoch++;
                _targets = {};
                _types = {};
                _priorities = {};
                _staff = {};
              }),
              chips: [
                DropdownFilterChip(
                  label: filterLabel('All Targets', _targets.map(_targetLabel)),
                  active: _targets.isNotEmpty,
                  onTap: () => _pick(
                    'Target',
                    const ['lead', 'customer', 'company'],
                    _targets,
                    _targetLabel,
                    (v) => _targets = v,
                  ),
                ),
                DropdownFilterChip(
                  label: filterLabel('All Types', _types.map(_typeLabel)),
                  active: _types.isNotEmpty,
                  onTap: () => _pick('Type', const ['reminder', 'followup'], _types, _typeLabel, (v) => _types = v),
                ),
                DropdownFilterChip(
                  label: filterLabel('All Priorities', _priorities),
                  active: _priorities.isNotEmpty,
                  onTap: () => _pick(
                    'Priority',
                    const ['High', 'Medium', 'Low'],
                    _priorities,
                    (s) => s,
                    (v) => _priorities = v,
                  ),
                ),
                DropdownFilterChip(
                  label: filterLabel('All Staff', _staff),
                  active: _staff.isNotEmpty,
                  onTap: () => _pick('Staff', staffOptions, _staff, (s) => s, (v) => _staff = v),
                ),
              ],
            ),
            kpis,
            const SizedBox(height: 6),
            tabs,
          ] else ...[
            // i0: KPIs, tabs, then the filter row with "Showing X of Y".
            kpis,
            const SizedBox(height: 6),
            tabs,
            search,
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                children: [
                  DropdownFilterChip(
                    label: _scopedTypeLabel(_type),
                    active: _type != 'all',
                    onTap: () => _pickSingle(
                      'Type',
                      const ['all', 'reminder', 'followup'],
                      _type,
                      _scopedTypeLabel,
                      (v) => _type = v,
                    ),
                  ),
                  DropdownFilterChip(
                    label: _scopedPriorityLabel(_priority),
                    active: _priority != 'all',
                    onTap: () => _pickSingle(
                      'Priority',
                      const ['all', 'High', 'Medium', 'Low'],
                      _priority,
                      _scopedPriorityLabel,
                      (v) => _priority = v,
                    ),
                  ),
                  DropdownFilterChip(
                    label: _staffOne == 'all' ? 'All Staff' : _staffOne,
                    active: _staffOne != 'all',
                    onTap: () => _pickSingle(
                      'Staff',
                      ['all', ...staffOptions],
                      _staffOne,
                      (s) => s == 'all' ? 'All Staff' : s,
                      (v) => _staffOne = v,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Showing '),
                    TextSpan(
                      text: '${visible.length}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const TextSpan(text: ' of '),
                    TextSpan(
                      text: '${all.length}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
            child: Column(
              children: [
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 30),
                    child: MessageView(
                      icon: Icons.event_available_outlined,
                      title: 'No activities found in this section',
                      message: _scoped
                          ? (_tab == 'overdue'
                                ? 'Great job! There are no overdue task reminders.'
                                : 'Reminders and follow-up activities recorded on '
                                      '${widget.scope == 'customer' ? 'customers' : 'leads'} will appear here.')
                          : (_tab == 'overdue'
                                ? 'Great job! There are no overdue tasks.'
                                : 'Tasks and activities recorded for leads, customers, and companies will appear '
                                      'here.'),
                    ),
                  )
                else ...[
                  for (final a in pageRows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ActivityCard(
                        activity: a,
                        scope: widget.scope,
                        busy: _busy.isNotEmpty,
                        onToggle: () => _toggle(a),
                        onEdit: a.isReminder ? () => _openForm(edit: a) : null,
                        onDelete: a.isReminder ? () => _delete(a) : null,
                        onOpen: () => _openTarget(a),
                      ),
                    ),
                  PagerBar(
                    total: visible.length,
                    page: _page,
                    pageSize: _pageSize,
                    sizes: _scoped ? const [10, 20, 50] : const [10, 25, 50, 100],
                    noun: 'activities',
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

/// One activity row of z$e ([scope] null) or i0 as a card.
class ActivityCard extends StatelessWidget {
  const ActivityCard({
    super.key,
    required this.activity,
    this.scope,
    this.onToggle,
    this.onEdit,
    this.onDelete,
    this.onOpen,
    this.busy = false,
  });

  final CrmActivity activity;

  /// `lead` / `customer` for the i0 columns; null for z$e.
  final String? scope;
  final VoidCallback? onToggle;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onOpen;
  final bool busy;

  /// i0 colours the type tag by follow-up channel.
  static Color _typeColor(String type) => switch (type) {
    'Phone Call' => const Color(0xFF2563EB),
    'WhatsApp' => const Color(0xFF16A34A),
    'Meeting' => const Color(0xFFEA580C),
    'Email' => const Color(0xFF0D9488),
    _ => const Color(0xFF7C3AED),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = activity;
    final lead = a.target;
    final scoped = scope != null;
    final completed = a.status == 'Completed';
    final overdue = a.category == 'overdue';
    final isCompany = !scoped && a.targetType == 'company';
    final isCustomer = !isCompany && a.targetType == 'customer';
    final customerRecord = boolOr(a.raw, const ['customerRecord']);

    final typeLabel = scoped ? str(a.raw, const ['type']) : a.type;
    final priority = str(a.raw, const ['priority']);
    final detail = scoped
        ? str(a.raw, const ['notes'])
        : str(a.raw, const ['description', 'notes']);
    final showDetail = detail.isNotEmpty && (!scoped || detail != str(a.raw, const ['title']));
    final name = scoped ? str(lead, const ['customerName']) : str(lead, const ['customerName'], 'Unnamed');
    final code = scoped
        ? (scope == 'customer'
              ? str(lead, const ['customerId', 'leadId'])
              : str(lead, const ['leadId', 'customerId']))
        : (isCompany
              ? str(lead, const ['companyId'])
              : (isCustomer ? str(lead, const ['customerId', 'leadId']) : str(lead, const ['leadId'])));
    final district = str(lead, const ['district']);
    final mobile = str(lead, const ['mobile']);
    final due = a.due;
    final dueLabel = due != null ? Fmt.dateTime(due) : str(a.raw, const ['date'], '—');
    final dueTag = activityDueTag(a);
    final openLabel = scoped
        ? (customerRecord
              ? (scope == 'customer' ? 'Open customer detail' : 'Lead converted — open customer detail')
              : 'Open lead detail')
        : (isCompany ? 'Open company detail' : (isCustomer ? 'Open customer detail' : 'Open lead detail'));
    final noun = scoped ? 'reminder' : 'task';

    return PanelCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(6, 10, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            tooltip: completed ? 'Mark as Pending' : 'Mark as Completed',
            onPressed: busy ? null : onToggle,
            icon: Icon(
              completed ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: completed ? c.success : c.textSubtle,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (typeLabel.isNotEmpty)
                      MiniTag(
                        typeLabel,
                        color: scoped ? _typeColor(typeLabel) : c.info,
                        icon: CrmMeta.activityIcon(typeLabel),
                      ),
                    if (priority.isNotEmpty && priority != 'Medium')
                      MiniTag(
                        priority,
                        color: priority == 'High' ? c.danger : (scoped ? c.info : c.textMuted),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  str(a.raw, const ['title']),
                  style: AppFonts.panel(
                    size: 14.5,
                    weight: FontWeight.w700,
                    color: completed ? c.textMuted : (overdue ? c.danger : c.textPrimary),
                  ).copyWith(decoration: completed ? TextDecoration.lineThrough : null),
                ),
                if (showDetail)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      detail,
                      maxLines: scoped ? 1 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.35),
                    ),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (!scoped) ...[
                      MiniTag(
                        isCompany ? 'Company' : (isCustomer ? 'Customer' : 'Lead'),
                        color: isCompany
                            ? const Color(0xFFEA580C)
                            : (isCustomer ? const Color(0xFF7C3AED) : const Color(0xFF0891B2)),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        [name, code, district].where((s) => s.isNotEmpty).join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                    ),
                    if (scope == 'lead' && customerRecord) ...[
                      const SizedBox(width: 6),
                      MiniTag('Converted', color: c.success),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.event_outlined, size: 13, color: c.textSubtle),
                        const SizedBox(width: 3),
                        Text(dueLabel, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                      ],
                    ),
                    if (dueTag != null)
                      MiniTag(dueTag, color: completed ? c.success : (overdue ? c.danger : c.info)),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.person_outline_rounded, size: 13, color: c.textSubtle),
                        const SizedBox(width: 3),
                        Text(a.assignedTo, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                      ],
                    ),
                    if (mobile.isNotEmpty)
                      InkWell(
                        onTap: () => launchUrl(Uri.parse('tel:$mobile')),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(RpcIcons.call, size: 13, color: c.primary),
                            const SizedBox(width: 3),
                            Text(mobile, style: AppFonts.panel(size: 11.5, color: c.primary)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) => switch (v) {
              'edit' => onEdit?.call(),
              'delete' => onDelete?.call(),
              _ => onOpen?.call(),
            },
            itemBuilder: (_) => [
              if (onEdit != null) PopupMenuItem(value: 'edit', child: Text('Edit $noun')),
              if (onDelete != null) PopupMenuItem(value: 'delete', child: Text('Delete $noun')),
              if (onOpen != null) PopupMenuItem(value: 'open', child: Text(openLabel)),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Create / edit task — the shared web modal B0 (Activities page, lead detail)
// ═══════════════════════════════════════════════════════════════════════════

class TaskTarget {
  const TaskTarget(this.type, this.id, this.name, [this.subtitle = '']);
  final String type;
  final String id;
  final String name;
  final String subtitle;
}

/// Placeholder of B0's Description box.
const taskDescriptionHint =
    'Schedule a follow-up call to discuss:\n- Previous conversation outcomes\n- Next steps\n'
    '- Any questions or concerns';

/// B0's request body. B0 has no Priority field, so `priority` is always
/// "Medium" (also on edit); `status` is the Status select on edit, else
/// "Pending". The date is re-sent only when it changed (to the minute):
/// companies get `date: YYYY-MM-DD` + `dueDateTime`, leads / customers an ISO
/// `date`.
Json taskRequestBody({
  required String title,
  required String taskValidator,
  required String description,
  required String status,
  required String targetType,
  required DateTime due,
  required bool sendDate,
}) {
  final iso = due.toUtc().toIso8601String();
  final isCompany = targetType == 'company';
  return {
    'title': title.trim().isNotEmpty ? title.trim() : (taskValidator.isNotEmpty ? taskValidator : 'Task Reminder'),
    'taskValidator': taskValidator.isNotEmpty ? taskValidator : 'Follow-up Call',
    'description': description.trim(),
    'priority': 'Medium',
    'status': status.isNotEmpty ? status : 'Pending',
    if (sendDate) ...{
      'date': isCompany ? DateTimeFormat.ymd(due) : iso,
      if (isCompany) 'dueDateTime': iso,
    },
  };
}

class TaskFormScreen extends StatefulWidget {
  const TaskFormScreen({
    super.key,
    this.initial,
    this.target,
    this.initialReminder,
    this.allowedTargets = const ['lead', 'customer', 'company'],
  });

  /// Task row from the activities list (edit).
  final CrmActivity? initial;

  /// Fixed target (e.g. creating from a lead's Tasks tab).
  final TaskTarget? target;

  /// Reminder sub-document of [target] (edit from the lead detail).
  final LeadReminder? initialReminder;
  final List<String> allowedTargets;

  @override
  State<TaskFormScreen> createState() => _TaskFormScreenState();
}

class _TaskFormScreenState extends State<TaskFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  late String _validator;
  late String _status;
  DateTime? _due;
  DateTime? _originalDue;
  late String _targetType;
  TaskTarget? _target;
  bool _saving = false;
  String? _error;
  String? _targetError;

  bool get _isEdit => widget.initial != null || widget.initialReminder != null;

  @override
  void initState() {
    super.initState();
    final a = widget.initial;
    final r = widget.initialReminder;
    // B0 pre-fills taskValidator || type || "Follow-up Call", keeping values
    // that are not one of the five templates.
    _validator = a != null
        ? str(a.raw, const ['taskValidator', 'type'], 'Follow-up Call')
        : (r?.taskValidator.isNotEmpty == true ? r!.taskValidator : 'Follow-up Call');
    if (!_isEdit) _validator = 'Follow-up Call';
    _title.text = a != null ? str(a.raw, const ['title', 'taskName']) : (r?.title ?? 'Follow-up Call');
    _description.text = a != null
        ? str(a.raw, const ['description', 'notes'])
        : (r?.description ?? CrmMeta.template('Follow-up Call')!.description);
    _status = a?.status ?? r?.status ?? 'Pending';
    if (_status != 'Pending' && _status != 'Completed') _status = 'Pending';
    _due = a?.due ?? r?.due ?? DateTime.now().add(const Duration(hours: 1));
    _originalDue = _isEdit ? (a?.due ?? r?.due) : null;
    if (a != null) {
      _targetType = a.targetType;
      _target = TaskTarget(a.targetType, a.targetDbId, a.targetName);
    } else if (widget.target != null) {
      _targetType = widget.target!.type;
      _target = widget.target;
    } else {
      _targetType = widget.allowedTargets.first;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  void _applyTemplate(String v) {
    final defaults = CrmMeta.taskTemplates;
    setState(() {
      final t = CrmMeta.template(v);
      if (t != null) {
        if (_title.text.trim().isEmpty || defaults.any((d) => d.name == _title.text)) {
          _title.text = t.name;
        }
        if (_description.text.trim().isEmpty || defaults.any((d) => d.description == _description.text)) {
          _description.text = t.description;
        }
      }
      _validator = v;
    });
  }

  /// B0's target options: GET /leads, GET /customers, GET /companies?limit=100.
  Future<List<TaskTarget>> _loadTargets(String type) async {
    final repo = CrmCoreRepository.of(context);
    switch (type) {
      case 'customer':
        return [
          for (final j in await repo.customers())
            TaskTarget(
              'customer',
              str(j, const ['_id', 'id']),
              str(j, const ['customerName', 'name'], 'Unnamed Customer'),
            ),
        ];
      case 'company':
        return [
          for (final j in await repo.companies())
            TaskTarget('company', str(j, const ['_id', 'id']), str(j, const ['name'], 'Unnamed Company')),
        ];
      default:
        return [
          for (final l in await repo.leads())
            TaskTarget('lead', l.id, str(l.raw, const ['customerName', 'name'], 'Unnamed Lead')),
        ];
    }
  }

  Future<void> _chooseTarget() async {
    List<TaskTarget> options;
    try {
      options = await _loadTargets(_targetType);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
      return;
    }
    if (!mounted) return;
    final picked = await pickOne<TaskTarget>(
      context,
      title: switch (_targetType) {
        'company' => 'Search company by name or ID...',
        'customer' => 'Search customer by name or phone...',
        _ => 'Search lead by name or mobile...',
      },
      options: options.where((t) => t.id.isNotEmpty).toList(),
      labelOf: (t) => t.name,
    );
    if (picked != null) {
      setState(() {
        _target = picked;
        _targetError = null;
      });
    }
  }

  Future<void> _save() async {
    final valid = _formKey.currentState!.validate();
    if (_target == null) setState(() => _targetError = 'Please select a $_targetType');
    if (!valid || _target == null) return;
    final due = _due!;
    // Like the web, an edit only re-sends the date when it changed (to the minute).
    final dateChanged =
        _originalDue == null || DateTimeFormat.ymdHm(_originalDue!) != DateTimeFormat.ymdHm(due);
    // The web's picker disables past days / times.
    if (dateChanged && due.isBefore(DateTime.now().subtract(const Duration(minutes: 1)))) {
      setState(() => _error = 'Due date and time cannot be in the past.');
      return;
    }
    final body = taskRequestBody(
      title: _title.text,
      taskValidator: _validator,
      description: _description.text,
      status: _isEdit ? _status : 'Pending',
      targetType: _target!.type,
      due: due,
      sendDate: !_isEdit || dateChanged,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = CrmCoreRepository.of(context);
      final taskId = widget.initial?.id ?? widget.initialReminder?.id;
      if (_isEdit && taskId != null) {
        await repo.updateTask(_target!.type, _target!.id, taskId, body);
      } else {
        await repo.createTask(_target!.type, _target!.id, body);
      }
      if (!mounted) return;
      showSnack(context, _isEdit ? 'Task updated successfully!' : 'Task created successfully!');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Failed to save task');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lockTarget = _isEdit || widget.target != null;
    final validators = [
      for (final t in CrmMeta.taskTemplates) t.name,
      if (CrmMeta.template(_validator) == null) _validator,
    ];
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_isEdit ? 'Edit Task' : 'Create New Task')),
        flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _isEdit ? 'Update Task' : 'Create Task',
        loading: _saving,
        onPressed: _save,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (_error != null) CrmErrorBanner(_error!),
            FormSection(
              title: 'Task',
              icon: Icons.task_alt_rounded,
              children: [
                PanelDropdown<String>(
                  label: 'Task Validator',
                  required: true,
                  value: _validator,
                  items: validators,
                  onChanged: (v) => v == null ? null : _applyTemplate(v),
                ),
                PanelTextField(
                  controller: _title,
                  label: 'Task Name',
                  hint: 'e.g. Follow-up Call',
                  required: true,
                ),
                PanelDateField(
                  label: 'Due Date',
                  value: _due,
                  withTime: true,
                  required: true,
                  clearable: false,
                  firstDate: _isEdit ? DateTime(2020) : DateTime.now(),
                  onChanged: (v) => setState(() => _due = v ?? _due),
                ),
                if (_isEdit)
                  PanelDropdown<String>(
                    label: 'Status',
                    value: _status,
                    items: const ['Pending', 'Completed'],
                    onChanged: (v) => setState(() => _status = v ?? _status),
                  ),
              ],
            ),
            FormSection(
              title: 'Target Type',
              icon: Icons.link_rounded,
              children: [
                if (!lockTarget && widget.allowedTargets.length > 1)
                  SegmentedButton<String>(
                    segments: [
                      for (final t in widget.allowedTargets)
                        ButtonSegment(value: t, label: Text(Fmt.label(t))),
                    ],
                    selected: {_targetType},
                    onSelectionChanged: (s) => setState(() {
                      _targetType = s.first;
                      _target = null;
                    }),
                  ),
                PickerField(
                  label: '${Fmt.label(_targetType)} Name',
                  required: true,
                  icon: Icons.person_search_outlined,
                  text: _target == null ? '' : _target!.name,
                  enabled: !lockTarget,
                  errorText: _targetError,
                  onTap: _chooseTarget,
                ),
              ],
            ),
            FormSection(
              title: 'Description',
              icon: Icons.notes_rounded,
              children: [
                PanelTextField(
                  controller: _description,
                  label: 'Description',
                  hint: taskDescriptionHint,
                  maxLines: 5,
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
// Create / edit task reminder — i0's modal (lead / customer scoped views)
// ═══════════════════════════════════════════════════════════════════════════

/// i0's reminder body: `{title, date (ISO), priority, status}`.
Json reminderRequestBody({
  required String title,
  required DateTime date,
  required String priority,
  required String status,
}) => {
  'title': title.trim(),
  'date': date.toUtc().toIso8601String(),
  'priority': priority.isNotEmpty ? priority : 'Medium',
  'status': status.isNotEmpty ? status : 'Pending',
};

class ReminderFormScreen extends StatefulWidget {
  const ReminderFormScreen({super.key, required this.scope, this.initial});

  /// `lead` / `customer`.
  final String scope;

  /// The reminder row being edited.
  final CrmActivity? initial;

  @override
  State<ReminderFormScreen> createState() => _ReminderFormScreenState();
}

class _ReminderFormScreenState extends State<ReminderFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  DateTime? _date;
  String _priority = 'Medium';
  String _status = 'Pending';
  TaskTarget? _target;
  bool _saving = false;
  String? _error;
  String? _targetError;

  bool get _isEdit => widget.initial != null;
  bool get _customer => widget.scope == 'customer';
  String get _noun => _customer ? 'Customer' : 'Lead';

  @override
  void initState() {
    super.initState();
    final a = widget.initial;
    _title.text = a == null ? '' : str(a.raw, const ['title']);
    _date = a?.due ?? DateTime.now().add(const Duration(hours: 1));
    if (a != null) {
      _priority = str(a.raw, const ['priority'], 'Medium');
      _status = str(a.raw, const ['status'], 'Pending');
    }
    if (!const ['High', 'Medium', 'Low'].contains(_priority)) _priority = 'Medium';
    if (_status != 'Pending' && _status != 'Completed') _status = 'Pending';
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// i0's options: customers "name (customerId || mobile)", leads
  /// "customerName (leadId || mobile)".
  Future<void> _chooseTarget() async {
    final repo = CrmCoreRepository.of(context);
    List<TaskTarget> options;
    try {
      options = _customer
          ? [
              for (final j in await repo.customers())
                TaskTarget(
                  'customer',
                  str(j, const ['_id', 'id']),
                  '${str(j, const ['name', 'customerName'], 'Customer')} '
                      '(${str(j, const ['customerId', 'mobile'])})',
                ),
            ]
          : [
              for (final l in await repo.leads())
                TaskTarget(
                  'lead',
                  l.id,
                  '${str(l.raw, const ['customerName'])} (${str(l.raw, const ['leadId', 'mobile'])})',
                ),
            ];
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
      return;
    }
    if (!mounted) return;
    final picked = await pickOne<TaskTarget>(
      context,
      title: 'Search ${_noun.toLowerCase()} by name, ID or mobile...',
      options: options.where((t) => t.id.isNotEmpty).toList(),
      labelOf: (t) => t.name,
    );
    if (picked != null) {
      setState(() {
        _target = picked;
        _targetError = null;
      });
    }
  }

  Future<void> _save() async {
    final valid = _formKey.currentState!.validate();
    if (!_isEdit && _target == null) setState(() => _targetError = 'Please select a ${_noun.toLowerCase()}');
    if (!valid || (!_isEdit && _target == null)) return;
    final a = widget.initial;
    // Edit: the row's own record (converted leads keep customer reminders).
    final type = a != null ? (boolOr(a.raw, const ['customerRecord']) ? 'customer' : 'lead') : widget.scope;
    final id = a != null
        ? (type == 'customer' ? str(a.target, const ['customerDbId']) : str(a.target, const ['leadDbId']))
        : _target!.id;
    if (id.isEmpty) {
      setState(() => _error = 'Please select a ${_noun.toLowerCase()}');
      return;
    }
    final body = reminderRequestBody(
      title: _title.text,
      date: _date ?? DateTime.now(),
      priority: _priority,
      status: _status,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = CrmCoreRepository.of(context);
      if (a != null) {
        await repo.updateTask(type, id, a.id, body);
      } else {
        await repo.createTask(type, id, body);
      }
      if (!mounted) return;
      showSnack(context, _isEdit ? 'Reminder updated successfully!' : 'Reminder created successfully!');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Failed to save reminder.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_isEdit ? 'Edit Task Reminder' : 'Create Task Reminder')),
        flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _isEdit ? 'Update Reminder' : 'Create Reminder',
        loading: _saving,
        onPressed: _save,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (_error != null) CrmErrorBanner(_error!),
            FormSection(
              title: 'Reminder',
              icon: Icons.notifications_active_outlined,
              children: [
                if (!_isEdit)
                  PickerField(
                    label: 'Select $_noun',
                    required: true,
                    icon: Icons.person_search_outlined,
                    text: _target?.name ?? '',
                    errorText: _targetError,
                    onTap: _chooseTarget,
                  ),
                PanelTextField(
                  controller: _title,
                  label: 'Reminder Title / Action Item',
                  hint: 'e.g. Call client for cement quote discussion',
                  required: true,
                ),
                PanelDateField(
                  label: 'Scheduled Date & Time',
                  value: _date,
                  withTime: true,
                  required: true,
                  clearable: false,
                  firstDate: DateTime(2020),
                  onChanged: (v) => setState(() => _date = v ?? _date),
                ),
                PanelDropdown<String>(
                  label: 'Priority',
                  value: _priority,
                  items: const ['High', 'Medium', 'Low'],
                  itemLabel: (p) => p == 'High' ? 'High Priority' : p,
                  onChanged: (v) => setState(() => _priority = v ?? _priority),
                ),
                PanelDropdown<String>(
                  label: 'Status',
                  value: _status,
                  items: const ['Pending', 'Completed'],
                  onChanged: (v) => setState(() => _status = v ?? _status),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Date helpers for request bodies.
class DateTimeFormat {
  DateTimeFormat._();
  static String two(int n) => n.toString().padLeft(2, '0');
  static String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
  static String ymdHm(DateTime d) => '${ymd(d)} ${two(d.hour)}:${two(d.minute)}';
}
