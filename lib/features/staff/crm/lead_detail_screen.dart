import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'activities_screens.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';
import 'lead_actions.dart';
import 'matched_vendors.dart';

// Lead detail — live web UZe (erp/crm-sales/leads/:id): header actions
// Convert / Mark Active / Create RFQ / Edit / Delete and the tabs Overview,
// RFQs, Matched Vendors, Tasks, Notes and Activity Logs. The live page has no
// stage pipeline, staff assignment or follow-ups tab (its follow-up, reminder,
// edit and vendor-negotiation modals are never opened).

const _green = Color(0xFF16A34A);
const _red = Color(0xFFDC2626);
const _orange = Color(0xFFEA580C);
const _gold = Color(0xFFCA8A04);
const _cyan = Color(0xFF0891B2);
const _purple = Color(0xFF7E22CE);
const _blue = Color(0xFF2563EB);

/// The values the web lead detail derives from the lead (UZe's useMemos),
/// ported as pure functions.
class LeadDetailData {
  LeadDetailData._();

  static const whatsappPending = 'WhatsApp (Address to be collected)';

  /// `Nn`: the lead is flagged converted, or a customer carries its lead code / id.
  static bool isConverted(Json lead, List<Json> customers) {
    if (lead['isConverted'] == true) return true;
    final code = str(lead, const ['leadId']);
    final id = str(lead, const ['_id', 'id']);
    return customers.any((c) {
      final k = str(c, const ['leadId']);
      return k.isNotEmpty && ((code.isNotEmpty && k == code) || (id.isNotEmpty && k == id));
    });
  }

  /// `nn`: RFQs whose `leadId` is the lead's code or Mongo id (case-insensitive).
  static List<Json> linkedRfqs(Json lead, List<Json> rfqs) {
    final keys = {
      for (final k in [str(lead, const ['leadId']), str(lead, const ['_id']), str(lead, const ['id'])])
        if (k.isNotEmpty) k.toLowerCase(),
    };
    return rfqs.where((r) {
      final k = str(r, const ['leadId']).toLowerCase();
      return k.isNotEmpty && keys.contains(k);
    }).toList();
  }

  /// `Sn`: whole days since the lead was created while `assignedTo` is empty;
  /// null once a staff name is set.
  static int? daysUnassigned(Json lead, {DateTime? now}) {
    if (str(lead, const ['assignedTo']).isNotEmpty) return null;
    final at = now ?? DateTime.now();
    final from = dateOrNull(lead, const ['createdAt']) ?? parseLooseDate(str(lead, const ['leadDate'])) ?? at;
    return at.difference(from).inDays;
  }

  /// `bn`: repeated IndiaMART enquiries count as existing, otherwise the raw
  /// lead type lower-cased (default `new`).
  static String leadType(Json lead) {
    final logs = asJsonList(lead['activityLogs']);
    final indiamart = logs.where((l) => str(l, const ['action']).toLowerCase().contains('indiamart')).length;
    if (indiamart > 1 || lead['isRepeatLead'] == true || numOr(lead, const ['repeatCount']) > 0) return 'existing';
    final t = str(lead, const ['leadType']);
    return t.isEmpty ? 'new' : t.toLowerCase();
  }

  /// CSS `text-transform: capitalize`.
  static String capitalize(String s) =>
      s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

