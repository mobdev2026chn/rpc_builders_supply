import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'planning_models.dart';
import 'planning_repository.dart';
import 'planning_widgets.dart';

class _OverviewData {
  _OverviewData(this.stats, this.leads, this.orders);
  final PlanningStats stats;
  final List<PlanningLead> leads;
  final List<WorkOrder> orders;
}

/// /staff/planning — the live web "Architect & Planning Services Hub" (E9):
/// four stat cards, three workspace cards and the five latest leads / work
/// orders (`limit: 5`).
class PlanningOverviewScreen extends StatefulWidget {
  const PlanningOverviewScreen({super.key});

  @override
  State<PlanningOverviewScreen> createState() => _PlanningOverviewScreenState();
}

class _PlanningOverviewScreenState extends State<PlanningOverviewScreen> {
  final _key = GlobalKey<AsyncBuilderState<_OverviewData>>();

  Future<_OverviewData> _load() async {
    final repo = PlanningRepository.of(context);
    final r = await Future.wait([repo.stats(), repo.leads(limit: 5), repo.workOrders(limit: 5)]);
    return _OverviewData(
      r[0] as PlanningStats,
      (r[1] as PlanningPage<PlanningLead>).items,
      (r[2] as PlanningPage<WorkOrder>).items,
    );
  }

  Future<void> _reload() async => _key.currentState?.reload();

  Future<void> _go(String route) async {
    final changed = await context.push<bool>(route);
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return RequireAccess(
      module: ModuleKeys.planning,
      title: 'Architect & Planning',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context) ? null : AppBar(
          title: const LiveTitle(Text('Architect & Planning')),
flexibleSpace: const AppBarSkyline(),
          actions: [IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh_rounded))],
        ),
        body: AsyncBuilder<_OverviewData>(
          key: _key,
          load: _load,
          builder: (context, d, reload) {
            final s = d.stats;
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
                children: [
                  const PlanningHeader(
                    'Architect & Planning Services Hub',
                    'Manage planning CRM leads, track client follow-ups, assign architectural tasks, and review '
                        'CAD/3D deliverables.',
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1890FF)),
                        onPressed: () => _go('/staff/planning/leads/new'),
                        icon: const Icon(Icons.person_add_alt_outlined, size: 18),
                        label: const Text('New Planning Lead'),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF722ED1)),
                        onPressed: () => _go('/staff/planning/work-orders/new'),
                        icon: const Icon(Icons.assignment_outlined, size: 18),
                        label: const Text('Assign Work Order'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  PlanningStatGrid(
                    cards: [
                      PlanningStatCard(
                        title: 'Total Planning Leads',
                        value: '${s.totalLeads}',
                        suffix: '(${s.newLeads} new)',
                        icon: Icons.person_add_alt_outlined,
                        color: const Color(0xFF1890FF),
                        onTap: () => _go('/staff/planning/leads'),
                        footer: _footer(context, 'Conversion Rate:', '${s.conversionRate}%', const Color(0xFF52C41A)),
                      ),
                      PlanningStatCard(
                        title: "Today's Scheduled Follow-ups",
                        value: '${s.todayFollowUps}',
                        icon: Icons.call_outlined,
                        color: const Color(0xFFFA8C16),
                        valueColor: s.todayFollowUps > 0 ? const Color(0xFFFA8C16) : null,
                        onTap: () => _go('/staff/planning/leads'),
                        footer: Text(
                          'Calls, WhatsApp & Site visits due today',
                          style: AppFonts.panel(size: 11.5, color: c.textMuted),
                        ),
                      ),
                      PlanningStatCard(
                        title: 'Active Job Work Orders',
                        value: '${s.activeWorks}',
                        suffix: '(${s.totalWorks} total)',
                        icon: Icons.assignment_outlined,
                        color: const Color(0xFF722ED1),
                        onTap: () => _go('/staff/planning/work-orders'),
                        footer: Text(
                          'Assigned & In Progress by Draftsmen',
                          style: AppFonts.panel(size: 11.5, color: c.textMuted),
                        ),
                      ),
                      PlanningStatCard(
                        title: 'Submitted for Review',
                        value: '${s.submittedWorks}',
                        icon: Icons.upload_file_outlined,
                        color: const Color(0xFF52C41A),
                        valueColor: s.submittedWorks > 0 ? const Color(0xFF52C41A) : null,
                        onTap: () => _go('/staff/planning/work-orders'),
                        footer: _footer(context, 'Revisions Pending:', '${s.revisionWorks}', const Color(0xFFFA8C16)),
                      ),
                    ],
                  ),
                  for (final (title, text, button, route, color) in const [
                    (
                      '📋 Planning CRM & Leads',
                      'Capture client inquiries, log call notes, schedule site visits, and convert to CAD jobs.',
                      'Open Leads Directory',
                      '/staff/planning/leads',
                      Color(0xFF096DD9),
                    ),
                    (
                      '🛠️ Work Orders & Admin Hub',
                      'Delegate drawings to draftsmen, attach sketches, set deadlines, and inspect finished files.',
                      'Manage Work Orders',
                      '/staff/planning/work-orders',
                      Color(0xFF722ED1),
                    ),
                    (
                      '📐 Job Worker Portal',
                      'Dedicated view for architects & draftsmen to download specs and submit finished deliverables.',
                      'Launch Worker Portal',
                      '/staff/planning/my-tasks',
                      Color(0xFF52C41A),
                    ),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PanelCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: color)),
                            const SizedBox(height: 4),
                            Text(text, style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.4)),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: color,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => _go(route),
                              icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                              label: Text(button),
                            ),
                          ],
                        ),
                      ),
                    ),
                  PanelSectionTitle(
                    'Recent Planning Leads',
                    trailing: TextButton(
                      onPressed: () => _go('/staff/planning/leads'),
                      child: Text('View All (${s.totalLeads})'),
                    ),
                  ),
                  if (d.leads.isEmpty)
                    const PanelCard(child: InlineEmptyText('No data'))
                  else
                    for (final l in d.leads)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _RecentLead(
                          lead: l,
                          onFollowUp: () async {
                            if (await logPlanningFollowUp(context, l)) _reload();
                          },
                        ),
                      ),
                  PanelSectionTitle(
                    'Recent Work Order Assignments',
                    trailing: TextButton(
                      onPressed: () => _go('/staff/planning/work-orders'),
                      child: Text('View All (${s.totalWorks})'),
                    ),
                  ),
                  if (d.orders.isEmpty)
                    const PanelCard(child: InlineEmptyText('No data'))
                  else
                    for (final w in d.orders)
                      Padding(padding: const EdgeInsets.only(bottom: 8), child: _RecentOrder(order: w)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, String label, String value, Color color) => Row(
    children: [
      Expanded(child: Text(label, style: AppFonts.panel(size: 11.5, color: context.panel.textMuted))),
      Text(value, style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: color)),
    ],
  );
}

