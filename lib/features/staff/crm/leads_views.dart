import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_widgets.dart';

// The Lead Management views of Leads.jsx besides Card: Table, Kanban
// (KanbanView, grouped by lead type) and Calendar (CalendarView → CrmCalendar).
// The leads they get are [leadListRecord]s (normalised like the web list).

/// Lead views of the web ViewSwitcher (LEAD_VIEWS) plus the page tabs
/// (Sales Ranking, Lead History) that are full pages on mobile.
enum LeadView { table, card, kanban, calendar, performance, history }

extension LeadViewInfo on LeadView {
  String get label => switch (this) {
    LeadView.table => 'Table',
    LeadView.card => 'Card',
    LeadView.kanban => 'Kanban',
    LeadView.calendar => 'Calendar',
    LeadView.performance => 'Sales Ranking',
    LeadView.history => 'Lead History',
  };

  IconData get icon => switch (this) {
    LeadView.table => Icons.table_rows_outlined,
    LeadView.card => Icons.grid_view_rounded,
    LeadView.kanban => Icons.view_kanban_outlined,
    LeadView.calendar => Icons.calendar_month_outlined,
    LeadView.performance => Icons.emoji_events_outlined,
    LeadView.history => Icons.history_rounded,
  };
}

/// KANBAN_TYPES / getLeadKanbanKey(leadType) of Leads.jsx.
const kanbanTypes = [('new', 'New', Color(0xFFEA580C)), ('existing', 'Existing', Color(0xFF2563EB))];

/// The web normalises leadType first (repeated enquiries count as existing).
String leadKanbanKey(CrmLead lead) => lead.isExisting ? 'existing' : 'new';

/// handleUpdateType of Leads.jsx: an existing lead never goes back to New.
const existingToNewBlocked = 'Existing leads cannot be moved back to New.';

/// The kanban drag-handle tooltip of an existing lead.
const existingStaysExisting = 'Existing leads cannot be moved back to New';
bool isKanbanMoveBlocked(CrmLead lead, String typeKey) => leadKanbanKey(lead) == 'existing' && typeKey == 'new';

// ─── Tags shared by the list views (Leads.jsx constants) ─────────────────────

/// SOURCE_COLORS of Leads.jsx (antd preset colours).
Color leadSourceTagColor(String source, {Color fallback = const Color(0xFF0891B2)}) =>
    switch (source.toLowerCase()) {
      'whatsapp' || 'direct' => const Color(0xFF16A34A),
      'website' => const Color(0xFFEA580C),
      'indiamart' => const Color(0xFF2563EB),
      'facebook' => const Color(0xFF1D4ED8),
      'referel' => const Color(0xFF7C3AED),
      _ => fallback,
    };

/// TYPE_COLORS of the lead card: new orange, existing blue, others default.
Color leadTypeTagColor(String type) => switch (type) {
  'new' => const Color(0xFFEA580C),
  'existing' => const Color(0xFF2563EB),
  _ => const Color(0xFF64748B),
};

/// STAGE_COLORS of Leads.jsx (unknown stages indigo, "Existing Lead" blue).
Color leadStageColor(String label) => switch (label) {
  'Existing Lead' => const Color(0xFF2563EB),
  'New Lead' => const Color(0xFF6366F1),
  'Contacted' => const Color(0xFF0284C7),
  'Qualified' => const Color(0xFF0D9488),
  'Proposal' => const Color(0xFFCA8A04),
  'Negotiation' => const Color(0xFFEA580C),
  'Won' => const Color(0xFF16A34A),
  'Lost' => const Color(0xFFDC2626),
  _ => const Color(0xFF6366F1),
};

/// getLeadAgentLabel of Leads.jsx: the agent's code (or id) of an agent lead.
String leadAgentTag(CrmLead l) {
  final a = l.raw['agent'];
  if (a is Map) return str(asJson(a), const ['agentId', '_id', 'id']);
  if (a is String && a.trim().isNotEmpty) return a.trim();
  return str(l.raw, const ['agentId']);
}

/// Agent lead as the table's Source column decides it (source, ref or name).
bool leadTableIsAgent(CrmLead l) {
  final a = l.raw['agent'];
  return l.sourceKey == 'agent' || (a != null && a != '' && a != false) || str(l.raw, const ['agentName']).isNotEmpty;
}

/// Agent lead as the card and kanban decide it (agent name or source).
bool leadCardIsAgent(CrmLead l) =>
    str(l.raw, const ['agentName', 'agent.agentName']).isNotEmpty || l.sourceKey == 'agent';