  /// `Cn`: the first requirement-like text, else the note contents, else a
  /// placeholder.
  static String requirement(Json lead) {
    for (final k in const ['requirement', 'requirements', 'remarks', 'description', 'notes']) {
      final v = lead[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    final notes = lead['notes'];
    if (notes is List) {
      final parts = [
        for (final n in notes)
          if (n is String) n.trim() else if (n is Map && n['content'] is String) (n['content'] as String).trim(),
      ].where((s) => s.isNotEmpty).toList();
      if (parts.isNotEmpty) return parts.join('\n\n');
    }
    return 'No specific notes recorded.';
  }

  /// The web's normalised `address`: address / deliveryAddress / street, or
  /// for WhatsApp leads "`district`, Tamil Nadu" / the pending placeholder.
  static String address(Json lead) {
    final a = str(lead, const ['address', 'deliveryAddress', 'street']);
    if (a.isNotEmpty) return a;
    if (lead['source'] == 'whatsapp') {
      final d = str(lead, const ['district']);
      return d.isNotEmpty ? '$d, Tamil Nadu' : whatsappPending;
    }
    return '';
  }

  /// Follow-up Date cell: date and time when the stored value has a time.
  static String followUp(Json lead) {
    final raw = str(lead, const ['followUpDateTime', 'followUpDate']);
    if (raw.isEmpty) return 'Not scheduled';
    final d = parseLooseDate(raw);
    if (d == null) return raw;
    return raw.contains(':') ? Fmt.dateTime(d) : Fmt.date(d);
  }

  /// Lead Created Date: leadDate (else createdAt) + time from createdAt (web LeadDetail.jsx).
  static String createdDate(Json lead) {
    final date = parseLooseDate(str(lead, const ['leadDate'])) ?? dateOrNull(lead, const ['createdAt']);
    if (date == null) return '—';
    final datePart = Fmt.date(date);
    final createdAt = dateOrNull(lead, const ['createdAt']);
    if (createdAt != null) return '$datePart, ${Fmt.time(createdAt)}';
    final leadRaw = str(lead, const ['leadDate']);
    if (leadRaw.contains(':')) return '$datePart, ${Fmt.time(date)}';
    return datePart;
  }

  /// Customer / Company Name: company, profession or the IndiaMART buyer company.
  static String company(Json lead) => str(lead, const ['company', 'leadProfession', 'indiamart.senderCompany']);

  /// District / City: district, city or location.
  static String district(Json lead) => str(lead, const ['district', 'city', 'location']);

  /// Lead Source cell: agent leads show the agent code (agent.agentId,
  /// agentId, or the code of the agent found by id), the rest the raw source
  /// upper-cased (default WEBSITE).
  static ({bool agent, String label}) source(Json lead, List<Json> agents) {
    final ref = lead['agent'];
    final agent = ref is Map ? asJson(ref) : const <String, dynamic>{};
    final isAgent =
        str(lead, const ['agentName']).isNotEmpty ||
        str(agent, const ['agentName']).isNotEmpty ||
        lead['source'] == 'agent';
    if (!isAgent) {
      final s = str(lead, const ['source']);
      return (agent: false, label: (s.isEmpty ? 'Website' : s).toUpperCase());
    }
    var code = str(agent, const ['agentId']);
    if (code.isEmpty) code = str(lead, const ['agentId']);
    if (code.isEmpty) {
      final id = idOf(ref);
      final found = id.isEmpty ? null : agents.where((a) => idOf(a) == id).firstOrNull;
      code = found == null ? '' : str(found, const ['agentId']);
    }
    return (agent: true, label: code.isEmpty ? 'Agent' : code);
  }

  /// Whether the source label needs the agents list (an agent lead whose
  /// reference carries no code).
  static bool needsAgentLookup(Json lead) {
    final s = source(lead, const []);
    return s.agent && s.label == 'Agent' && idOf(lead['agent']).isNotEmpty;
  }

  /// "Lead Priority" (the web hides `-`).
  static String priority(Json lead) {
    final p = str(lead, const ['priority']);
    return p == '-' ? '' : p;
  }

  static Color priorityColor(String p) => switch (p) {
    'Urgent' => _red,
    'High' => _orange,
    'Low' => _green,
    _ => _gold,
  };

  /// Assigned Staff shows a name unless empty or an `Agent: …` placeholder.
  static bool hasStaff(Json lead) {
    final a = str(lead, const ['assignedTo']);
    return a.isNotEmpty && !a.startsWith('Agent: ');
  }

  /// `En`: super admin, or a system / super-admin role or designation.
  static bool isAdmin(Json user, {required bool isSuperAdmin}) {
    if (isSuperAdmin || user['isSuperAdmin'] == true) return true;
    final role = user['role'];
    if (role is Map && role['isSystem'] == true) return true;
    final roleName = str(role is Map ? asJson(role) : const <String, dynamic>{}, const ['name']);
    return (roleName.isNotEmpty ? roleName : str(user, const ['roleName'])).toLowerCase().contains('superadmin') ||
        str(user, const ['designation']).toLowerCase().contains('superadmin');
  }

  /// `On` (canManageFollowupsNotes): the lead has an assignee and the user is
  /// an administrator or that assignee (full name, name or email).
  static bool canManage(Json lead, Json user, {required bool isSuperAdmin}) {
    final assigned = str(lead, const ['assignedTo']).toLowerCase();
    if (assigned.isEmpty) return false;
    if (isAdmin(user, isSuperAdmin: isSuperAdmin)) return true;
    for (final k in const ['fullName', 'name', 'email']) {
      final v = str(user, [k]).toLowerCase();
      if (v.isNotEmpty && v == assigned) return true;
    }
    return false;
  }

  /// The info / warning alert of the Tasks and Notes tabs ([what]:
  /// `reminders` / `notes`), null when the user can manage them.
  static String? manageAlert(Json lead, {required bool canManage, required String what}) {
    final assigned = str(lead, const ['assignedTo']);
    if (assigned.isEmpty) {
      return 'This lead is currently unassigned. Please assign a Sales and Purchase staff member to enable '
          'follow-ups, reminders, and notes.';
    }
    if (canManage) return null;
    return 'This lead is assigned to $assigned. Only $assigned or an administrator can manage $what.';
  }

  /// Notes as the web lists them: only an array counts; plain strings are
  /// attributed to the assignee.
  static List<LeadNote> notes(Json lead) {
    final v = lead['notes'];
    if (v is! List) return const [];
    final author = str(lead, const ['assignedTo'], 'Staff');
    return [
      for (final n in v)
        if (n is Map) LeadNote(asJson(n)) else if (n is String) LeadNote({'content': n, 'author': author}),
    ];
  }

  /// Due text of a task row: `date` with its time when it has one.
  static String reminderDue(Json reminder) {
    final raw = str(reminder, const ['date']);
    if (raw.isEmpty) return 'Not set';
    final d = parseLooseDate(raw);
    if (d == null) return raw;
    return raw.contains(':') ? Fmt.dateTime(d) : Fmt.date(d);
  }

  /// Convert is blocked until staff is assigned, except referral / agent leads.
  static bool convertNeedsStaff(Json lead) {
    final s = lead['source'];
    final agent = lead['agent'];
    final exempt =
        s == 'referel' ||
        s == 'referral' ||
        agent is Map ||
        (agent is String && agent.isNotEmpty) ||
        str(lead, const ['agentName']).isNotEmpty;
    return !exempt && str(lead, const ['assignedTo']).isEmpty;
  }
}

class LeadDetailScreen extends StatefulWidget {
  const LeadDetailScreen({super.key, required this.leadId, this.initial, this.initialTab});
  final String leadId;
  final CrmLead? initial;

  /// The `?tab=` of a link, e.g. `reminders` from a notification's "View Lead".
  final String? initialTab;

  @override
  State<LeadDetailScreen> createState() => _LeadDetailScreenState();
}

class _LeadDetailScreenState extends State<LeadDetailScreen> {
  CrmLead? _lead;
  Object? _error;
  bool _loading = true;
  bool _changed = false;
  List<Json>? _rfqs;
  Object? _rfqError;
  int? _vendorCount;
  List<Json> _customers = const [];
  List<Json> _agents = const [];

  @override
  void initState() {
    super.initState();
    _lead = widget.initial;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final lead = await CrmCoreRepository.of(context).lead(widget.leadId);
      if (!mounted) return;
      setState(() {
        _lead = lead;
        _error = null;
      });
      _loadRelated(lead);
    } catch (e) {
      if (!mounted) return;
      if (_lead != null && widget.initial == null) {
        showErrorSnack(context, e);
      } else {
        setState(() {
          _error = e;
          if (widget.initial != null) _lead = null;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// What the web page loads beside the lead: RFQs (tab + badge), matched
  /// vendors (badge), customers (converted check) and agents (source code).
  Future<void> _loadRelated(CrmLead lead) async {
    final repo = CrmCoreRepository.of(context);
    try {
      final rfqs = await repo.rfqs();
      if (mounted) {
        setState(() {
          _rfqs = rfqs;
          _rfqError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _rfqError = e);
    }
    try {
      final customers = await repo.customers();
      if (mounted) setState(() => _customers = customers);
    } catch (_) {}
    if (LeadDetailData.needsAgentLookup(lead.raw) && _agents.isEmpty) {
      try {
        final agents = await repo.allAgents();
        if (mounted) setState(() => _agents = agents);
      } catch (_) {}
    }
    try {
      final vendors = await repo.vendors();
      final matched = defaultMatchedVendors(VendorMatchHost.lead, lead.raw, vendors);
      if (mounted) setState(() => _vendorCount = matched.length);
    } catch (_) {}
  }

  bool get _converted => _lead != null && LeadDetailData.isConverted(_lead!.raw, _customers);

  List<Json> get _linkedRfqs => _lead == null ? const [] : LeadDetailData.linkedRfqs(_lead!.raw, _rfqs ?? const []);

  /// The user name the web sends as `performedBy` (fullName / name / email, else Admin).
  String _performer(LeadPerms perms) {
    final n = str(perms.scope.user.raw, const ['fullName', 'name', 'email']);
    return n.isEmpty ? 'Admin' : n;
  }

  bool _canManage(CrmLead lead, LeadPerms perms) =>
      LeadDetailData.canManage(lead.raw, perms.scope.user.raw, isSuperAdmin: perms.scope.isSuperAdmin);

  /// Web assignVendor (Matched Vendors "Assign"): PUT the lead with the
  /// vendor's company name and id.
  Future<void> assignVendor(CrmLead lead, Json vendor) async {
    final name = str(vendor, const ['companyName', 'name']);
    final id = str(vendor, const ['id', '_id']);
    await _mutate(
      () => CrmCoreRepository.of(context).updateLead(lead.id, {
        'assignedVendor': name,
        'assignedVendorId': ?(id.isEmpty ? null : id),
      }),
      'Vendor "$name" assigned to lead successfully!',
    );
  }

  /// Runs a mutation, then marks the list stale and reloads.
  Future<void> _mutate(Future<void> Function() action, String success) async {
    final ok = await runAction(context, action, success: success);
    if (ok) {
      _changed = true;
      await _load();
    }
  }

  void _close([bool? result]) => Navigator.of(context).pop(result ?? _changed);

  @override
  Widget build(BuildContext context) {
    return CrmPageGate(
      module: ModuleKeys.crm,
      submodule: 'leads',
      page: 'leads-detail',
      title: 'Lead',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: _content(),
      ),
    );
  }

  Widget _content() {
    final lead = _lead;
    if (lead == null) {
      final code = _error is ApiException ? (_error as ApiException).statusCode : null;
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Lead Details')), flexibleSpace: const AppBarSkyline()),
        body: _loading
            ? const LoadingView()
            // The web looks the lead up in its (scoped) list: a missing or
            // out-of-scope lead shows the same not-found state.
            : code == 404 || code == 403
            ? MessageView(
                icon: Icons.person_off_outlined,
                title: 'Lead not found',
                message: 'Lead not found or has been converted to a Customer.',
                actionLabel: 'Back to Leads',
                onAction: _close,
              )
            : MessageView.error(_error ?? 'Error', onRetry: _load),
      );
    }
    final perms = LeadPerms.of(context);
    final c = context.panel;
    final rfqCount = _linkedRfqs.length;
    final tasks = asJsonList(lead.raw['reminders']).length;
    final notes = LeadDetailData.notes(lead.raw).length;
    String badge(String label, int? n) => n == null || n == 0 ? label : '$label ($n)';
    final tabs = <(String, Widget)>[
      ('Overview', _OverviewTab(lead: lead, perms: perms, host: this)),
      (badge('RFQs', rfqCount), _RfqsTab(lead: lead, perms: perms, host: this)),
      (
        badge('Matched Vendors', _vendorCount),
        MatchedVendorsView(
          host: VendorMatchHost.lead,
          entity: lead.raw,
          assignedVendor: lead.assignedVendor,
          onAssign: perms.canUpdate ? (v) => assignVendor(lead, v) : null,
        ),
      ),
      (badge('Tasks', tasks), _TasksTab(lead: lead, perms: perms, host: this)),
      (badge('Notes', notes), _NotesTab(lead: lead, perms: perms, host: this)),
      ('Activity Logs', _LogsTab(lead: lead, onRefresh: _load)),
    ];
    // Web tab keys; `reminders` (notification links) opens Tasks.
    final initialIndex = switch (widget.initialTab?.toLowerCase()) {
      'rfqs' => 1,
      'matchedvendors' || 'matched-vendors' || 'vendors' => 2,
      'tasks' || 'reminders' => 3,
      'notes' => 4,
      'activitylogs' || 'activity-logs' || 'logs' || 'activity' => 5,
      _ => 0,
    };
    return DefaultTabController(
      length: tabs.length,
      initialIndex: initialIndex,
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_title(lead), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(lead.leadId, style: AppFonts.mono(size: 11.5, color: c.action)),
              ],
            ),
          ),
flexibleSpace: const AppBarSkyline(),
          actions: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            if (perms.canUpdate)
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final saved = await context.push<bool>('/staff/leads/${lead.id}/edit', extra: lead);
                  if (saved == true) {
                    _changed = true;
                    _load();
                  }
                },
              ),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) => _menu(v, lead, perms),
              itemBuilder: (_) => [
                if (perms.canConvert) PopupMenuItem(value: 'convert', child: Text(_convertLabel(lead))),
                if (perms.canUpdate && !lead.isActive)
                  const PopupMenuItem(value: 'active', child: Text('Mark Active')),
                if (perms.canCreateRfq && !lead.isConverted)
                  const PopupMenuItem(value: 'rfq', child: Text('Create RFQ')),
                const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
                if (perms.canDelete) const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: c.action,
            labelColor: c.action,
            unselectedLabelColor: c.textMuted,
            tabs: [for (final t in tabs) Tab(text: t.$1)],
          ),
        ),
        body: TabBarView(children: [for (final t in tabs) t.$2]),
      ),
    );
  }

  String _title(CrmLead lead) => str(lead.raw, const ['customerName'], 'Lead Details');

  String _convertLabel(CrmLead lead) => _converted
      ? 'Converted into Customer'
      : (!lead.isActive ? 'Convert (Mark Active First)' : 'Convert into Customer');

  Future<void> _menu(String v, CrmLead lead, LeadPerms perms) async {
    switch (v) {
      case 'active':
        await markActive(lead, perms);
      case 'convert':
        await convert(lead, perms);
      case 'rfq':
        await createRfq(lead);
      case 'refresh':
        await _load();
      case 'delete':
        if (await deleteLeadFlow(context, lead) && mounted) _close(true);
    }
  }

  /// "Create RFQ" — opens the RFQ module's create page with this lead
  /// pre-selected (web: customer-rfq/new with state.lead).
  Future<void> createRfq(CrmLead lead) async {
    final created = await context.push<bool>('/staff/rfqs/new?lead=${lead.id}');
    if (created == true && mounted) {
      _changed = true;
      await _load();
    }
  }

  /// Web handleMarkActive: PATCH /leads/:id/status {isActive: true}, no confirm.
  Future<void> markActive(CrmLead lead, LeadPerms perms) async {
    if (!perms.canUpdate) return showSnack(context, 'You do not have permission to update lead status.');
    if (lead.isActive) {
      return showSnack(
        context,
        'Active leads cannot be manually marked inactive. Unassigned leads become inactive automatically after '
        '30 days.',
      );
    }
    await _mutate(() => CrmCoreRepository.of(context).markActive(lead.id), 'Lead marked as Active.');
  }

  /// The header Convert button: inert once converted, warns while blocked,
  /// otherwise the shared conversion flow; the web then opens Customers.
  Future<void> convert(CrmLead lead, LeadPerms perms) async {
    if (_converted) return;
    final name = str(lead.raw, const ['customerName']);
    if (!lead.isActive) {
      return showSnack(
        context,
        'Lead "$name" is inactive. Please mark it Active before converting into a customer.',
      );
    }
    if (LeadDetailData.convertNeedsStaff(lead.raw)) {
      return showSnack(context, 'Please assign a staff member to "$name" before converting to customer.');
    }
    final router = GoRouter.of(context);
    final customerId = await convertLeadFlow(context, lead, performedBy: _performer(perms));
    if (customerId == null || !mounted) return;
    _close(true);
    router.push('/staff/customers');
  }
}

