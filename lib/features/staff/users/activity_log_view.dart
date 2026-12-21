import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'users_export.dart';
import 'users_models.dart';
import 'users_repository.dart';
import 'users_widgets.dart';

/// Activity log list — the web's `W$`:
///  * without [userId]: every staff member's activity (Activity Logs tab);
///    each row's user opens that user's log;
///  * with [userId]: one staff member's activity (Staff Activity Log).
///
/// Server-side search (debounced), multi-select action / module / status
/// filters, a date range with presets, paging (20 a page, 10 when [compact])
/// and a 30 s refresh, like the web.
class ActivityLogView extends StatefulWidget {
  const ActivityLogView({
    super.key,
    this.userId,
    this.onUserTap,
    this.compact = false,
    this.showStats = true,
    this.showToolbarActions = true,
    this.header,
  });

  final String? userId;

  /// Opens the activity of the row's user (`onUserClick`).
  final void Function(ActivityLog log)? onUserTap;

  /// Smaller pages and no Device line (the user drawer).
  final bool compact;
  final bool showStats;

  /// Export + Refresh next to the filters (off when the page header has them).
  final bool showToolbarActions;

  /// Widget shown above the filters, inside the scroll view.
  final Widget? header;

  @override
  State<ActivityLogView> createState() => ActivityLogViewState();
}

/// Filters of the activity list.
class ActivityFilters {
  const ActivityFilters({
    this.actions = const {},
    this.modules = const {},
    this.statuses = const {},
    this.range,
    this.rangeLabel,
  });

  final Set<String> actions;
  final Set<String> modules;
  final Set<String> statuses;
  final DateTimeRange? range;
  final String? rangeLabel;

  int get count => actions.length + modules.length + statuses.length + (range == null ? 0 : 1);
}

/// `fXe`: the date-range presets of the activity filters.
List<(String, DateTimeRange)> activityRangePresets([DateTime? now]) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final yesterday = today.subtract(const Duration(days: 1));
  return [
    ('Today', DateTimeRange(start: today, end: today)),
    ('Yesterday', DateTimeRange(start: yesterday, end: yesterday)),
    ('Last 7 Days', DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today)),
    ('Last 30 Days', DateTimeRange(start: today.subtract(const Duration(days: 29)), end: today)),
    ('This Month', DateTimeRange(start: DateTime(today.year, today.month), end: today)),
  ];
}

/// `H$`: columns of the activity export.
final List<ExportColumn<ActivityLog>> activityExportColumns = [
  ('Date & Time', (l) => l.createdAt == null ? '' : DateFormat('dd MMM yyyy, hh:mm a').format(l.createdAt!.toLocal())),
  ('User', (l) => l.userName),
  ('Email', (l) => l.userEmail),
  ('Role', (l) => l.userRole),
  ('Designation', (l) => l.designation),
  ('Action', (l) => ActivityActions.label(l.action)),
  ('Module', (l) => l.module),
  ('Description', (l) => l.description),
  ('Record', (l) => l.entityName),
  ('Status', (l) => l.success ? 'Success' : 'Failed'),
  ('Device', (l) => l.device),
];

class ActivityLogViewState extends State<ActivityLogView> {
  late final UsersRepository _repo = UsersRepository.of(context);
  ActivityPage? _data;
  String _search = '';
  ActivityFilters _filters = const ActivityFilters();
  int _page = 1;
  late int _pageSize = widget.compact ? 10 : 20;
  bool _loading = false;
  bool _exporting = false;
  Object? _error;
  int _generation = 0;
  Timer? _poll;