/// "Recent Planning Leads" row: Lead #, client + phone, services, status, Follow Up.
class _RecentLead extends StatelessWidget {
  const _RecentLead({required this.lead, required this.onFollowUp});
  final PlanningLead lead;
  final VoidCallback onFollowUp;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final l = lead;
    final services = l.servicesRequired;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.leadNumber,
                        style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: const Color(0xFF1890FF)),
                      ),
                    ),
                    Flexible(child: PlanningTag.of(l.status, overviewLeadStatusColor(l.status))),
                  ],
                ),
                const SizedBox(height: 2),
                Text(l.clientName, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
                Text(l.phone, style: AppFonts.panel(size: 12, color: c.textMuted)),
                if (services.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final s in services.take(2)) PlanningTag.of(s, 'blue'),
                      if (services.length > 2) PlanningTag.of('+${services.length - 2}', 'default'),
                    ],
                  ),
                ],
              ],
            ),
          ),
          TextButton.icon(
            onPressed: onFollowUp,
            icon: const Icon(Icons.call_outlined, size: 16),
            label: const Text('Follow Up'),
          ),
        ],
      ),
    );
  }
}

/// "Recent Work Order Assignments" row: order #, project + job type, assigned
/// to, deadline, status.
class _RecentOrder extends StatelessWidget {
  const _RecentOrder({required this.order});
  final WorkOrder order;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final w = order;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  w.workOrderNumber,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: const Color(0xFF722ED1)),
                ),
              ),
              Flexible(child: PlanningTag.of(w.status, workStatusColorName(w.status, onHold: false))),
            ],
          ),
          const SizedBox(height: 2),
          Text(w.projectTitle, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
          Text(w.jobType, style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Assigned To: ${w.assignedWorkerName.isEmpty ? 'Unassigned' : w.assignedWorkerName}',
                  style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                ),
              ),
              Text(
                Fmt.date(w.deadline),
                style: AppFonts.panel(size: 12.5, color: w.deadlinePassed ? c.danger : c.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