typedef _Host = _LeadDetailScreenState;

Widget _tabList(Future<void> Function() onRefresh, List<Widget> children) => RefreshIndicator(
  onRefresh: onRefresh,
  child: ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
    children: children,
  ),
);

Future<void> _open(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  final opened = uri != null && uri.hasScheme && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (opened || !context.mounted) return;
  // Not a launchable link: copy it instead.
  await Clipboard.setData(ClipboardData(text: url));
  if (context.mounted) showSnack(context, 'Link copied');
}

/// A label / widget line laid out like [InfoRow] (tags, pills, links).
class _TagRow extends StatelessWidget {
  const _TagRow(this.label, {required this.icon, required this.children});
  final String label;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: c.textMuted),
          const SizedBox(width: 10),
          SizedBox(
            width: 112,
            child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          ),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Overview ────────────────────────────────────────────────────────────────

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.lead, required this.perms, required this.host});
  final CrmLead lead;
  final LeadPerms perms;
  final _Host host;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final raw = lead.raw;
    final converted = host._converted;
    final repeat = raw['isRepeatLead'] == true;
    final repeatCount = numOr(raw, const ['repeatCount']).toInt();
    final unassignedDays = LeadDetailData.daysUnassigned(raw);
    final priority = LeadDetailData.priority(raw);
    final source = LeadDetailData.source(raw, host._agents);
    final address = LeadDetailData.address(raw);
    final blocked = !lead.isActive || LeadDetailData.convertNeedsStaff(raw);
    final website = str(raw, const ['website']);
    final leadValue = numOr(raw, const ['leadValue']);
    final images = asJsonList(raw['images']);
    final im = lead.indiamart;
    final wapp = lead.whatsapp;
    Widget value(String text, {Color? color, FontWeight weight = FontWeight.w600}) =>
        Text(text, style: AppFonts.panel(size: 13.5, weight: weight, color: color ?? c.textPrimary));
    return _tabList(host._load, [
      PanelCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InitialsAvatar(host._title(lead), size: 46, color: c.action),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    host._title(lead),
                    style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary),
                  ),
                ),
              ],
            ),
            if (converted || repeat) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (converted) const Pill('Converted into Customer', color: _green),
                  if (repeat)
                    Pill(repeatCount > 1 ? 'Repeat Lead ($repeatCount Enquiries)' : 'Repeat Lead', color: _purple),
                ],
              ),
            ],
            if (perms.canConvert || (perms.canUpdate && !lead.isActive) || (perms.canCreateRfq && !lead.isConverted))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (perms.canConvert)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: converted || blocked ? c.bgMuted : _green,
                          foregroundColor: converted || blocked ? c.textMuted : Colors.white,
                        ),
                        onPressed: converted ? null : () => host.convert(lead, perms),
                        icon: const Icon(Icons.how_to_reg_outlined, size: 18),
                        label: Text(host._convertLabel(lead)),
                      ),
                    if (perms.canUpdate && !lead.isActive)
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: _green),
                        onPressed: () => host.markActive(lead, perms),
                        child: const Text('Mark Active'),
                      ),
                    if (perms.canCreateRfq && !lead.isConverted)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: c.action),
                        onPressed: () => host.createRfq(lead),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Create RFQ'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      PanelCard(
        child: Column(
          children: [
            _TagRow(
              'Lead ID',
              icon: Icons.tag_rounded,
              children: [value(str(raw, const ['leadId'], '—'), color: c.action)],
            ),
            InfoRow('Lead Created Date', LeadDetailData.createdDate(raw), icon: Icons.event_outlined),
            _TagRow(
              'Customer Name',
              icon: Icons.person_outline_rounded,
              children: [
                value(str(raw, const ['customerName'], '—')),
                if (LeadDetailData.leadType(raw) == 'existing') const MiniTag('Lead Existed', color: _blue),
                if (repeat) MiniTag(repeatCount > 1 ? 'Repeat Lead ($repeatCount)' : 'Repeat Lead', color: _purple),
              ],
            ),
            InfoRow(
              'Mobile Number',
              lead.mobile,
              icon: RpcIcons.call,
              onTap: lead.mobile.isEmpty
                  ? null
                  : () => launchUrl(Uri.parse('tel:${lead.mobile}'), mode: LaunchMode.externalApplication),
            ),
            InfoRow('Customer / Company Name', LeadDetailData.company(raw), icon: Icons.business_outlined),
            InfoRow(
              'Lead Email',
              lead.email,
              icon: RpcIcons.mail,
              onTap: lead.email.isEmpty
                  ? null
                  : () => launchUrl(Uri.parse('mailto:${lead.email}'), mode: LaunchMode.externalApplication),
            ),
            _TagRow(
              'Lead Source',
              icon: Icons.campaign_outlined,
              children: [Pill(source.label, color: source.agent ? _cyan : _orange)],
            ),
            InfoRow(
              'Lead Type',
              LeadDetailData.capitalize(LeadDetailData.leadType(raw)),
              icon: Icons.category_outlined,
            ),
            _TagRow(
              'Lead Priority',
              icon: Icons.flag_outlined,
              children: [
                if (priority.isEmpty)
                  value('—', color: c.textMuted, weight: FontWeight.w500)
                else
                  Pill(priority, color: LeadDetailData.priorityColor(priority)),
              ],
            ),
            _TagRow(
              'Assigned Staff',
              icon: Icons.badge_outlined,
              children: LeadDetailData.hasStaff(raw)
                  ? [value(lead.assignedTo)]
                  : [
                      Pill('Unassigned', color: c.textMuted),
                      if (unassignedDays != null && unassignedDays < 30)
                        Pill('${30 - unassignedDays}d before inactive', color: c.warning),
                    ],
            ),
            _TagRow(
              'Assigned Vendor',
              icon: Icons.local_shipping_outlined,
              children: [
                if (lead.assignedVendor.isEmpty)
                  Pill('Unassigned', color: c.textMuted)
                else
                  value(lead.assignedVendor),
              ],
            ),
            _TagRow(
              'Lead Status',
              icon: Icons.toggle_on_outlined,
              children: [
                GestureDetector(
                  onTap: perms.canUpdate && !lead.isActive ? () => host.markActive(lead, perms) : null,
                  child: Pill(lead.isActive ? 'Active' : 'Inactive', color: lead.isActive ? _green : _red),
                ),
                if (unassignedDays != null && unassignedDays >= 30 && !lead.isActive)
                  const Pill('Auto-inactive (30d unassigned)', color: _red),
                if (!lead.isActive && perms.canUpdate)
                  InkWell(
                    onTap: () => host.markActive(lead, perms),
                    child: Text(
                      'Click to Activate',
                      style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: _green),
                    ),
                  ),
              ],
            ),
            InfoRow('Follow-up Date', LeadDetailData.followUp(raw), icon: Icons.alarm_outlined),
            InfoRow('District / City', LeadDetailData.district(raw), icon: Icons.location_on_outlined),
            InfoRow('State', lead.state, icon: Icons.map_outlined),
            InfoRow('Country', lead.country, icon: Icons.public_rounded),
            InfoRow('Pincode', lead.pincode, icon: Icons.pin_drop_outlined),
            InfoRow(
              'Location URL',
              lead.locationUrl.isEmpty ? '' : 'Open in Google Maps',
              icon: Icons.map_outlined,
              onTap: lead.locationUrl.isEmpty ? null : () => _open(context, lead.locationUrl),
            ),
            if (address == LeadDetailData.whatsappPending)
              const _TagRow(
                'Address',
                icon: Icons.home_work_outlined,
                children: [MiniTag('Address pending collection from customer (WhatsApp Lead)', color: _orange)],
              )
            else
              InfoRow('Address', address, icon: Icons.home_work_outlined),
            if (website.isNotEmpty)
              InfoRow(
                'Website',
                website,
                icon: Icons.language_rounded,
                onTap: () => _open(context, website.startsWith('http') ? website : 'https://$website'),
              ),
            if (leadValue != 0)
              _TagRow(
                'Estimated Lead Value',
                icon: Icons.currency_rupee_rounded,
                children: [value(Fmt.inr(leadValue), color: _green)],
              ),
          ],
        ),
      ),
      const PanelSectionTitle('Detailed Requirements / Notes'),
      PanelCard(
        child: Text(
          LeadDetailData.requirement(raw),
          style: AppFonts.panel(size: 13.5, color: c.textSecondary, height: 1.5),
        ),
      ),
      if (str(im, const ['uniqueQueryId']).isNotEmpty) ...[
        const PanelSectionTitle('IndiaMART Enquiry'),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  MiniTag(str(im, const ['queryTypeLabel', 'queryType'], 'Enquiry'), color: _cyan),
                  MiniTag('Query ID: ${str(im, const ['uniqueQueryId'])}', color: c.textSecondary),
                  if (str(im, const ['queryTime']).isNotEmpty)
                    MiniTag(Fmt.dateTime(dateOrNull(im, const ['queryTime'])), color: c.textSecondary),
                  if (str(im, const ['importedVia']).isNotEmpty)
                    MiniTag(
                      str(im, const ['importedVia']) == 'push' ? 'Real-time push' : 'Auto sync',
                      color: const Color(0xFF1D4ED8),
                    ),
                  if (repeat)
                    MiniTag(
                      'Repeat Lead (${repeatCount == 0 ? 1 : repeatCount} Enquiries)'
                      '${lead.lastRepeatAt == null ? '' : ' · Latest: ${Fmt.dateTime(lead.lastRepeatAt)}'}',
                      color: _purple,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (str(im, const ['productName']).isNotEmpty)
                _line(
                  context,
                  'Product',
                  str(im, const ['productName']) +
                      (str(im, const ['mcatName']).isNotEmpty &&
                              str(im, const ['mcatName']) != str(im, const ['productName'])
                          ? ' (${str(im, const ['mcatName'])})'
                          : ''),
                ),
              if (str(im, const ['subject']).isNotEmpty) _line(context, 'Subject', str(im, const ['subject'])),
              if (str(im, const ['senderCompany']).isNotEmpty)
                _line(context, 'Buyer company', str(im, const ['senderCompany'])),
              if (str(im, const ['alternateMobile', 'phone']).isNotEmpty)
                _line(
                  context,
                  'Other numbers',
                  [str(im, const ['alternateMobile']), str(im, const ['phone'])].where((s) => s.isNotEmpty).join(', '),
                ),
              if (str(im, const ['alternateEmail']).isNotEmpty)
                _line(context, 'Other email', str(im, const ['alternateEmail'])),
              if (str(im, const ['callDuration']).isNotEmpty)
                _line(context, 'Call duration', '${str(im, const ['callDuration'])}s'),
              if (str(im, const ['message']).isNotEmpty) _message(context, str(im, const ['message']), c.bgSubtle),
            ],
          ),
        ),
      ],
      if (str(wapp, const ['messageId']).isNotEmpty) ...[
        const PanelSectionTitle('WhatsApp Inquiry'),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  const MiniTag('WhatsApp Inbound', color: _green),
                  MiniTag('Message ID: ${str(wapp, const ['messageId'])}', color: c.textSecondary),
                  if (str(wapp, const ['receivedAt']).isNotEmpty)
                    MiniTag(Fmt.dateTime(dateOrNull(wapp, const ['receivedAt'])), color: c.textSecondary),
                  if (str(wapp, const ['displayPhoneNumber']).isNotEmpty)
                    MiniTag('Receiver: ${str(wapp, const ['displayPhoneNumber'])}', color: _cyan),
                ],
              ),
              const SizedBox(height: 8),
              if (str(wapp, const ['senderName']).isNotEmpty)
                _line(context, 'Sender Name', str(wapp, const ['senderName'])),
              if (str(wapp, const ['waId']).isNotEmpty) _line(context, 'WhatsApp ID', str(wapp, const ['waId'])),
              if (str(wapp, const ['fromUserId']).isNotEmpty)
                _line(context, 'Meta User ID', str(wapp, const ['fromUserId'])),
              if (str(wapp, const ['message']).isNotEmpty)
                _message(context, str(wapp, const ['message']), RpcIcons.whatsappGreen.withValues(alpha: 0.08)),
            ],
          ),
        ),
      ],
      if (images.isNotEmpty) ...[
        PanelSectionTitle('Uploaded Images (${images.length})'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final img in images)
              if (str(img, const ['url']).isNotEmpty)
                InkWell(
                  onTap: () => _open(context, str(img, const ['url'])),
                  borderRadius: BorderRadius.circular(12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 92,
                      height: 92,
                      child: AppNetworkImage(str(img, const ['url']), fit: BoxFit.cover),
                    ),
                  ),
                ),
          ],
        ),
      ],
    ]);
  }

  Widget _line(BuildContext context, String label, String text) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: text),
          ],
        ),
        style: AppFonts.panel(size: 13, color: c.textPrimary, height: 1.5),
      ),
    );
  }

  Widget _message(BuildContext context, String text, Color background) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 4),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
    child: Text(text, style: AppFonts.panel(size: 13, color: context.panel.textSecondary, height: 1.45)),
  );
}