  bool get _filtered => _search.trim().isNotEmpty || _filters.count > 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => refresh(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<ActivityPage> _fetch({required int page, required int limit}) => _repo.activityLogs(
    userId: widget.userId,
    page: page,
    limit: limit,
    search: _search.trim().isEmpty ? null : _search.trim(),
    actions: _filters.actions.toList(),
    modules: _filters.modules.toList(),
    statuses: _filters.statuses.toList(),
    from: _filters.range?.start,
    to: _filters.range?.end,
  );

  /// Reloads the current page (`refetch`).
  Future<void> refresh({bool quiet = false}) async {
    if (!mounted) return;
    final gen = ++_generation;
    if (!quiet) setState(() => _loading = true);
    try {
      final res = await _fetch(page: _page, limit: _pageSize);
      if (!mounted || gen != _generation) return;
      setState(() {
        _data = res;
        _error = null;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      if (!quiet) setState(() => _error = e);
    } finally {
      if (mounted && gen == _generation) setState(() => _loading = false);
    }
  }

  void _restart() {
    _page = 1;
    refresh();
  }

  /// Exports up to 1000 rows with the current filters (`exportLogs`).
  Future<void> exportLogs(bool csv) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final logs = (await _fetch(page: 1, limit: 1000)).logs;
      if (!mounted) return;
      if (logs.isEmpty) {
        showSnack(context, 'No activity to export');
        return;
      }
      final who = widget.userId != null && widget.userId!.isNotEmpty
          ? (logs.first.userName.isEmpty ? 'User' : logs.first.userName).replaceAll(RegExp(r'\s+'), '_')
          : 'All_Staff';
      final saved = await saveTableExport(
        csv: csv,
        fileBase: 'RPC_Activity_Logs_${who}_${exportStamp()}',
        columns: activityExportColumns,
        rows: logs,
      );
      if (saved && mounted) showSnack(context, 'Exported ${logs.length} activity record(s)');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _openFilters() async {
    final data = _data;
    final result = await showPanelSheet<ActivityFilters>(
      context,
      title: 'Filter activity',
      builder: (_) => _ActivityFilterSheet(
        initial: _filters,
        modules: data?.modules ?? const [],
        actions: (data?.actions.isNotEmpty ?? false) ? data!.actions : ActivityActions.all,
      ),
    );
    if (result == null) return;
    setState(() => _filters = result);
    _restart();
  }

  void _reset() {
    setState(() {
      _filters = const ActivityFilters();
      _search = '';
    });
    _restart();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final data = _data;
    final logs = data?.logs ?? const <ActivityLog>[];
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
        children: [
          ?widget.header,
          if (widget.showStats && data != null) ...[ActivityStatsGrid(stats: data), const SizedBox(height: 10)],
          Row(
            children: [
              Expanded(
                child: PanelSearchField(
                  key: ValueKey('activity-search-${_search.isEmpty}'),
                  hint: 'Search activity, user, record, module...',
                  debounce: const Duration(milliseconds: 400),
                  onChanged: (v) {
                    _search = v;
                    _restart();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Badge(
                isLabelVisible: _filters.count > 0,
                label: Text('${_filters.count}'),
                backgroundColor: c.action,
                child: IconButton.filledTonal(
                  tooltip: 'Filters',
                  onPressed: _openFilters,
                  icon: const Icon(Icons.tune_rounded),
                ),
              ),
              if (widget.showToolbarActions) ...[
                ExportMenuButton(enabled: !_exporting, onExport: exportLogs),
              ],
            ],
          ),
          if (_filtered)
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  if (_filters.rangeLabel != null) _chip(_filters.rangeLabel!),
                  for (final a in _filters.actions) _chip(ActivityActions.label(a)),
                  for (final m in _filters.modules) _chip(m),
                  for (final s in _filters.statuses) _chip(s == 'success' ? 'Success' : 'Failed'),
                  TextButton.icon(
                    onPressed: _reset,
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    label: const Text('Reset'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          if (data == null && _error == null)
            const Padding(padding: EdgeInsets.only(top: 40), child: LoadingView())
          else if (logs.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 32),
              child: MessageView(
                icon: Icons.history_toggle_off_rounded,
                title: _error != null
                    ? (_error is ApiException && (_error as ApiException).message.isNotEmpty
                          ? (_error as ApiException).message
                          : 'Unable to load activity logs')
                    : 'No activity recorded yet',
                message: _filtered
                    ? 'Try adjusting the filters above.'
                    : 'Logins, creates, updates and deletes by staff users appear here.',
                actionLabel: _error != null ? 'Try again' : null,
                onAction: _error != null ? refresh : null,
              ),
            )
          else ...[
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            for (final log in logs) ...[
              ActivityCard(
                log: log,
                showUser: widget.userId == null,
                showDevice: !widget.compact,
                onTap: () => _showDetails(log),
                onUserTap: widget.onUserTap == null || log.userId.isEmpty ? null : () => widget.onUserTap!(log),
              ),
              const SizedBox(height: 8),
            ],
            UsersPager(
              total: data?.total ?? 0,
              page: _page,
              pageSize: _pageSize,
              sizes: const [10, 20, 50, 100],
              onPage: (p) {
                _page = p;
                refresh();
              },
              onPageSize: (s) {
                _pageSize = s;
                _restart();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(String label) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Center(child: Pill(label, color: context.panel.action, dense: true)),
  );

  /// The web's expanded row: Record, User (· email), Device and Error.
  void _showDetails(ActivityLog log) {
    showPanelSheet<void>(
      context,
      title: ActivityActions.label(log.action),
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              log.description.isEmpty ? '—' : log.description,
              style: AppFonts.panel(size: 14, height: 1.4, color: ctx.panel.textPrimary),
            ),
          ),
          InfoRow('Date & Time', activityDateTime(log.createdAt), icon: Icons.schedule_rounded),
          InfoRow('Module', log.module.isEmpty ? 'General' : log.module, icon: Icons.apps_rounded),
          InfoRow('Status', log.success ? 'Success' : 'Failed', icon: Icons.flag_outlined),
          InfoRow('Record', log.entityName.isEmpty ? '—' : log.entityName, icon: Icons.description_outlined),
          InfoRow(
            'User',
            '${log.userName.isEmpty ? '—' : log.userName}${log.userEmail.isEmpty ? '' : ' · ${log.userEmail}'}',
            icon: Icons.person_outline_rounded,
          ),
          InfoRow('Device', log.device, icon: Icons.devices_outlined),
          if (log.errorMessage.isNotEmpty) ...[const SizedBox(height: 8), FormErrorBanner(log.errorMessage)],
          if (widget.userId == null && widget.onUserTap != null && log.userId.isNotEmpty) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onUserTap!(log);
              },
              icon: const Icon(Icons.history_rounded, size: 18),
              label: const Text("View this user's activity"),
            ),
          ],
        ],
      ),
    );
  }
}

/// `DD MMM YYYY · hh:mm:ss A`.
String activityDateTime(DateTime? at) {
  if (at == null) return '—';
  final local = at.toLocal();
  return '${DateFormat('dd MMM yyyy').format(local)} · ${DateFormat('hh:mm:ss a').format(local)}';
}

/// Total Activities · Today · Logins · Created · Updated · Deleted / Failed.
class ActivityStatsGrid extends StatelessWidget {
  const ActivityStatsGrid({super.key, required this.stats});
  final ActivityPage stats;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tiles = [
      ('Total Activities', '${stats.stat('total')}', 'Records', Icons.history_rounded, c.info),
      ('Today', '${stats.stat('today')}', 'Activities', Icons.today_rounded, const Color(0xFF7C3AED)),
      ('Logins', '${stats.stat('logins')}', 'Sessions', Icons.login_rounded, c.success),
      ('Created', '${stats.stat('creates')}', 'Records', Icons.add_circle_outline_rounded, c.primary),
      ('Updated', '${stats.stat('updates')}', 'Changes', Icons.edit_outlined, c.action),
      (
        'Deleted / Failed',
        '${stats.stat('deletes')} / ${stats.stat('failed')}',
        'Records',
        Icons.delete_outline_rounded,
        c.danger,
      ),
    ];
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var j = i; j < i + 2; j++) ...[
                if (j > i) const SizedBox(width: 8),
                Expanded(
                  child: UsersKpi(
                    label: tiles[j].$1,
                    value: tiles[j].$2,
                    caption: tiles[j].$3,
                    icon: tiles[j].$4,
                    color: tiles[j].$5,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// One activity row: date & time, user, action, module, activity text,
/// status and (unless compact) device.
class ActivityCard extends StatelessWidget {
  const ActivityCard({
    super.key,
    required this.log,
    required this.showUser,
    required this.onTap,
    this.showDevice = true,
    this.onUserTap,
  });

  final ActivityLog log;
  final bool showUser;
  final bool showDevice;
  final VoidCallback onTap;
  final VoidCallback? onUserTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final at = log.createdAt?.toLocal();
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusBadge(
                label: ActivityActions.label(log.action),
                tone: ActivityActions.tone(log.action),
                icon: ActivityActions.icon(log.action),
                dense: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  log.module.isEmpty ? 'General' : log.module,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    at == null ? '—' : DateFormat('dd MMM yyyy').format(at),
                    style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textSecondary),
                  ),
                  if (at != null)
                    Text(DateFormat('hh:mm:ss a').format(at), style: AppFonts.panel(size: 10.5, color: c.textSubtle)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            log.description.isEmpty ? '—' : log.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 13.5, height: 1.35, color: c.textPrimary),
          ),
          if (!log.success && log.errorMessage.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 14, color: c.danger),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    log.errorMessage,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11.5, color: c.danger),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              if (showUser)
                Expanded(
                  child: InkWell(
                    onTap: onUserTap,
                    borderRadius: BorderRadius.circular(6),
                    child: Row(
                      children: [
                        InitialsAvatar(log.userName.isEmpty ? 'U' : log.userName, color: c.action, size: 26),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                log.userName.isEmpty ? 'Unknown User' : log.userName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: onUserTap == null ? c.textPrimary : c.action,
                                ),
                              ),
                              Text(
                                log.userRole.isNotEmpty
                                    ? log.userRole
                                    : (log.designation.isNotEmpty ? log.designation : '—'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 11, color: c.textMuted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else if (showDevice)
                Expanded(
                  child: Text(log.device, style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
                )
              else
                const Spacer(),
              const SizedBox(width: 8),
              Pill(
                log.success ? 'Success' : 'Failed',
                color: log.success ? c.success : c.danger,
                dense: true,
              ),
            ],
          ),
          if (showUser && showDevice) ...[
            const SizedBox(height: 4),
            Text(log.device, style: AppFonts.panel(size: 11, color: c.textSubtle)),
          ],
        ],
      ),
    );
  }
}

class _ActivityFilterSheet extends StatefulWidget {
  const _ActivityFilterSheet({required this.initial, required this.modules, required this.actions});

  final ActivityFilters initial;
  final List<String> modules;
  final List<String> actions;

  @override
  State<_ActivityFilterSheet> createState() => _ActivityFilterSheetState();
}

class _ActivityFilterSheetState extends State<_ActivityFilterSheet> {
  late Set<String> _actions = {...widget.initial.actions};
  late Set<String> _modules = {...widget.initial.modules};
  late Set<String> _statuses = {...widget.initial.statuses};
  late DateTimeRange? _range = widget.initial.range;
  late String? _rangeLabel = widget.initial.rangeLabel;

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final res = await showCompactDateRangePicker(
      context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialRange: _range,
    );
    if (res == null) return;
    setState(() {
      _range = res.cleared ? null : res.range;
      _rangeLabel = res.cleared || res.range == null
          ? null
          : '${Fmt.date(res.range!.start)} – ${Fmt.date(res.range!.end)}';
    });
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(
      text,
      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: context.panel.textSecondary),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final presets = activityRangePresets();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('Date range'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (label, range) in presets)
              ChoiceChip(
                label: Text(label),
                selected: _rangeLabel == label,
                selectedColor: c.actionSoft,
                onSelected: (on) => setState(() {
                  _range = on ? range : null;
                  _rangeLabel = on ? label : null;
                }),
              ),
            ActionChip(
              avatar: const Icon(Icons.date_range_rounded, size: 16),
              label: Text(
                _range != null && !presets.any((p) => p.$1 == _rangeLabel) ? _rangeLabel! : 'Custom…',
              ),
              onPressed: _pickCustom,
            ),
          ],
        ),
        _label('Actions'),
        MultiChoiceChips(
          options: widget.actions,
          selected: _actions,
          labelOf: ActivityActions.label,
          onChanged: (v) => setState(() => _actions = v),
        ),
        _label('Modules'),
        if (widget.modules.isEmpty)
          Text('All Modules', style: AppFonts.panel(size: 12, color: c.textMuted))
        else
          MultiChoiceChips(
            options: widget.modules,
            selected: _modules,
            onChanged: (v) => setState(() => _modules = v),
          ),
        _label('Status'),
        MultiChoiceChips(
          options: const ['success', 'failed'],
          selected: _statuses,
          labelOf: (s) => s == 'success' ? 'Success' : 'Failed',
          onChanged: (v) => setState(() => _statuses = v),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, const ActivityFilters()),
                child: const Text('Reset'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.action),
                onPressed: () => Navigator.pop(
                  context,
                  ActivityFilters(
                    actions: _actions,
                    modules: _modules,
                    statuses: _statuses,
                    range: _range,
                    rangeLabel: _range == null ? null : _rangeLabel,
                  ),
                ),
                child: const Text('Apply filters'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
