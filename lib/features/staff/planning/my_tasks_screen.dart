import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_core_widgets.dart' show PagerBar;
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'planning_models.dart';
import 'planning_repository.dart';
import 'planning_widgets.dart';
import 'work_orders_screens.dart';

/// /staff/planning/my-tasks — the live web "Job Work Person Portal" (r6e).
/// GET /planning/my-tasks returns the work orders assigned to the signed-in
/// user, 20 per page; the four counters count the loaded page.
class MyTasksScreen extends StatefulWidget {
  const MyTasksScreen({super.key});

  @override
  State<MyTasksScreen> createState() => _MyTasksScreenState();
}

class _MyTasksScreenState extends State<MyTasksScreen> {
  String _search = '';
  String _status = 'ALL';
  int _page = 1;
  int _pageSize = 20;
  int _searchKey = 0;

  List<WorkOrder>? _items;
  int _total = 0;
  bool _loading = false;
  Object? _error;
  int _seq = 0;
  String? _starting;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final res = await PlanningRepository.of(context).workOrders(
        mine: true,
        page: _page,
        limit: _pageSize,
        search: _search,
        status: _status == 'ALL' ? null : _status,
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        _items = res.items;
        _total = res.total;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      if (_items != null) showErrorSnack(context, e);
      setState(() => _error = e);
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  void _set(VoidCallback change) {
    setState(change);
    _load();
  }

  Future<void> _start(WorkOrder w) async {
    setState(() => _starting = w.id);
    try {
      await PlanningRepository.of(context).setStatus(w.id, 'In Progress');
      if (!mounted) return;
      showSnack(context, 'Task marked as In Progress. Happy designing!');
      _load();
    } catch (e) {
      if (mounted) {
        showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to update status');
      }
    } finally {
      if (mounted) setState(() => _starting = null);
    }
  }

  Future<void> _brief(WorkOrder w) async {
    if (await context.push<bool>('/staff/planning/my-tasks/${w.id}') == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final k = MyTaskKpis.of(items ?? const []);
    return RequireAccess(
      module: ModuleKeys.planning,
      title: 'Job Worker Portal',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Job Worker Portal')),
flexibleSpace: const AppBarSkyline(),
          actions: [IconButton(tooltip: 'Refresh Tasks', onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
            children: [
              const PlanningHeader(
                'Job Work Person Portal',
                'Access your assigned architectural tasks, download reference CAD/sketches, and upload finished '
                    'deliverables for admin review.',
              ),
              const SizedBox(height: 12),
              PlanningStatGrid(
                cards: [
                  PlanningStatCard(
                    title: 'Assigned / In Progress',
                    value: '${k.active}',
                    icon: Icons.assignment_outlined,
                    color: const Color(0xFF1890FF),
                  ),
                  PlanningStatCard(
                    title: 'Revisions Needed',
                    value: '${k.revisions}',
                    icon: Icons.sync_problem_outlined,
                    color: const Color(0xFFFA8C16),
                    valueColor: k.revisions > 0 ? const Color(0xFFFA8C16) : null,
                  ),
                  PlanningStatCard(
                    title: 'Under Admin Review',
                    value: '${k.review}',
                    icon: Icons.schedule_rounded,
                    color: const Color(0xFF722ED1),
                  ),
                  PlanningStatCard(
                    title: 'Completed / Approved',
                    value: '${k.done}',
                    icon: Icons.check_circle_outline,
                    color: const Color(0xFF52C41A),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              PanelSearchField(
                key: ValueKey('search-$_searchKey'),
                hint: 'Search your tasks by project name, order #, location...',
                onChanged: (v) => _set(() {
                  _search = v;
                  _page = 1;
                }),
              ),
              Row(
                children: [
                  PlanningSelect(
                    value: _status,
                    options: [('ALL', 'All Statuses'), ...myTaskStatusFilters],
                    onChanged: (v) => _set(() {
                      _status = v;
                      _page = 1;
                    }),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () => _set(() {
                      _search = '';
                      _status = 'ALL';
                      _page = 1;
                      _searchKey++;
                    }),
                    child: const Text('Reset'),
                  ),
                ],
              ),
              if (_loading && items != null) const LinearProgressIndicator(minHeight: 2),
              if (items == null)
                _error != null
                    ? SizedBox(height: 320, child: MessageView.error(_error!, onRetry: _load))
                    : const SizedBox(height: 220, child: LoadingView())
              else ...[
                if (items.isEmpty) const PanelCard(child: InlineEmptyText('No data')),
                for (final w in items)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _TaskRow(
                      task: w,
                      starting: _starting == w.id,
                      onStart: () => _start(w),
                      onSubmit: () async {
                        if (await submitDeliverable(context, w)) _load();
                      },
                      onBrief: () => _brief(w),
                    ),
                  ),
                PagerBar(
                  total: _total,
                  page: _page,
                  pageSize: _pageSize,
                  sizes: const [10, 20, 50],
                  noun: 'assigned tasks',
                  onPage: (p) => _set(() => _page = p),
                  onPageSize: (s) => _set(() {
                    _pageSize = s;
                    _page = 1;
                  }),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One row of the worker's task table.
class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.starting,
    required this.onStart,
    required this.onSubmit,
    required this.onBrief,
  });
  final WorkOrder task;
  final bool starting;
  final VoidCallback onStart;
  final VoidCallback onSubmit;
  final VoidCallback onBrief;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final t = task;
    final latest = t.latestSubmission;
    final refs = t.referenceDocs;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: onBrief,
                  child: Text(
                    t.workOrderNumber,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w800, color: const Color(0xFF1890FF)),
                  ),
                ),
              ),
              Flexible(child: PlanningTag(workerStatusTag(t.status))),
            ],
          ),
          const SizedBox(height: 4),
          Text(t.projectTitle, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
          Text(
            '📐 ${t.jobType}',
            style: AppFonts.panel(size: 12, weight: FontWeight.w500, color: const Color(0xFF722ED1)),
          ),
          Text(
            'Location: ${t.projectLocation.isEmpty ? 'N/A' : t.projectLocation} • '
            'Plot: ${t.plotArea.isEmpty ? 'N/A' : t.plotArea}',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          if (t.status == 'Revision Requested' && (latest?.adminFeedback.isNotEmpty ?? false))
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.warningLight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.warning.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Revision Feedback from Admin:',
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  Text(latest!.adminFeedback, style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: refs.isEmpty
                    ? Text('No docs attached', style: AppFonts.panel(size: 12.5, color: c.textMuted))
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: PlanningActionButton(
                          'View Files (${refs.length})',
                          Icons.attach_file_rounded,
                          () => showReferenceDocs(context, t),
                        ),
                      ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '📅 ${Fmt.date(t.deadline)}',
                    style: AppFonts.panel(
                      size: 12.5,
                      weight: t.isOverdue ? FontWeight.w600 : FontWeight.w400,
                      color: t.isOverdue ? const Color(0xFFFF4D4F) : c.textPrimary,
                    ),
                  ),
                  if (t.deadline != null)
                    Text(dayjsFromNow(t.deadline!), style: AppFonts.panel(size: 11, color: c.textMuted)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (t.status == 'Assigned')
                PlanningActionButton(
                  'Start Working',
                  Icons.play_circle_outline,
                  starting ? null : onStart,
                  color: const Color(0xFF1890FF),
                ),
              if (!t.isDone)
                PlanningActionButton(
                  'Upload & Submit',
                  Icons.cloud_upload_outlined,
                  onSubmit,
                  color: const Color(0xFF52C41A),
                  filled: true,
                ),
              TextButton.icon(
                onPressed: onBrief,
                icon: const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('View Full Brief'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Admin Reference Documents — {projectTitle}" modal.
Future<void> showReferenceDocs(BuildContext context, WorkOrder w) => showPanelSheet<void>(
  context,
  title: 'Admin Reference Documents — ${w.projectTitle}',
  builder: (ctx) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PlanningFileList(
        files: w.referenceDocs,
        empty: 'No reference documents attached by Admin.',
        description: (f) => referenceDocDescription(ctx, f),
      ),
      const SizedBox(height: 12),
      FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
    ],
  ),
);