// ─── RFQs linked to the lead ─────────────────────────────────────────────────

class _RfqsTab extends StatelessWidget {
  const _RfqsTab({required this.lead, required this.perms, required this.host});
  final CrmLead lead;
  final LeadPerms perms;
  final _Host host;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final rfqs = host._linkedRfqs;
    return _tabList(host._load, [
      PanelSectionTitle(
        'RFQs for this lead',
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
        trailing: perms.canCreateRfq && !lead.isConverted
            ? FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: c.action),
                onPressed: () => host.createRfq(lead),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Create RFQ'),
              )
            : null,
      ),
      if (host._rfqError != null)
        CrmNote(
          "Unable to load this lead's RFQs. Please try again later.",
          color: c.danger,
          icon: Icons.error_outline_rounded,
        )
      else if (host._rfqs == null)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (rfqs.isEmpty)
        const CrmEmptyCard('No RFQs are linked to this lead.', icon: Icons.request_quote_outlined)
      else
        for (final r in rfqs) _rfqCard(context, r),
    ]);
  }

  Widget _rfqCard(BuildContext context, Json r) {
    final c = context.panel;
    final materials = asJsonList(r['items']).map((i) => str(i, const ['name'])).where((s) => s.isNotEmpty).join(', ');
    final status = str(r, const ['status'], 'Pending');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PanelCard(
        onTap: () => context.push('/staff/rfqs/${str(r, const ['_id', 'id'])}'),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    str(r, const ['rfqNumber', 'rfqId'], 'RFQ'),
                    style: AppFonts.mono(size: 13, color: c.action),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    materials.isEmpty ? 'No materials listed' : materials,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 13, color: c.textPrimary),
                  ),
                  Text(
                    'Submitted ${Fmt.date(parseLooseDate(str(r, const ['rfqDate', 'createdAt'])))}',
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  Fmt.inr(numOr(r, const ['totalAmount', 'subtotal'])),
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 4),
                Pill(status, color: _rfqColor(status), dense: true),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Color _rfqColor(String s) => switch (s.toLowerCase()) {
    'accepted' => _green,
    'declined' || 'rejected' => _red,
    _ => _gold,
  };
}