/// "🔄 Repeated" (+ the count when more than one repeat).
String leadRepeatedLabel(CrmLead l) => '🔄 Repeated${l.repeatCount > 1 ? ' (${l.repeatCount})' : ''}';

/// `convertToCustomer === 'yes'` (any case): the agent's conversion guarantee.
bool leadHasAgentGuarantee(CrmLead l) => l.convertToCustomer.toLowerCase() == 'yes';

/// Stage label of the table: an existing lead still at "New Lead" shows "Existing Lead".
String leadStageLabel(CrmLead l) => l.listLeadType == 'existing' && l.stage == 'New Lead' ? 'Existing Lead' : l.stage;

/// The place line of the list: district / city / location of the record.
String leadPlace(CrmLead l) => str(l.raw, const ['district', 'city', 'location']);

/// The card / kanban address line: shown unless empty, "—" or the same as
/// the district (or city). "WhatsApp (Address to be collected)" shows a tag.
String leadCardAddress(CrmLead l) {
  final a = str(l.raw, const ['address']);
  return a.isEmpty || a == '—' || a == str(l.raw, const ['district', 'city']) ? '' : a;
}

// ─── Table ───────────────────────────────────────────────────────────────────

class LeadsTableView extends StatelessWidget {
  const LeadsTableView({
    super.key,
    required this.rows,
    required this.onOpen,
    required this.menuOf,
    required this.idDescending,
    required this.onSortId,
    this.onActivate,
    this.trailing,
  });

  final List<CrmLead> rows;
  final ValueChanged<CrmLead> onOpen;

