import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_core_widgets.dart' show PagerBar;
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'planning_models.dart';
import 'planning_repository.dart';
import 'planning_widgets.dart';

String _apiMessage(Object e, String fallback) => e is ApiException && e.message.isNotEmpty ? e.message : fallback;

// ═══════════════════════════════════════════════════════════════════════════
// List — live web "Work Orders & Planning Admin Hub" (Z3e), 20 per page.
// ═══════════════════════════════════════════════════════════════════════════

class WorkOrdersScreen extends StatefulWidget {
  const WorkOrdersScreen({super.key});

  @override
  State<WorkOrdersScreen> createState() => _WorkOrdersScreenState();
}

class _WorkOrdersScreenState extends State<WorkOrdersScreen> {
  String _search = '';
  String _status = 'ALL';
  String _jobType = 'ALL';
  String _priority = 'ALL';
  String _worker = 'ALL';
  int _page = 1;
  int _pageSize = 20;
  int _searchKey = 0;
  List<PlanningWorker> _workers = const [];

  List<WorkOrder>? _items;
  int _total = 0;
  bool _loading = false;
  Object? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
    PlanningRepository.of(context).workers().then((w) {
      if (mounted) setState(() => _workers = w);
    }, onError: (_) {});
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final res = await PlanningRepository.of(context).workOrders(
        page: _page,
        limit: _pageSize,
        search: _search,
        status: _status == 'ALL' ? null : _status,
        jobType: _jobType == 'ALL' ? null : _jobType,
        priority: _priority == 'ALL' ? null : _priority,
        workerId: _worker == 'ALL' ? null : _worker,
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

  void _filter(VoidCallback change) => _set(() {
    change();
    _page = 1;
  });

  Future<void> _push(String route, {Object? extra}) async {
    if (await context.push<bool>(route, extra: extra) == true) _load();
  }

  Future<void> _delete(WorkOrder w) async {
    final ok = await confirmAction(
      context,
      title: 'Delete this work order?',
      message: 'Are you sure you want to delete this assignment?',
      confirmLabel: 'Yes',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await PlanningRepository.of(context).deleteWorkOrder(w.id);
      if (!mounted) return;
      showSnack(context, 'Work order deleted successfully');
      _load();
    } catch (e) {
      if (mounted) showSnack(context, _apiMessage(e, 'Failed to delete work order'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return RequireAccess(
      module: ModuleKeys.planning,
      title: 'Work Orders',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Work Orders')),
flexibleSpace: const AppBarSkyline(),
          actions: [IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: const Color(0xFF722ED1),
          foregroundColor: Colors.white,
          onPressed: () => _push('/staff/planning/work-orders/new'),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Assign New Work Order'),
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: PlanningHeader(
                  'Work Orders & Planning Admin Hub',
                  'Assign architectural deliverables to Job Work Persons, attach CAD references, monitor task '
                      'progress, and approve finished files.',
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: PanelSearchField(
                  key: ValueKey('search-$_searchKey'),
                  hint: 'Search by order #, title, client, site...',
                  onChanged: (v) => _filter(() => _search = v),
                ),
              ),
              PlanningFilterRow(
                onReset: () => _filter(() {
                  _search = '';
                  _status = 'ALL';
                  _jobType = 'ALL';
                  _worker = 'ALL';
                  _priority = 'ALL';
                  _searchKey++;
                }),
                selects: [
                  PlanningSelect(
                    value: _status,
                    options: [('ALL', 'All Statuses'), for (final s in workOrderFilterStatuses) (s, s)],
                    onChanged: (v) => _filter(() => _status = v),
                  ),
                  PlanningSelect(
                    value: _jobType,
                    options: [('ALL', 'All Job Work Types'), for (final t in workOrderFilterJobTypes) (t, t)],
                    onChanged: (v) => _filter(() => _jobType = v),
                  ),
                  PlanningSelect(
                    value: _worker,
                    options: [('ALL', 'All Job Workers'), for (final w in _workers) (w.id, w.fullName)],
                    onChanged: (v) => _filter(() => _worker = v),
                  ),
                  PlanningSelect(
                    value: _priority,
                    options: [('ALL', 'All'), for (final p in planningPriorityFilter) (p, p)],
                    onChanged: (v) => _filter(() => _priority = v),
                  ),
                ],
              ),
              if (_loading && items != null) const LinearProgressIndicator(minHeight: 2),
              if (items == null)
                _error != null
                    ? SizedBox(height: 360, child: MessageView.error(_error!, onRetry: _load))
                    : const SizedBox(height: 260, child: LoadingView())
              else ...[
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: PanelCard(child: InlineEmptyText('No data')),
                  ),
                for (final w in items)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: _WorkOrderRow(
                      order: w,
                      onView: () => _push('/staff/planning/work-orders/${w.id}'),
                      onEdit: () => _push('/staff/planning/work-orders/${w.id}/edit', extra: w),
                      onDelete: () => _delete(w),
                      onReview: () async {
                        if (await reviewPlanningSubmission(context, w, w.latestSubmission!)) _load();
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: PagerBar(
                    total: _total,
                    page: _page,
                    pageSize: _pageSize,
                    sizes: const [10, 20, 50, 100],
                    noun: 'orders',
                    onPage: (p) => _set(() => _page = p),
                    onPageSize: (s) => _filter(() => _pageSize = s),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One table row of the admin hub.
class _WorkOrderRow extends StatelessWidget {
  const _WorkOrderRow({
    required this.order,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    required this.onReview,
  });
  final WorkOrder order;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final w = order;
    final latest = w.latestSubmission;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: onView,
                  child: Text(
                    w.workOrderNumber,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w800, color: const Color(0xFF722ED1)),
                  ),
                ),
              ),
              Flexible(child: PlanningTag(workStatusTag(w.status))),
            ],
          ),
          const SizedBox(height: 4),
          Text(w.projectTitle, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
          Text(
            w.jobType,
            style: AppFonts.panel(size: 12, weight: FontWeight.w500, color: const Color(0xFF722ED1)),
          ),
          Text(
            'Client: ${w.clientName} ${w.clientPhone.isNotEmpty ? '(${w.clientPhone})' : ''}',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              PlanningAvatar(w.assignedWorkerImage),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      w.assignedWorkerName.isEmpty ? 'Unassigned' : w.assignedWorkerName,
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      w.assignedWorkerRole.isEmpty ? 'Draftsman' : w.assignedWorkerRole,
                      style: AppFonts.panel(size: 11, color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PlanningTag(priorityTag(w.priority)),
              Text(
                '📅 ${Fmt.date(w.deadline)}',
                style: AppFonts.panel(
                  size: 12,
                  weight: w.isOverdue ? FontWeight.w600 : FontWeight.w400,
                  color: w.isOverdue ? const Color(0xFFFF4D4F) : c.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PlanningTag.of('v${w.submissions.length} Submissions', 'cyan'),
              if (w.referenceDocs.isNotEmpty) PlanningTag.of('📎 ${w.referenceDocs.length}', 'geekblue'),
              if (w.awaitingReview)
                PlanningActionButton(
                  'Review v${latest!.versionNumber}',
                  Icons.fact_check_outlined,
                  onReview,
                  color: const Color(0xFF52C41A),
                  filled: true,
                ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'View Project Specs & Timeline',
                onPressed: onView,
                icon: const Icon(Icons.visibility_outlined, size: 20),
              ),
              IconButton(tooltip: 'Edit Work Order', onPressed: onEdit, icon: const Icon(Icons.edit_outlined, size: 20)),
              IconButton(
                tooltip: 'Delete',
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.danger),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Details — the web's work-order drawer (N9), admin and job-worker views
// ═══════════════════════════════════════════════════════════════════════════

class WorkOrderDetailScreen extends StatefulWidget {
  const WorkOrderDetailScreen({super.key, required this.id, this.isAdmin = true});
  final String id;
  final bool isAdmin;

  @override
  State<WorkOrderDetailScreen> createState() => _WorkOrderDetailScreenState();
}

class _WorkOrderDetailScreenState extends State<WorkOrderDetailScreen> {
  final _key = GlobalKey<AsyncBuilderState<WorkOrder>>();
  bool _changed = false;

  Future<void> _reload() async {
    _changed = true;
    await _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.planning,
      title: 'Work Order',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: AsyncBuilder<WorkOrder>(
          key: _key,
          load: () => PlanningRepository.of(context).workOrder(widget.id),
          frame: (child) => Scaffold(
            appBar: AppBar(title: const LiveTitle(Text('Work Order')), flexibleSpace: const AppBarSkyline()),
            body: child,
          ),
          builder: (context, w, reload) {
            final c = context.panel;
            return DefaultTabController(
              length: 4,
              child: Scaffold(
                appBar: AppBar(
                  title: LiveTitle(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(w.workOrderNumber),
                        Text(
                          w.projectTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
flexibleSpace: const AppBarSkyline(),
                  actions: [
                    Center(child: PlanningTag.of(w.status, workStatusColorName(w.status))),
                    if (widget.isAdmin)
                      TextButton.icon(
                        onPressed: () async {
                          if (await context.push<bool>('/staff/planning/work-orders/${w.id}/edit', extra: w) ==
                              true) {
                            _reload();
                          }
                        },
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Edit'),
                      )
                    else
                      const SizedBox(width: 12),
                  ],
                  bottom: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      const Tab(text: 'Overview & Specs'),
                      Tab(text: 'Admin Reference Docs (${w.referenceDocs.length})'),
                      Tab(text: 'Submissions & Versions (${w.submissions.length})'),
                      const Tab(text: 'Audit Timeline'),
                    ],
                  ),
                ),
                body: TabBarView(
                  children: [
                    _overview(context, w, reload),
                    _padded(reload, [
                      Text(
                        'Reference documents, CAD templates, survey maps, and rough sketches provided by Admin for '
                        'the Job Worker:',
                        style: AppFonts.panel(size: 13, color: c.textMuted),
                      ),
                      const SizedBox(height: 10),
                      PanelCard(
                        child: PlanningFileList(
                          files: w.referenceDocs,
                          empty: 'No reference documents attached.',
                          openLabel: 'Preview',
                          description: (f) => referenceDocDescription(context, f),
                        ),
                      ),
                    ]),
                    _submissions(context, w, reload),
                    _timeline(context, w, reload),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _padded(Future<void> Function() reload, List<Widget> children) => RefreshIndicator(
    onRefresh: reload,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: children,
    ),
  );

  Widget _overview(BuildContext context, WorkOrder w, Future<void> Function() reload) {
    final c = context.panel;
    final rows = <(String, Widget)>[
      ('Job Work Type', Align(alignment: Alignment.centerLeft, child: PlanningTag.of(w.jobType, 'purple'))),
      (
        'Priority',
        Align(alignment: Alignment.centerLeft, child: PlanningTag.of(w.priority, priorityTag(w.priority).$2)),
      ),
      (
        'Assigned Worker',
        Row(
          children: [
            PlanningAvatar(w.assignedWorkerImage, size: 22),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                w.assignedWorkerName.isEmpty ? 'Unassigned' : w.assignedWorkerName,
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
          ],
        ),
      ),
      (
        'Deadline',
        Text(
          w.deadline == null ? '—' : DateFormat('dd MMMM yyyy').format(w.deadline!),
          style: AppFonts.panel(size: 13, color: w.deadlinePassed ? c.danger : c.textPrimary),
        ),
      ),
      ('Client Name', _value(context, w.clientName)),
      ('Client Contact', _value(context, w.clientPhone.isEmpty ? 'N/A' : w.clientPhone)),
      ('Site Location', _value(context, w.projectLocation.isEmpty ? 'N/A' : w.projectLocation)),
      ('Plot Area', _value(context, w.plotArea.isEmpty ? 'N/A' : w.plotArea)),
      ('Building Type', _value(context, w.buildingType.isEmpty ? 'Residential' : w.buildingType)),
      if (widget.isAdmin)
        (
          'Worker Payout',
          Text(
            rupees(w.payoutAmount),
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: const Color(0xFF52C41A)),
          ),
        ),
    ];
    final finals = w.finalDeliverables;
    return _padded(reload, [
      PanelCard(
        child: Column(
          children: [
            for (final (i, r) in rows.indexed) ...[
              if (i > 0) Divider(height: 1, color: c.borderSubtle),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(r.$1, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                    ),
                    Expanded(child: r.$2),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text(
        'Work Description & Scope:',
        style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
      ),
      const SizedBox(height: 8),
      PanelCard(
        child: Text(
          w.workDescription.isEmpty ? 'No detailed instructions provided.' : w.workDescription,
          style: AppFonts.panel(size: 13.5, color: c.textSecondary, height: 1.45),
        ),
      ),
      if (finals.isNotEmpty) ...[
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.successLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.success.withValues(alpha: 0.4)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.check_circle_rounded, color: c.success, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Approved Final Deliverables',
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      'These files have been reviewed and approved for client handover.',
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        PanelCard(
          child: PlanningFileList(
            files: finals,
            description: (f) => Text(
              'Approved on ${Fmt.date(f.approvedAt)}',
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _value(BuildContext context, String v) =>
      Text(v, style: AppFonts.panel(size: 13, color: context.panel.textPrimary));

  Widget _submissions(BuildContext context, WorkOrder w, Future<void> Function() reload) {
    final c = context.panel;
    if (w.submissions.isEmpty) {
      return _padded(reload, [
        PanelCard(
          child: Column(
            children: [
              Icon(Icons.schedule_rounded, size: 32, color: c.textSubtle),
              const SizedBox(height: 8),
              Text(
                'No deliverables submitted yet by the Job Worker.',
                textAlign: TextAlign.center,
                style: AppFonts.panel(size: 13, color: c.textMuted),
              ),
            ],
          ),
        ),
      ]);
    }
    return _padded(reload, [
      for (final s in w.submissions.reversed)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        'Version ${s.versionNumber} — Submitted on ${Fmt.dateTime(s.submittedAt)}',
                        style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    PlanningTag.of(s.reviewStatus, reviewStatusColorName(s.reviewStatus)),
                  ],
                ),
                if (widget.isAdmin && s.reviewStatus == 'Pending')
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () async {
                        if (await reviewPlanningSubmission(context, w, s)) _reload();
                      },
                      child: const Text('Review & Decide'),
                    ),
                  ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    style: AppFonts.panel(size: 13, color: c.textSecondary),
                    children: [
                      const TextSpan(text: 'Worker Notes: ', style: TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(text: s.workerNotes.isEmpty ? 'None' : s.workerNotes),
                    ],
                  ),
                ),
                if (s.adminFeedback.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: c.warningLight,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: c.warning.withValues(alpha: 0.4)),
                    ),
                    child: Text.rich(
                      TextSpan(
                        style: AppFonts.panel(size: 13, color: c.textPrimary),
                        children: [
                          TextSpan(
                            text: 'Admin Feedback: ',
                            style: TextStyle(fontWeight: FontWeight.w700, color: c.warning),
                          ),
                          TextSpan(text: s.adminFeedback),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                PlanningFileList(files: s.files),
              ],
            ),
          ),
        ),
    ]);
  }

  Widget _timeline(BuildContext context, WorkOrder w, Future<void> Function() reload) {
    final c = context.panel;
    final items = w.timeline.reversed.toList();
    return _padded(reload, [
      for (final t in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(Icons.circle_outlined, size: 11, color: c.info),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            str(t, const ['event']),
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ),
                        Text(
                          Fmt.dateTime(dateOrNull(t, const ['timestamp'])),
                          style: AppFonts.panel(size: 11.5, color: c.textMuted),
                        ),
                      ],
                    ),
                    Text(str(t, const ['description']), style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Review Submission (j9)
// ═══════════════════════════════════════════════════════════════════════════

/// Admin review of one submission. Returns true when a decision was saved.
Future<bool> reviewPlanningSubmission(BuildContext context, WorkOrder w, PlanningSubmission s) async {
  final done = await showPanelSheet<bool>(
    context,
    title: 'Review Submission — Version ${s.versionNumber}',
    builder: (_) => _ReviewForm(order: w, submission: s),
  );
  return done == true;
}

class _ReviewForm extends StatefulWidget {
  const _ReviewForm({required this.order, required this.submission});
  final WorkOrder order;
  final PlanningSubmission submission;

  @override
  State<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends State<_ReviewForm> {
  final _feedback = TextEditingController();
  bool _approve = true;
  bool _saving = false;

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await PlanningRepository.of(context).review(
        widget.order.id,
        versionNumber: widget.submission.versionNumber,
        approve: _approve,
        feedback: _feedback.text.trim(),
      );
      if (!mounted) return;
      showSnack(context, _approve ? 'Submission Approved & Added to Deliverables' : 'Revision requested successfully');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, _apiMessage(e, 'Failed to submit review'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final w = widget.order;
    final s = widget.submission;
    final bold = AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary);
    final text = AppFonts.panel(size: 13, color: c.textPrimary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(8)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  style: text,
                  children: [
                    TextSpan(text: 'Project: ', style: bold),
                    TextSpan(text: '${w.projectTitle} (${w.workOrderNumber})'),
                  ],
                ),
              ),
              Text.rich(
                TextSpan(
                  style: text,
                  children: [
                    TextSpan(text: 'Submitted by: ', style: bold),
                    TextSpan(
                      text: '${s.submittedBy.isEmpty ? 'Job Worker' : s.submittedBy} on ${Fmt.dateTime(s.submittedAt)}',
                    ),
                  ],
                ),
              ),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: c.bgCard,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: c.border),
                ),
                child: Text.rich(
                  TextSpan(
                    style: text,
                    children: [
                      TextSpan(text: 'Worker Remarks: ', style: bold),
                      TextSpan(text: s.workerNotes.isEmpty ? 'No remarks provided' : s.workerNotes),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('Submitted Files (${s.files.length}):', style: bold),
        PlanningFileList(
          files: s.files,
          openLabel: 'View / Open',
          description: (f) => Text(
            '${planningFileMb(f.size).isEmpty ? 'File' : planningFileMb(f.size)} • ${Fmt.date(f.uploadedAt)}',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
        ),
        const SizedBox(height: 12),
        Text('Review Verdict *', style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary)),
        const SizedBox(height: 6),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: true,
              label: Text('Approve Deliverable'),
              icon: Icon(Icons.check_circle_outline, color: Color(0xFF52C41A)),
            ),
            ButtonSegment(
              value: false,
              label: Text('Request Revision'),
              icon: Icon(Icons.edit_note_rounded, color: Color(0xFFFA8C16)),
            ),
          ],
          selected: {_approve},
          onSelectionChanged: (v) => setState(() => _approve = v.first),
        ),
        const SizedBox(height: 12),
        PanelTextField(
          controller: _feedback,
          label: 'Admin Feedback / Instructions for Revision',
          hint:
              'e.g. Please widen the master bedroom window to 5 feet and increase the ceiling height note to 10 feet...',
          maxLines: 3,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Submit Decision'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Submit Finished Deliverables (e6e)
// ═══════════════════════════════════════════════════════════════════════════

/// Job worker's "Upload & Submit". Files go to POST /planning/upload (folder
/// `deliverables`), then POST …/submit. Returns true when submitted.
Future<bool> submitDeliverable(BuildContext context, WorkOrder w) async {
  final done = await showPanelSheet<bool>(
    context,
    title: 'Submit Finished Deliverables (Version ${w.submissions.length + 1})',
    builder: (_) => _SubmitDeliverableForm(order: w),
  );
  return done == true;
}

class _SubmitDeliverableForm extends StatefulWidget {
  const _SubmitDeliverableForm({required this.order});
  final WorkOrder order;

  @override
  State<_SubmitDeliverableForm> createState() => _SubmitDeliverableFormState();
}

class _SubmitDeliverableFormState extends State<_SubmitDeliverableForm> {
  final _formKey = GlobalKey<FormState>();
  final _notes = TextEditingController();
  List<PickedUpload> _files = [];
  bool _saving = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_files.isEmpty) {
      showSnack(context, 'Please upload at least one deliverable file before submitting.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = PlanningRepository.of(context);
    try {
      final uploaded = <PlanningFile>[];
      for (final f in _files) {
        try {
          uploaded.add(await repo.upload(f, folder: 'deliverables'));
        } catch (e) {
          throw ApiException(_apiMessage(e, 'Upload failed for ${f.name}'));
        }
      }
      await repo.submitDeliverable(widget.order.id, notes: _notes.text.trim(), files: uploaded);
      if (!mounted) return;
      showSnack(context, 'Finished files submitted for Admin review successfully!');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, _apiMessage(e, 'Failed to submit deliverable'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final w = widget.order;
    final bold = AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary);
    final text = AppFonts.panel(size: 13, color: c.textPrimary);
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.infoLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.info.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    style: text,
                    children: [
                      TextSpan(text: 'Work Order: ', style: bold),
                      TextSpan(text: '${w.workOrderNumber} — '),
                      TextSpan(text: w.projectTitle, style: bold),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text.rich(
                      TextSpan(
                        style: text,
                        children: [
                          TextSpan(text: 'Job Type: ', style: bold),
                          TextSpan(text: w.jobType),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Status: ', style: bold),
                        PlanningTag.of(w.status, 'blue'),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PanelTextField(
            controller: _notes,
            label: 'Submission Remarks / Explanation of Changes *',
            hint:
                'e.g. Completed Ground Floor & First Floor 2D Plan with column positions as per guidelines. '
                'Added 3D isometric cut-section...',
            maxLines: 3,
            validator: (v) => v.trim().isEmpty ? 'Please provide a note regarding this submission' : null,
          ),
          const SizedBox(height: 12),
          FilePickField(
            label: 'Upload Finished Files (.DWG, .DXF, .PDF, .JPG, .PNG, .ZIP, .SKP) *',
            picked: _files,
            onPicked: (f) => setState(() => _files = f),
          ),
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
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _submit,
                  icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_rounded),
                  label: const Text('Submit for Review'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Create / edit / convert — the web's assign-work modal (b9)
// ═══════════════════════════════════════════════════════════════════════════

class WorkOrderEditLoader extends StatelessWidget {
  const WorkOrderEditLoader({super.key, required this.id, this.initial});
  final String id;
  final WorkOrder? initial;

  @override
  Widget build(BuildContext context) {
    if (initial != null) return WorkOrderFormScreen(existing: initial);
    return AsyncBuilder<WorkOrder>(
      load: () => PlanningRepository.of(context).workOrder(id),
      frame: (child) => Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Edit Work Order')), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (_, w, _) => WorkOrderFormScreen(existing: w),
    );
  }
}

class WorkOrderFormScreen extends StatefulWidget {
  const WorkOrderFormScreen({super.key, this.existing, this.fromLead});
  final WorkOrder? existing;

  /// Converting a planning lead (POST /planning/leads/:id/convert).
  final PlanningLead? fromLead;

  @override
  State<WorkOrderFormScreen> createState() => _WorkOrderFormScreenState();
}

class _WorkOrderFormScreenState extends State<WorkOrderFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _client = TextEditingController();
  final _phone = TextEditingController();
  final _location = TextEditingController();
  final _plot = TextEditingController();
  final _payout = TextEditingController();
  final _scope = TextEditingController();
  String _jobType = jobWorkTypes.first;
  String _priority = 'Medium';
  String _building = 'Residential';
  String? _workerId;
  DateTime? _deadline = DateTime.now().add(const Duration(days: 7));
  List<PlanningFile> _refDocs = [];
  List<PickedUpload> _newDocs = [];
  List<PlanningWorker> _workers = const [];
  bool _loadingWorkers = true;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.existing != null;
  bool get _converting => widget.fromLead != null;

  static String _plain(num v) => v % 1 == 0 ? '${v.toInt()}' : '$v';

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    final l = widget.fromLead;
    if (w != null) {
      _title.text = w.projectTitle;
      _client.text = w.clientName;
      _phone.text = w.clientPhone;
      _location.text = w.projectLocation;
      _plot.text = w.plotArea;
      _building = w.buildingType.isEmpty ? 'Residential' : w.buildingType;
      _jobType = w.jobType;
      _workerId = w.assignedWorkerId.isEmpty ? null : w.assignedWorkerId;
      _priority = w.priority.isEmpty ? 'Medium' : w.priority;
      _deadline = w.deadline ?? _deadline;
      _scope.text = w.workDescription;
      _payout.text = _plain(w.payoutAmount);
      _refDocs = [
        for (final f in w.referenceDocs)
          PlanningFile(
            name: f.name,
            fileUrl: f.fileUrl,
            fileType: f.fileType,
            size: f.size,
            category: f.category.isEmpty ? 'Client Brief' : f.category,
          ),
      ];
    } else if (l != null) {
      _title.text = '${l.clientName} - Architectural Planning';
      _client.text = l.clientName;
      _phone.text = l.phone;
      _location.text = l.location;
      _plot.text = l.plotArea;
      _building = l.buildingType.isEmpty ? 'Residential' : l.buildingType;
      _jobType = l.servicesRequired.isNotEmpty ? l.servicesRequired.first : jobWorkTypes.first;
      _priority = l.priority.isEmpty ? 'Medium' : l.priority;
      _scope.text = l.notes;
      _payout.text = '0';
      _refDocs = [
        for (final f in l.attachments)
          PlanningFile(name: f.name, fileUrl: f.fileUrl, fileType: f.fileType, size: f.size, category: 'Site Sketch'),
      ];
    }
    PlanningRepository.of(context)
        .workers()
        .then(
          (list) {
            if (mounted) setState(() => _workers = list);
          },
          onError: (Object e) {
            if (mounted) setState(() => _error = _apiMessage(e, 'Could not load job workers.'));
          },
        )
        .whenComplete(() {
          if (mounted) setState(() => _loadingWorkers = false);
        });
  }

  @override
  void dispose() {
    for (final c in [_title, _client, _phone, _location, _plot, _payout, _scope]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = PlanningRepository.of(context);
    try {
      final uploaded = <PlanningFile>[];
      for (final f in _newDocs) {
        try {
          uploaded.add(await repo.upload(f, folder: 'reference-docs'));
        } catch (e) {
          throw ApiException(_apiMessage(e, 'Upload failed'));
        }
      }
      final payoutText = _payout.text.trim().replaceAll(',', '');
      final body = <String, dynamic>{
        'projectTitle': _title.text.trim(),
        'jobType': _jobType,
        'assignedWorker': _workerId,
        'deadline': _deadline?.toUtc().toIso8601String(),
        'priority': _priority,
        'clientName': _client.text.trim(),
        'clientPhone': _phone.text.trim(),
        'projectLocation': _location.text.trim(),
        'plotArea': _plot.text.trim(),
        'buildingType': _building,
        if (payoutText.isNotEmpty || _editing || _converting) 'payoutAmount': num.tryParse(payoutText),
        'workDescription': _scope.text.trim(),
        'adminReferenceDocs': [
          for (final f in _refDocs) f.toJson(category: f.category.isEmpty ? 'Client Brief' : f.category),
          for (final f in uploaded) f.toJson(category: 'Client Brief'),
        ],
      };
      final String success;
      if (_editing) {
        await repo.updateWorkOrder(widget.existing!.id, body);
        success = 'Work Order updated successfully';
      } else if (_converting) {
        await repo.convertLead(widget.fromLead!.id, body);
        success = 'Lead converted and assigned to Job Worker!';
      } else {
        await repo.createWorkOrder(body);
        success = 'Work Order created and assigned successfully!';
      }
      if (!mounted) return;
      showSnack(context, success);
      context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = _apiMessage(e, 'Failed to process work assignment'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(String? v, String message) => (v ?? '').trim().isEmpty ? message : null;

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.planning,
      title: 'Work Order',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Text(
              _editing
                  ? 'Edit Work Order: ${widget.existing!.workOrderNumber}'
                  : _converting
                  ? 'Convert Lead to Work Order (${widget.fromLead!.clientName})'
                  : 'Create & Assign New Work Order',
            ),
          ),
flexibleSpace: const AppBarSkyline(),
        ),
        bottomNavigationBar: SubmitBar(
          label: _editing ? 'Update Order' : 'Assign to Job Worker',
          loading: _saving,
          onPressed: _save,
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_error != null) FormErrorBanner(_error!),
              PlanningFormGroup(
                children: [
                  PanelTextField(
                    controller: _title,
                    label: 'Project Title *',
                    hint: 'e.g. Modern 3BHK Duplex Villa - Structural & 3D Plan',
                    validator: (v) => _required(v, 'Project title is required'),
                  ),
                  PanelDropdown<String>(
                    label: 'Job Work Type',
                    required: true,
                    value: _jobType,
                    items: {...jobWorkTypes, _jobType}.toList(),
                    onChanged: (v) => setState(() => _jobType = v ?? _jobType),
                  ),
                  _WorkerField(
                    workers: _workers,
                    loading: _loadingWorkers,
                    value: _workerId,
                    onChanged: (id) => setState(() => _workerId = id),
                  ),
                  PlanningDateField(
                    label: 'Submission Deadline',
                    requiredMessage: 'Deadline is required',
                    value: _deadline,
                    onChanged: (d) => setState(() => _deadline = d),
                  ),
                  PanelDropdown<String>(
                    label: 'Priority',
                    value: _priority,
                    items: {...planningPriorities, _priority}.toList(),
                    onChanged: (v) => setState(() => _priority = v ?? _priority),
                  ),
                ],
              ),
              PlanningFormGroup(
                children: [
                  PanelTextField(
                    controller: _client,
                    label: 'Client Name *',
                    hint: 'Client name',
                    validator: (v) => _required(v, 'Client name is required'),
                  ),
                  PanelTextField(
                    controller: _phone,
                    label: 'Client Phone',
                    hint: 'Client contact',
                    keyboardType: TextInputType.phone,
                  ),
                  PanelTextField(controller: _location, label: 'Site Location', hint: 'Project site'),
                  PanelTextField(controller: _plot, label: 'Plot Dimensions / Area', hint: 'e.g. 30x50 / 1500 sq.ft'),
                  PanelDropdown<String>(
                    label: 'Building Category',
                    value: _building,
                    items: {...workBuildingCategories, _building}.toList(),
                    onChanged: (v) => setState(() => _building = v ?? _building),
                  ),
                  PanelTextField(
                    controller: _payout,
                    label: 'Job Worker Fee / Payout (₹)',
                    hint: '0',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                ],
              ),
              PlanningFormGroup(
                children: [
                  PanelTextField(
                    controller: _scope,
                    label: 'Job Scope & Technical Instructions',
                    hint:
                        'Include setbacks, floor requirements (G+2), vastu directions, beam guidelines, and specific '
                        'deliverables...',
                    maxLines: 3,
                  ),
                  FilePickField(
                    label: 'Admin Reference Documents (Site Photos, Sketches, CAD Templates, Survey)',
                    picked: _newDocs,
                    onPicked: (f) => setState(() => _newDocs = f),
                    existingUrls: [for (final f in _refDocs) f.fileUrl],
                    onRemoveExisting: (url) =>
                        setState(() => _refDocs = _refDocs.where((f) => f.fileUrl != url).toList()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Assign to Job Work Person / Draftsman": name + role tag (|| 'Job Worker').
class _WorkerField extends StatelessWidget {
  const _WorkerField({required this.workers, required this.loading, required this.value, required this.onChanged});
  final List<PlanningWorker> workers;
  final bool loading;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    PlanningWorker? selected;
    for (final w in workers) {
      if (w.id == value) selected = w;
    }
    return FormField<String>(
      key: ValueKey('worker-$value-${workers.length}'),
      initialValue: value,
      validator: (_) => value == null || value!.isEmpty ? 'Please select an assigned worker' : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: loading
            ? null
            : () async {
                final res = await showSearchPicker<PlanningWorker>(
                  context,
                  title: 'Choose Job Worker / Freelance Architect',
                  items: workers,
                  labelOf: (w) => w.fullName,
                  subtitleOf: (w) => w.roleName.isEmpty ? 'Job Worker' : w.roleName,
                  idOf: (w) => w.id,
                  selectedId: value,
                  allowClear: false,
                );
                if (res?.item != null) onChanged(res!.item!.id);
              },
        child: InputDecorator(
          isEmpty: selected == null && (value == null || value!.isEmpty),
          decoration: InputDecoration(
            labelText: 'Assign to Job Work Person / Draftsman *',
            hintText: 'Choose Job Worker / Freelance Architect',
            prefixIcon: const Icon(Icons.engineering_outlined, size: 20),
            errorText: state.errorText,
            suffixIcon: loading
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : const Icon(Icons.arrow_drop_down_rounded),
          ),
          child: selected == null
              ? Text(value ?? '', maxLines: 1, overflow: TextOverflow.ellipsis)
              : Row(
                  children: [
                    PlanningAvatar(selected.profileImage, size: 22),
                    const SizedBox(width: 8),
                    Flexible(child: Text(selected.fullName, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    const SizedBox(width: 6),
                    PlanningTag.of(selected.roleName.isEmpty ? 'Job Worker' : selected.roleName, 'blue'),
                  ],
                ),
        ),
      ),
    );
  }
}