// ─── Tasks (lead reminders) ──────────────────────────────────────────────────

class _TasksTab extends StatelessWidget {
  const _TasksTab({required this.lead, required this.perms, required this.host});
  final CrmLead lead;
  final LeadPerms perms;
  final _Host host;

  /// The shared task modal (web CreateTaskModal, target type lead).
  Future<void> _form(BuildContext context, {LeadReminder? edit}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TaskFormScreen(
          target: TaskTarget('lead', lead.id, lead.customerName, lead.leadId),
          initialReminder: edit,
        ),
      ),
    );
    if (saved == true) {
      host._changed = true;
      await host._load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final manage = host._canManage(lead, perms);
    final alert = LeadDetailData.manageAlert(lead.raw, canManage: manage, what: 'reminders');
    final tasks = asJsonList(lead.raw['reminders']).map(LeadReminder.new).toList();
    return _tabList(host._load, [
      if (alert != null) ...[
        CrmNote(alert, color: str(lead.raw, const ['assignedTo']).isEmpty ? c.info : c.warning),
        const SizedBox(height: 10),
      ],
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c.action),
          onPressed: manage ? () => _form(context) : null,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Task'),
        ),
      ),
      const SizedBox(height: 10),
      if (tasks.isEmpty)
        const CrmEmptyCard('No task reminders active for this lead.', icon: Icons.alarm_outlined)
      else
        for (final t in tasks) _taskCard(context, t, manage),
    ]);
  }

  Widget _taskCard(BuildContext context, LeadReminder t, bool manage) {
    final c = context.panel;
    final high = t.priority == 'High';
    final tone = high ? const Color(0xFFEF4444) : const Color(0xFFF59E0B);
    final status = str(t.raw, const ['status'], 'Pending');
    final completed = status.toLowerCase() == 'completed';
    final statusPill = Pill(status, color: completed ? _green : const Color(0xFF1677FF), dense: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PanelCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: tone.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tone.withValues(alpha: 0.35)),
              ),
              child: Icon(Icons.alarm_rounded, size: 16, color: tone),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Due: ${LeadDetailData.reminderDue(t.raw)}',
                        style: AppFonts.panel(size: 12, color: c.textSecondary),
                      ),
                      MiniTag(
                        '${t.priority} Priority',
                        color: switch (t.priority) {
                          'High' => _red,
                          'Medium' => _gold,
                          _ => c.textMuted,
                        },
                      ),
                      if (t.notified)
                        const MiniTag('Alert Sent', color: _purple, icon: Icons.notifications_active_outlined)
                      else if (!completed)
                        const MiniTag('Scheduled', color: _cyan, icon: Icons.timer_outlined),
                      if (t.createdByName.isNotEmpty) MiniTag('By: ${t.createdByName}', color: c.textMuted),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (t.id.isEmpty)
                    statusPill
                  else
                    Tooltip(
                      message: completed ? 'Mark as Pending' : 'Mark as Completed',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: () {
                          final next = completed ? 'Pending' : 'Completed';
                          host._mutate(
                            () => CrmCoreRepository.of(context).updateTask('lead', lead.id, t.id, {
                              'status': next,
                              'performedBy': host._performer(perms),
                            }),
                            'Reminder marked as $next.',
                          );
                        },
                        child: statusPill,
                      ),
                    ),
                ],
              ),
            ),
            if (t.id.isNotEmpty && manage)
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'edit') return _form(context, edit: t);
                  final yes = await confirmAction(
                    context,
                    title: 'Delete this reminder?',
                    message: 'This action cannot be undone.',
                    confirmLabel: 'Delete',
                    destructive: true,
                  );
                  if (yes && context.mounted) {
                    await host._mutate(
                      () => CrmCoreRepository.of(context).deleteTask('lead', lead.id, t.id),
                      'Reminder deleted successfully.',
                    );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit reminder')),
                  PopupMenuItem(value: 'delete', child: Text('Delete reminder')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Notes ───────────────────────────────────────────────────────────────────

class _NotesTab extends StatelessWidget {
  const _NotesTab({required this.lead, required this.perms, required this.host});
  final CrmLead lead;
  final LeadPerms perms;
  final _Host host;

  /// Web note modal: content plus the (locked) assignee as author.
  Future<void> _form(BuildContext context, {LeadNote? edit}) async {
    final author = lead.assignedTo.isNotEmpty ? lead.assignedTo : host._performer(perms);
    final content = await showPanelSheet<String>(
      context,
      title: edit == null ? 'Add Note' : 'Edit Note',
      builder: (_) => _NoteForm(initial: edit?.content ?? '', author: author, editing: edit != null),
    );
    if (content == null || !context.mounted) return;
    final repo = CrmCoreRepository.of(context);
    await host._mutate(
      () => edit == null
          ? repo.addNote(lead.id, content, author)
          : repo.updateNote(lead.id, edit.id, content, author: author),
      edit == null ? 'Note added successfully.' : 'Note updated successfully.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final manage = host._canManage(lead, perms);
    final alert = LeadDetailData.manageAlert(lead.raw, canManage: manage, what: 'notes');
    final notes = LeadDetailData.notes(lead.raw);
    return _tabList(host._load, [
      if (alert != null) ...[
        CrmNote(alert, color: str(lead.raw, const ['assignedTo']).isEmpty ? c.info : c.warning),
        const SizedBox(height: 10),
      ],
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c.action),
          onPressed: manage ? () => _form(context) : null,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Note'),
        ),
      ),
      const SizedBox(height: 10),
      if (notes.isEmpty)
        const CrmEmptyCard('No private notes attached to this lead.', icon: Icons.sticky_note_2_outlined)
      else
        PanelCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < notes.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.borderSubtle),
                _noteRow(context, notes[i], manage),
              ],
            ],
          ),
        ),
    ]);
  }

  Widget _noteRow(BuildContext context, LeadNote n, bool manage) {
    final c = context.panel;
    final author = n.author.isEmpty ? 'Staff' : n.author;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: _orange,
            child: Text(
              author[0].toUpperCase(),
              style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: Colors.white),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(author, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
                Text(Fmt.dateTime(n.createdAt), style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
                const SizedBox(height: 4),
                Text(n.content, style: AppFonts.panel(size: 13, color: c.textSecondary, height: 1.5)),
              ],
            ),
          ),
          if (n.id.isNotEmpty && manage)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'edit') return _form(context, edit: n);
                final yes = await confirmAction(
                  context,
                  title: 'Delete this note?',
                  message: 'This action cannot be undone.',
                  confirmLabel: 'Delete',
                  destructive: true,
                );
                if (yes && context.mounted) {
                  await host._mutate(
                    () => CrmCoreRepository.of(context).deleteNote(lead.id, n.id),
                    'Note deleted successfully.',
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit note')),
                PopupMenuItem(value: 'delete', child: Text('Delete note')),
              ],
            ),
        ],
      ),
    );
  }
}