  /// The row's action menu, or null when the user has no action (the web shows "—").
  final Widget? Function(CrmLead lead) menuOf;
  final bool? idDescending;
  final VoidCallback onSortId;
  final ValueChanged<CrmLead>? onActivate;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final headStyle = AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: c.textSecondary, letterSpacing: 0.3);

    Widget headerCell(String label, double width, {Alignment alignment = Alignment.centerLeft}) => SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Align(
          alignment: alignment,
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: headStyle),
        ),
      ),
    );

    const wId = 138.0;
    const wCustomer = 175.0;
    const wLocation = 185.0;
    const wSource = 115.0;
    const wAssigned = 145.0;
    const wStage = 128.0;
    const wStatus = 96.0;
    const wActions = 64.0;
    const totalWidth = wId + wCustomer + wLocation + wSource + wAssigned + wStage + wStatus + wActions;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (trailing != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(alignment: Alignment.centerRight, child: trailing!),
          ),
        Container(
          decoration: BoxDecoration(
            color: c.bgCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  color: c.bgMuted,
                  child: Row(
                    children: [
                      SizedBox(
                        width: wId,
                        child: InkWell(
                          onTap: onSortId,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Lead ID', style: headStyle),
                                const SizedBox(width: 4),
                                Icon(
                                  idDescending == null
                                      ? Icons.unfold_more_rounded
                                      : (idDescending! ? Icons.arrow_downward : Icons.arrow_upward),
                                  size: 14,
                                  color: c.action,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      headerCell('CUSTOMER', wCustomer),
                      headerCell('LOCATION / ADDRESS', wLocation),
                      headerCell('SOURCE', wSource),
                      headerCell('ASSIGNED TO', wAssigned),
                      headerCell('STAGE', wStage),
                      headerCell('STATUS', wStatus),
                      headerCell('ACTIONS', wActions, alignment: Alignment.center),
                    ],
                  ),
                ),
                if (rows.isEmpty)
                  SizedBox(
                    width: totalWidth,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text('No data', style: AppFonts.panel(size: 13, color: c.textMuted)),
                      ),
                    ),
                  )
                else
                  for (final l in rows)
                    _tableRow(
                      context,
                      l,
                      wId: wId,
                      wCustomer: wCustomer,
                      wLocation: wLocation,
                      wSource: wSource,
                      wAssigned: wAssigned,
                      wStage: wStage,
                      wStatus: wStatus,
                      wActions: wActions,
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tableRow(
    BuildContext context,
    CrmLead l, {
    required double wId,
    required double wCustomer,
    required double wLocation,
    required double wSource,
    required double wAssigned,
    required double wStage,
    required double wStatus,
    required double wActions,
  }) {
    final c = context.panel;
    final small = AppFonts.panel(size: 12, color: c.textSecondary);
    Widget cell(double width, Widget child) => SizedBox(
      width: width,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9), child: child),
    );
    Widget text(String s, {TextStyle? style}) =>
        Text(s.isEmpty ? '—' : s, maxLines: 1, overflow: TextOverflow.ellipsis, style: style ?? small);

    final place = leadPlace(l);
    final rawAddress = str(l.raw, const ['address']);
    final address = rawAddress.isNotEmpty && rawAddress != '—' && rawAddress != place ? rawAddress : '';
    final whatsapp = l.raw['source'] == 'whatsapp';
    final addressPending = address == 'WhatsApp (Address to be collected)' || (whatsapp && address.isEmpty);
    final assignee = l.isAssigned ? l.assignedTo : '';
    final stage = leadStageLabel(l);
    final menu = menuOf(l);

    return InkWell(
      onTap: () => onOpen(l),
      child: Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            cell(wId, Align(alignment: Alignment.centerLeft, child: IdChip(l.leadId))),
            cell(
              wCustomer,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  text(
                    str(l.raw, const ['customerName']),
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  if (l.listLeadType == 'existing' || l.isRepeatLead || leadHasAgentGuarantee(l)) ...[
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 3,
                      runSpacing: 2,
                      children: [
                        if (leadHasAgentGuarantee(l))
                          const MiniTag('Guarantee', color: Color(0xFF16A34A)),
                        if (l.listLeadType == 'existing') const MiniTag('Lead Existed', color: Color(0xFF2563EB)),
                        if (l.isRepeatLead) MiniTag(leadRepeatedLabel(l), color: const Color(0xFF7C3AED)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            cell(
              wLocation,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  text(
                    place.isNotEmpty && place != '—' ? place : (whatsapp ? 'WhatsApp Inquiry' : '—'),
                    style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                  if (addressPending) ...[
                    const SizedBox(height: 2),
                    MiniTag('Address to be collected', color: c.warning),
                  ] else if (address.isNotEmpty)
                    text(address, style: AppFonts.panel(size: 11, color: c.textMuted)),
                ],
              ),
            ),
            cell(
              wSource,
              Align(
                alignment: Alignment.centerLeft,
                child: leadTableIsAgent(l)
                    ? MiniTag(
                        leadAgentTag(l).isEmpty ? 'Agent' : leadAgentTag(l),
                        color: const Color(0xFF0891B2),
                        icon: Icons.person_outline_rounded,
                      )
                    : MiniTag(
                        l.isReferral ? 'Referral' : _capitalize(l.sourceKey),
                        color: leadSourceTagColor(l.sourceKey, fallback: const Color(0xFF2563EB)),
                      ),
              ),
            ),
            cell(
              wAssigned,
              assignee.isNotEmpty
                  ? Row(
                      children: [
                        InitialsAvatar(assignee, size: 20, color: const Color(0xFF0284C7)),
                        const SizedBox(width: 6),
                        Expanded(child: text(assignee)),
                      ],
                    )
                  : text(
                      'Unassigned',
                      style: AppFonts.panel(size: 12, color: c.textMuted).copyWith(fontStyle: FontStyle.italic),
                    ),
            ),
            cell(wStage, Align(alignment: Alignment.centerLeft, child: Pill(stage, color: leadStageColor(stage), dense: true))),
            cell(
              wStatus,
              Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  onTap: l.isActive || onActivate == null ? null : () => onActivate!(l),
                  borderRadius: BorderRadius.circular(99),
                  child: Pill(
                    l.isActive ? 'Active' : 'Inactive',
                    color: l.isActive ? c.success : c.danger,
                    dense: true,
                  ),
                ),
              ),
            ),
            SizedBox(
              width: wActions,
              child: Center(
                child: menu ?? Text('—', style: AppFonts.panel(size: 12, color: c.textMuted)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CSS `text-transform: capitalize` of the web source tag.
String _capitalize(String s) =>
    s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

// ─── Kanban (columns by lead type) ───────────────────────────────────────────

class LeadsKanbanView extends StatefulWidget {
  const LeadsKanbanView({
    super.key,
    required this.leads,
    required this.canUpdate,
    required this.onOpen,
    required this.onMove,
    required this.menuOf,
    this.onActivate,
  });

  final List<CrmLead> leads;
  final bool canUpdate;
  final ValueChanged<CrmLead> onOpen;
  final Future<void> Function(CrmLead lead, String typeKey) onMove;
  final Widget? Function(CrmLead lead) menuOf;
  final ValueChanged<CrmLead>? onActivate;

  @override
  State<LeadsKanbanView> createState() => _LeadsKanbanViewState();
}

class _LeadsKanbanViewState extends State<LeadsKanbanView> {
  final Map<String, int> _shown = {};

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width * 0.82).clamp(260.0, 340.0);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final col in kanbanTypes) ...[
            SizedBox(width: width, child: _column(col)),
            const SizedBox(width: 12),
          ],
        ],
      ),
    );
  }

  Widget _column((String, String, Color) col) {
    final c = context.panel;
    final (key, label, color) = col;
    final items = widget.leads.where((l) => leadKanbanKey(l) == key).toList();
    final shown = _shown[key] ?? 30;
    return Container(
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border(top: BorderSide(color: color, width: 3)),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                label,
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: color),
              ),
              const SizedBox(width: 8),
              MiniTag('${items.length}', color: color),
            ],
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text('No leads', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
              ),
            ),
          for (final l in items.take(shown))
            Padding(padding: const EdgeInsets.only(bottom: 8), child: _card(l)),
          if (items.length > shown)
            TextButton(
              onPressed: () => setState(() => _shown[key] = shown + 30),
              child: Text('Show more (${items.length - shown})'),
            ),
        ],
      ),
    );
  }

  Widget _card(CrmLead l) {
    final c = context.panel;
    final key = leadKanbanKey(l);
    final rowStyle = AppFonts.panel(size: 12, color: c.textSecondary);
    return PanelCard(
      onTap: () => widget.onOpen(l),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(l.leadId, style: AppFonts.mono(size: 11, color: c.action)),
                  ],
                ),
              ),
              ?widget.menuOf(l),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              if (l.listLeadType == 'existing') const MiniTag('Lead Existed', color: Color(0xFF2563EB)),
              if (l.isRepeatLead) MiniTag(leadRepeatedLabel(l), color: const Color(0xFF7C3AED)),
              InkWell(
                onTap: !widget.canUpdate
                    ? null
                    : l.isActive
                    ? () => showSnack(
                        context,
                        'Active leads become inactive automatically when they have no activity within the CRM '
                        'lead inactivity days limit.',
                      )
                    : (widget.onActivate == null ? null : () => widget.onActivate!(l)),
                child: MiniTag(l.isActive ? 'Active' : 'Inactive', color: l.isActive ? c.success : c.danger),
              ),
              if (leadCardIsAgent(l))
                MiniTag(
                  leadAgentTag(l).isEmpty ? 'Agent' : leadAgentTag(l),
                  color: const Color(0xFF0891B2),
                  icon: Icons.person_outline_rounded,
                )
              else
                MiniTag(l.sourceKey, color: leadSourceTagColor(l.sourceKey)),
            ],
          ),
          const SizedBox(height: 6),
          if (l.mobile.isNotEmpty)
            Row(
              children: [
                const Icon(RpcIcons.call, size: 12, color: Color(0xFF16A34A)),
                const SizedBox(width: 4),
                Text(l.mobile, style: rowStyle),
              ],
            ),
          if (leadPlace(l).isNotEmpty && leadPlace(l) != '—')
            Row(
              children: [
                const Icon(Icons.location_on_outlined, size: 12, color: Color(0xFFEA580C)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(leadPlace(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: rowStyle),
                ),
              ],
            ),
          if (leadCardAddress(l).isNotEmpty)
            Row(
              children: [
                Icon(Icons.location_on_outlined, size: 12, color: c.textMuted),
                const SizedBox(width: 4),
                Expanded(
                  child: leadCardAddress(l) == 'WhatsApp (Address to be collected)'
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: MiniTag('Address to be collected', color: c.warning),
                        )
                      : Text(leadCardAddress(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: rowStyle),
                ),
              ],
            ),
          // Mobile stand-in for the web's drag between columns (only with
          // update permission); the web's drag-handle tooltip explains why
          // existing leads stay put.
          if (widget.canUpdate) ...[
            const SizedBox(height: 4),
            Tooltip(
              message: key == 'existing' ? existingStaysExisting : 'Drag to move to Existing',
              child: Row(
                children: [
                  Text('Move to', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButton<String>(
                      value: key,
                      isExpanded: true,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                      dropdownColor: c.bgCard,
                      items: [
                        for (final t in kanbanTypes)
                          DropdownMenuItem(
                            value: t.$1,
                            enabled: !isKanbanMoveBlocked(l, t.$1),
                            child: Text(
                              t.$2,
                              style: AppFonts.panel(
                                size: 12.5,
                                color: isKanbanMoveBlocked(l, t.$1) ? c.textSubtle : t.$3,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null && v != key) widget.onMove(l, v);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Calendar (CrmCalendar: follow-ups + birthdays) ──────────────────────────

class _CalEvent {
  const _CalEvent(this.lead, this.label, this.color, {this.birthday = false});
  final CrmLead lead;
  final String label;
  final Color color;
  final bool birthday;

  /// `shortLabel` of the web event: the customer name.
  String get shortLabel => str(lead.raw, const ['customerName'], 'Lead');
}

class LeadsCalendarView extends StatefulWidget {
  const LeadsCalendarView({super.key, required this.leads, required this.onOpen});
  final List<CrmLead> leads;
  final ValueChanged<CrmLead> onOpen;

  @override
  State<LeadsCalendarView> createState() => _LeadsCalendarViewState();
}

class _LeadsCalendarViewState extends State<LeadsCalendarView> {
  final _today = DateTime.now();
  late DateTime _month = DateTime(_today.year, _today.month);
  late DateTime _selected = DateTime(_today.year, _today.month, _today.day);
  bool _yearView = false;

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// parseMonthDay(dob): YYYY-MM-DD, DD-MM-YYYY or any parseable date.
  static (int, int)? _monthDay(String dob) {
    final raw = dob.trim();
    var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(raw);
    if (m != null) return (int.parse(m[2]!), int.parse(m[3]!));
    m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})').firstMatch(raw);
    if (m != null) return (int.parse(m[2]!), int.parse(m[1]!));
    final d = DateTime.tryParse(raw);
    return d == null ? null : (d.toLocal().month, d.toLocal().day);
  }

  /// Events per "YYYY-MM-DD" for [year] (birthdays repeat every year).
  Map<String, List<_CalEvent>> _events(int year) {
    final map = <String, List<_CalEvent>>{};
    for (final l in widget.leads) {
      final fu = str(l.raw, const ['followUpDate']);
      if (fu.length >= 10) {
        map
            .putIfAbsent(fu.substring(0, 10), () => [])
            .add(_CalEvent(l, str(l.raw, const ['customerName'], 'Lead'), leadStageColor(l.stage)));
      }
      final dob = str(l.raw, const ['dob']);
      final md = dob.isEmpty ? null : _monthDay(dob);
      if (md != null) {
        for (final y in [year - 1, year, year + 1]) {
          map
              .putIfAbsent(_key(DateTime(y, md.$1, md.$2)), () => [])
              .add(
                _CalEvent(
                  l,
                  '${str(l.raw, const ['customerName'], 'Lead')} (Birthday)',
                  const Color(0xFFEC4899),
                  birthday: true,
                ),
              );
        }
      }
    }
    for (final list in map.values) {
      list.sort((a, b) => a.birthday == b.birthday ? 0 : (a.birthday ? -1 : 1));
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final events = _events(_month.year);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelCard(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: _yearView ? 'Previous year' : 'Previous month',
                      onPressed: () => setState(
                        () => _month = _yearView
                            ? DateTime(_month.year - 1, _month.month)
                            : DateTime(_month.year, _month.month - 1),
                      ),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Text(
                        _yearView ? '${_month.year}' : DateFormat('MMMM yyyy').format(_month),
                        textAlign: TextAlign.center,
                        style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    IconButton(
                      tooltip: _yearView ? 'Next year' : 'Next month',
                      onPressed: () => setState(
                        () => _month = _yearView
                            ? DateTime(_month.year + 1, _month.month)
                            : DateTime(_month.year, _month.month + 1),
                      ),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: const [
                        ButtonSegment(value: false, label: Text('Month')),
                        ButtonSegment(value: true, label: Text('Year')),
                      ],
                      selected: {_yearView},
                      onSelectionChanged: (s) => setState(() => _yearView = s.first),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_yearView) _yearGrid(events) else _monthGrid(events),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              for (final (label, color) in const [
                ('New Lead', Color(0xFF6366F1)),
                ('Contacted', Color(0xFF0284C7)),
                ('Qualified', Color(0xFF0D9488)),
                ('Proposal', Color(0xFFCA8A04)),
                ('Won', Color(0xFF16A34A)),
                ('Lost', Color(0xFFDC2626)),
                ('🎉 Birthday (DOB)', Color(0xFFEC4899)),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 4),
                    Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  ],
                ),
            ],
          ),
          // The web's day-events modal: a birthday banner, then each event
          // (dot or 🎂, the "Lead" tag, the label) with "View".
          if (!_yearView && (events[_key(_selected)] ?? const <_CalEvent>[]).isNotEmpty) ...[
            PanelSectionTitle(DateFormat('MMMM d, yyyy').format(_selected)),
            ...() {
              final list = events[_key(_selected)]!;
              final birthdays = list.where((e) => e.birthday).toList();
              return [
                if (birthdays.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PanelCard(
                      child: Row(
                        children: [
                          const Text('🎉', style: TextStyle(fontSize: 24)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Birthday Celebration!',
                                  style: AppFonts.panel(
                                    size: 14,
                                    weight: FontWeight.w700,
                                    color: const Color(0xFFF43F5E),
                                  ),
                                ),
                                Text(
                                  birthdays.map((e) => e.shortLabel).join(', '),
                                  style: AppFonts.panel(size: 13, color: c.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                for (final e in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: PanelCard(
                      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                      child: Row(
                        children: [
                          if (e.birthday)
                            const Text('🎂', style: TextStyle(fontSize: 16))
                          else
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(color: e.color, shape: BoxShape.circle),
                            ),
                          const SizedBox(width: 8),
                          const MiniTag('Lead', color: Color(0xFF7C3AED)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              e.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                            ),
                          ),
                          TextButton(onPressed: () => widget.onOpen(e.lead), child: const Text('View')),
                        ],
                      ),
                    ),
                  ),
              ];
            }(),
          ],
        ],
      ),
    );
  }

  Widget _monthGrid(Map<String, List<_CalEvent>> events) {
    final c = context.panel;
    final first = DateTime(_month.year, _month.month);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = first.weekday % 7; // 0 = Sunday, like the web grid
    final total = ((lead + daysInMonth) / 7).ceil() * 7;
    final todayKey = _key(_today);
    return Column(
      children: [
        Row(
          children: [
            for (final d in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'])
              Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textMuted),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < total ~/ 7; w++)
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: () {
                    final date = DateTime(_month.year, _month.month, w * 7 + i - lead + 1);
                    final inMonth = date.month == _month.month;
                    final key = _key(date);
                    final list = events[key] ?? const <_CalEvent>[];
                    final selected = key == _key(_selected);
                    return InkWell(
                      onTap: () => setState(() {
                        _selected = date;
                        if (!inMonth) _month = DateTime(date.year, date.month);
                      }),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 50,
                        margin: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(
                          color: selected ? c.actionSoft : null,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: key == todayKey ? c.action : c.borderSubtle),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${date.day}',
                              style: AppFonts.panel(
                                size: 12.5,
                                weight: key == todayKey ? FontWeight.w800 : FontWeight.w500,
                                color: inMonth ? c.textPrimary : c.textSubtle,
                              ),
                            ),
                            const SizedBox(height: 3),
                            if (list.isNotEmpty)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (final e in list.take(3))
                                    Container(
                                      width: 6,
                                      height: 6,
                                      margin: const EdgeInsets.symmetric(horizontal: 1),
                                      decoration: BoxDecoration(color: e.color, shape: BoxShape.circle),
                                    ),
                                  if (list.length > 3)
                                    Text(
                                      '+${list.length - 3}',
                                      style: AppFonts.panel(size: 8.5, color: c.textMuted),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    );
                  }(),
                ),
            ],
          ),
      ],
    );
  }

  Widget _yearGrid(Map<String, List<_CalEvent>> events) {
    final c = context.panel;
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.6,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [
        for (var m = 1; m <= 12; m++)
          () {
            final prefix = '${_month.year}-${m.toString().padLeft(2, '0')}-';
            final count = events.entries
                .where((e) => e.key.startsWith(prefix))
                .fold<int>(0, (s, e) => s + e.value.length);
            return InkWell(
              onTap: () => setState(() {
                _month = DateTime(_month.year, m);
                _yearView = false;
              }),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      DateFormat('MMM').format(DateTime(_month.year, m)),
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    // H1 shows the count only for months with events.
                    if (count > 0)
                      Text(
                        '$count event${count == 1 ? '' : 's'}',
                        style: AppFonts.panel(size: 11, color: c.textMuted),
                      ),
                  ],
                ),
              ),
            );
          }(),
      ],
    );
  }
}