class _NoteForm extends StatefulWidget {
  const _NoteForm({required this.initial, required this.author, required this.editing});
  final String initial;
  final String author;
  final bool editing;

  @override
  State<_NoteForm> createState() => _NoteFormState();
}

class _NoteFormState extends State<_NoteForm> {
  final _formKey = GlobalKey<FormState>();
  late final _content = TextEditingController(text: widget.initial);
  late final _author = TextEditingController(text: widget.author);

  @override
  void dispose() {
    _content.dispose();
    _author.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _content,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'Note Content *',
              hintText: 'Add confidential notes, client background, special terms, site observations...',
              alignLabelWithHint: true,
            ),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter note content' : null,
          ),
          const SizedBox(height: 12),
          PanelTextField(controller: _author, label: 'Author / Staff Name', icon: Icons.lock_outline, enabled: false),
          const SizedBox(height: 4),
          Text(
            'Assigned staff cannot be changed here. Reassign staff from the Leads page.',
            style: AppFonts.panel(size: 11, color: c.textSubtle),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (_formKey.currentState!.validate()) Navigator.pop(context, _content.text.trim());
            },
            child: Text(widget.editing ? 'Update Note' : 'Save Note'),
          ),
        ],
      ),
    );
  }
}

// ─── Activity logs ───────────────────────────────────────────────────────────

class _LogsTab extends StatelessWidget {
  const _LogsTab({required this.lead, required this.onRefresh});
  final CrmLead lead;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    DateTime at(Json l) => dateOrNull(l, const ['timestamp']) ?? DateTime.fromMillisecondsSinceEpoch(0);
    final logs = asJsonList(lead.raw['activityLogs'])..sort((a, b) => at(b).compareTo(at(a)));
    return _tabList(onRefresh, [
      CrmTimeline(
        empty: 'No system activity recorded yet.',
        entries: [
          for (final l in logs)
            if (str(l, const ['action']).toLowerCase().contains('indiamart'))
              _entry(l, const Color(0xFF2563EB), const MiniTag('IndiaMART', color: _cyan))
            else
              _entry(l, c.success, null),
        ],
      ),
    ]);
  }

  TimelineEntry _entry(Json l, Color color, Widget? tag) => TimelineEntry(
    icon: Icons.history_rounded,
    color: color,
    title: str(l, const ['action']),
    body: str(l, const ['description']).replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n'),
    meta: 'By: ${str(l, const ['performedBy'], 'System')} • ${Fmt.dateTime(dateOrNull(l, const ['timestamp']))}',
    trailing: tag,
  );
}
