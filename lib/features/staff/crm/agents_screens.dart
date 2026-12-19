import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../permissions.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'contacts_pager.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import '../../../widgets/web_dropdown.dart';

// Agent Management (erp/crm-sales/agents): the agent list with its KPIs and
// filters, the "Agent Overview" (row click), the Register / Edit Agent form
// and the agent-type master. Add needs crm-sales › agents create, Edit and the
// status toggle need update, Delete needs delete; Deleted History and the
// agent types are SuperAdmin-only.

class AgentPerms {
  AgentPerms(BuildContext context, {bool listen = true}) : _p = staffPermissions(context, listen: listen);
  final Permissions _p;

  bool get superAdmin => _p.isSuperAdmin;
  bool get create => _p.isSuperAdmin || _p.canCreate(ModuleKeys.crm, 'agents');
  bool get update => _p.isSuperAdmin || _p.canUpdate(ModuleKeys.crm, 'agents');
  bool get delete => _p.isSuperAdmin || _p.canDelete(ModuleKeys.crm, 'agents');
}

// ─── Web logic ───────────────────────────────────────────────────────────────

String _raw(AgentRecord a, String key) => str(a.raw, [key]);

/// The web compares the stored status exactly: `agent.status === 'active'`.
bool agentIsActive(AgentRecord a) => a.raw['status'] == 'active';

/// filteredAgents: agent types, districts and statuses (OR within a group,
/// AND across groups) over the server-searched list.
List<AgentRecord> filterAgents(
  List<AgentRecord> all, {
  Set<String> types = const {},
  Set<String> districts = const {},
  Set<String> statuses = const {},
}) => all
    .where(
      (a) =>
          (types.isEmpty || types.contains(_raw(a, 'agentType'))) &&
          (districts.isEmpty || districts.contains(_raw(a, 'agentDistrict'))) &&
          (statuses.isEmpty || statuses.contains(_raw(a, 'status'))),
    )
    .toList();

/// The four KPI values over the filtered agents.
({String first, int leads, int customers, int portalUsers}) agentKpis(
  List<AgentRecord> visible, {
  required bool superAdmin,
}) => (
  first: superAdmin
      ? Fmt.number(visible.length)
      : (visible.isEmpty || visible.first.agentId.isEmpty ? 'Agent' : visible.first.agentId),
  leads: visible.fold<int>(0, (s, a) => s + a.leadCount),
  customers: visible.fold<int>(0, (s, a) => s + a.customerCount),
  portalUsers: visible.where((a) => a.hasLogin).length,
);

String _jsNumber(num n) => n == n.truncateToDouble() ? '${n.toInt()}' : '$n';

/// "12.5%"; "0%" when unset.
String agentCommissionText(Object? value) {
  if (value == null || value == '') return '0%';
  if (value is num) return '${_jsNumber(value)}%';
  return '$value%';
}

/// Commission (%) rule: blank is fine, otherwise a number from 0 to 100.
String? agentCommissionError(String v) {
  if (v.trim().isEmpty) return null;
  final n = num.tryParse(v.trim());
  if (n == null) return 'Only numbers allowed';
  if (n < 0 || n > 100) return '0% - 100% only';
  return null;
}

/// The create / update body: the form values with status as
/// active / inactive and commission as a number (0 when blank).
Json agentBody({
  required String agentName,
  required String? agentType,
  required String agentEmail,
  required String agentNumber,
  required String agentCompany,
  required String? agentDistrict,
  required String address,
  required String pincode,
  required String commission,
  required String notes,
  required bool active,
}) => {
  'agentName': agentName,
  'agentType': agentType,
  'agentEmail': agentEmail,
  'agentNumber': agentNumber,
  'agentCompany': agentCompany,
  'agentDistrict': agentDistrict,
  'address': address,
  'pincode': pincode,
  'commission': num.tryParse(commission.trim()) ?? 0,
  'notes': notes,
  'status': active ? 'active' : 'inactive',
};

// ─── Actions ─────────────────────────────────────────────────────────────────

Future<bool> toggleAgentFlow(BuildContext context, AgentRecord a) async {
  final active = agentIsActive(a);
  final ok = await confirmAction(
    context,
    title: 'Change Status',
    message: 'Are you sure you want to ${active ? 'deactivate' : 'activate'} this agent?',
    confirmLabel: 'Yes',
  );
  if (!ok || !context.mounted) return false;
  return crmRun(
    context,
    () => CrmRecordsRepository.of(context).toggleAgentStatus(a.id),
    success: 'Agent status toggled to ${active ? 'Inactive' : 'Active'}',
  );
}

Future<bool> deleteAgentFlow(BuildContext context, AgentRecord a) async {
  final name = _raw(a, 'agentName');
  final ok = await confirmAction(
    context,
    title: 'Delete Agent',
    message: 'Delete agent "$name" permanently?',
    confirmLabel: 'Delete',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return crmRun(
    context,
    () => CrmRecordsRepository.of(context).deleteAgent(a.id),
    success: 'Agent "$name" (${a.agentId}) deleted successfully',
  );
}

/// Active (green) / Inactive (red) status tag.
class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.active, this.onTap});
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final pill = Pill(active ? 'Active' : 'Inactive', color: active ? c.success : c.danger, dense: true);
    if (onTap == null) return pill;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(99), child: pill);
  }
}

class _PortalTag extends StatelessWidget {
  const _PortalTag(this.linked);
  final bool linked;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Pill(linked ? 'Active User' : 'Not Linked', color: linked ? c.success : c.textSubtle, dense: true);
  }
}

const _purple = Color(0xFF7C3AED);
const _cyan = Color(0xFF0891B2);

// ─── List ────────────────────────────────────────────────────────────────────

class AgentsListScreen extends StatefulWidget {
  const AgentsListScreen({super.key});

  @override
  State<AgentsListScreen> createState() => _AgentsListScreenState();
}

class _AgentsListScreenState extends State<AgentsListScreen> {
  List<AgentRecord>? _all;
  Object? _error;
  bool _loading = false;
  int _request = 0;
  List<String> _types = const [];
  String _search = '';
  int _searchVersion = 0;
  Set<String> _typeSel = {};
  Set<String> _districtSel = {};
  Set<String> _statusSel = {};
  int _page = 1;
  int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _loadTypes();
    });
  }

  Future<void> _loadTypes() async {
    try {
      final t = await CrmRecordsRepository.of(context).agentTypes();
      if (mounted) setState(() => _types = t.map((x) => str(x, const ['name'])).where((s) => s.isNotEmpty).toList());
    } catch (_) {}
  }

  /// GET /agents?page=1&limit=1000 (&search=… — the web searches on the server).
  Future<void> _load() async {
    final req = ++_request;
    setState(() => _loading = true);
    try {
      final repo = CrmRecordsRepository.of(context);
      final list = _search.isEmpty ? await repo.agents() : await repo.searchAgents(_search);
      if (!mounted || req != _request) return;
      setState(() {
        _all = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted || req != _request) return;
      if (_all == null) {
        setState(() => _error = e);
      } else {
        showCrmError(context, e);
      }
    } finally {
      if (mounted && req == _request) setState(() => _loading = false);
    }
  }

  void _setFilters(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  Future<void> _pick(String title, List<String> options, Set<String> selected, ValueChanged<Set<String>> apply,
      {String Function(String)? labelOf}) async {
    final picked = await showPanelSheet<Set<String>>(
      context,
      title: title,
      builder: (_) => _MultiPick(options: options, selected: selected, labelOf: labelOf),
    );
    if (picked != null) _setFilters(() => apply(picked));
  }

  Future<void> _open(AgentRecord a) async {
    await context.push('/staff/agents/${a.id}', extra: a);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = AgentPerms(context);
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'agents',
      title: 'Agent Management',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Agent Management'),
                Text(
                  perms.superAdmin
                      ? 'Global view: Manage commissioned agents and portal credentials.'
                      : 'My Agent Profile: View agent profile and commission details.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
              ],
            ),
          ),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
            if (perms.superAdmin)
              IconButton(
                tooltip: 'Deleted History',
                onPressed: () => showDeletedHistory(
                  context,
                  entityType: 'agent',
                  title: 'Deleted Agents History',
                  onRestored: _load,
                ),
                icon: const Icon(Icons.history_rounded),
              ),
          ],
        ),
        floatingActionButton: perms.create
            ? FloatingActionButton.extended(
                backgroundColor: c.primary,
                foregroundColor: Colors.white,
                onPressed: () async {
                  await context.push('/staff/agents/new');
                  if (mounted) _load();
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Agent'),
              )
            : null,
        body: _body(context, perms),
      ),
    );
  }

  Widget _body(BuildContext context, AgentPerms perms) {
    final c = context.panel;
    if (_all == null && _error != null) return MessageView.error(_error!, onRetry: _load);
    if (_all == null) return const LoadingView();
    final visible = filterAgents(_all!, types: _typeSel, districts: _districtSel, statuses: _statusSel);
    final kpi = agentKpis(visible, superAdmin: perms.superAdmin);
    final rows = contactPageSlice(visible, _page, _pageSize);
    final hasFilters = _search.isNotEmpty || _typeSel.isNotEmpty || _districtSel.isNotEmpty || _statusSel.isNotEmpty;
    String chip(Set<String> sel, String all) => sel.isEmpty ? all : '${sel.length} selected';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          PanelSearchField(
            key: ValueKey('agent-search-$_searchVersion'),
            hint: 'Search by Agent ID, name, email, phone, company...',
            onChanged: (v) {
              if (v == _search) return;
              _setFilters(() => _search = v);
              _load();
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionChip(
                avatar: const Icon(Icons.category_outlined, size: 16),
                label: Text(chip(_typeSel, 'All Types')),
                onPressed: () => _pick('All Types', _types, _typeSel, (s) => _typeSel = s),
              ),
              ActionChip(
                avatar: const Icon(Icons.map_outlined, size: 16),
                label: Text(chip(_districtSel, 'All Districts')),
                onPressed: () => _pick('All Districts', tamilNaduDistricts, _districtSel, (s) => _districtSel = s),
              ),
              ActionChip(
                avatar: const Icon(Icons.toggle_on_outlined, size: 16),
                label: Text(chip(_statusSel, 'All Status')),
                onPressed: () => _pick(
                  'All Status',
                  const ['active', 'inactive'],
                  _statusSel,
                  (s) => _statusSel = s,
                  labelOf: (s) => s == 'active' ? 'Active' : 'Inactive',
                ),
              ),
              TextButton.icon(
                onPressed: hasFilters
                    ? () {
                        final searched = _search.isNotEmpty;
                        _setFilters(() {
                          _search = '';
                          _searchVersion++;
                          _typeSel = {};
                          _districtSel = {};
                          _statusSel = {};
                        });
                        if (searched) _load();
                      }
                    : null,
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('Reset'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          KpiGrid(
            tiles: [
              CrmKpi(
                label: perms.superAdmin ? 'Total Agents' : 'My Agent ID',
                value: kpi.first,
                caption: 'Commissioned agents',
                icon: Icons.support_agent_rounded,
                color: c.action,
              ),
              CrmKpi(
                label: 'Assigned Leads',
                value: Fmt.number(kpi.leads),
                caption: 'Active lead assignments',
                icon: Icons.groups_2_outlined,
                color: c.primary,
              ),
              CrmKpi(
                label: 'Assigned Customers',
                value: Fmt.number(kpi.customers),
                caption: 'Converted accounts',
                icon: Icons.check_circle_outline_rounded,
                color: c.success,
              ),
              CrmKpi(
                label: 'Portal Users',
                value: Fmt.number(kpi.portalUsers),
                caption: 'With login access',
                icon: Icons.verified_user_outlined,
                color: _purple,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (visible.isEmpty)
            const MessageView(icon: Icons.support_agent_rounded, title: 'No data')
          else
            for (final a in rows) ...[
              _AgentCard(agent: a, perms: perms, onOpen: () => _open(a), onChanged: _load),
              const SizedBox(height: 8),
            ],
          if (visible.isNotEmpty)
            ContactsPager(
              summary: 'Total ${visible.length} Agents',
              total: visible.length,
              page: _page,
              pageSize: _pageSize,
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _pageSize = s;
                _page = 1;
              }),
            ),
        ],
      ),
    );
  }
}

class _AgentCard extends StatelessWidget {
  const _AgentCard({required this.agent, required this.perms, required this.onOpen, required this.onChanged});
  final AgentRecord agent;
  final AgentPerms perms;
  final VoidCallback onOpen;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = agent;
    final type = _raw(a, 'agentType');
    final company = _raw(a, 'agentCompany');
    return PanelCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 10),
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
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Pill(a.agentId.isEmpty ? 'Pending' : a.agentId, color: c.action, dense: true),
                        Pill(type.isEmpty ? 'Broker' : type, color: c.primary, dense: true),
                        _StatusTag(
                          active: agentIsActive(a),
                          onTap: perms.update
                              ? () async {
                                  if (await toggleAgentFlow(context, a)) onChanged();
                                }
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _raw(a, 'agentName'),
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (company.isNotEmpty)
                      Row(
                        children: [
                          Icon(Icons.apartment_rounded, size: 13, color: c.action),
                          const SizedBox(width: 4),
                          Expanded(child: Text(company, style: AppFonts.panel(size: 12, color: c.textMuted))),
                        ],
                      ),
                  ],
                ),
              ),
              crmMenu(context, [
                if (perms.update)
                  CrmMenuItem('Edit Agent', Icons.edit_outlined, () async {
                    await context.push('/staff/agents/${a.id}/edit', extra: a);
                    onChanged();
                  }),
                if (perms.delete)
                  CrmMenuItem('Delete Agent', Icons.delete_outline_rounded, () async {
                    if (await deleteAgentFlow(context, a)) onChanged();
                  }, destructive: true),
              ]),
            ],
          ),
          const SizedBox(height: 6),
          _line(context, RpcIcons.call, a.phone, c.success),
          _line(context, RpcIcons.mail, a.email, c.primary),
          _line(context, Icons.place_outlined, a.district.isEmpty ? '—' : a.district, c.action),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Pill('Commission ${agentCommissionText(a.raw['commission'])}', color: _cyan, dense: true),
              _PortalTag(a.hasLogin),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, IconData icon, String text, Color color) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(top: 2, right: 10),
      child: Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 12.5, color: c.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class _MultiPick extends StatefulWidget {
  const _MultiPick({required this.options, required this.selected, this.labelOf});
  final List<String> options;
  final Set<String> selected;
  final String Function(String)? labelOf;

  @override
  State<_MultiPick> createState() => _MultiPickState();
}

class _MultiPickState extends State<_MultiPick> {
  late final Set<String> _value = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.options.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No data')),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final o in widget.options)
              FilterChip(
                label: Text(widget.labelOf?.call(o) ?? o),
                selected: _value.contains(o),
                onSelected: (v) => setState(() => v ? _value.add(o) : _value.remove(o)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            TextButton(onPressed: () => setState(_value.clear), child: const Text('Clear')),
            const Spacer(),
            FilledButton(onPressed: () => Navigator.pop(context, _value), child: const Text('Apply')),
          ],
        ),
      ],
    );
  }
}

// ─── Form ────────────────────────────────────────────────────────────────────

class AgentFormScreen extends StatelessWidget {
  const AgentFormScreen({super.key, this.agentId, this.initial});
  final String? agentId;
  final AgentRecord? initial;

  @override
  Widget build(BuildContext context) {
    final perms = AgentPerms(context);
    final editing = agentId != null;
    final title = editing ? 'Edit Agent' : 'Register New Agent';
    if (editing ? !perms.update : !perms.create) {
      return Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'Access restricted',
          message: editing
              ? 'Your role does not allow editing agents.'
              : 'Your role does not allow registering agents.',
        ),
      );
    }
    if (!editing) return const _AgentForm();
    if (initial != null && initial!.id == agentId) return _AgentForm(agent: initial);
    return AsyncBuilder<AgentRecord>(
      load: () => CrmRecordsRepository.of(context).agent(agentId!),
      frame: (child) => Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (context, a, _) => _AgentForm(agent: a),
    );
  }
}

class _AgentForm extends StatefulWidget {
  const _AgentForm({this.agent});
  final AgentRecord? agent;

  @override
  State<_AgentForm> createState() => _AgentFormState();
}

class _AgentFormState extends State<_AgentForm> {
  final _formKey = GlobalKey<FormState>();
  late final AgentRecord? _a = widget.agent;
  String _v(String k) => _a == null ? '' : _raw(_a, k);
  late final _name = TextEditingController(text: _v('agentName'));
  late final _email = TextEditingController(text: _v('agentEmail'));
  late final _phone = TextEditingController(text: _v('agentNumber'));
  late final _company = TextEditingController(text: _v('agentCompany'));
  late final _address = TextEditingController(text: _v('address'));
  late final _pincode = TextEditingController(text: _v('pincode'));
  late final _commission = TextEditingController(
    text: _a == null ? '0' : agentCommissionText(_a.raw['commission']).replaceAll('%', ''),
  );
  late final _notes = TextEditingController(text: _v('notes'));
  late String? _type = _a == null || _v('agentType').isEmpty ? null : _v('agentType');
  late String? _district = _v('agentDistrict').isEmpty ? null : _v('agentDistrict');
  late bool _active = _a == null || agentIsActive(_a);
  List<String> _types = const [];
  String _nextId = '';
  bool _nextIdLoading = false;
  bool _saving = false;

  bool get _editing => _a != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadTypes(initial: true);
      if (!_editing) {
        setState(() => _nextIdLoading = true);
        CrmRecordsRepository.of(context)
            .nextAgentId()
            .then((id) {
              if (mounted) setState(() => _nextId = id);
            })
            .catchError((_) {})
            .whenComplete(() {
              if (mounted) setState(() => _nextIdLoading = false);
            });
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _company, _address, _pincode, _commission, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  /// openAddModal: agent type defaults to the first type, else "Broker".
  Future<void> _loadTypes({bool initial = false}) async {
    try {
      final t = await CrmRecordsRepository.of(context).agentTypes();
      if (!mounted) return;
      setState(() {
        _types = t.map((x) => str(x, const ['name'])).where((s) => s.isNotEmpty).toList();
        if (initial && !_editing) _type ??= _types.firstOrNull ?? 'Broker';
      });
    } catch (_) {
      if (mounted && initial && !_editing) setState(() => _type ??= 'Broker');
    }
  }

  Future<void> _addType() async {
    final name = await promptText(
      context,
      title: 'Add agent type',
      label: 'Type new agent type...',
      confirmLabel: 'Add',
      required: false,
      maxLines: 1,
    );
    if (name == null || !mounted) return;
    if (name.trim().isEmpty) {
      showSnack(context, 'Please enter an agent type name');
      return;
    }
    final t = name.trim();
    if (await crmRun(
      context,
      () => CrmRecordsRepository.of(context).addAgentType(t),
      success: 'Agent type "$t" added successfully',
    )) {
      if (!mounted) return;
      setState(() => _type = t);
      _loadTypes();
    }
  }

  Future<void> _manageTypes() async {
    await showPanelSheet<void>(
      context,
      title: 'Agent Types',
      builder: (_) => _AgentTypeManager(
        onDeleted: (name) {
          if (mounted && _type == name) setState(() => _type = null);
        },
      ),
    );
    if (mounted) _loadTypes();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final body = agentBody(
      agentName: _name.text.trim(),
      agentType: _type,
      agentEmail: _email.text.trim(),
      agentNumber: _phone.text.trim(),
      agentCompany: _company.text.trim(),
      agentDistrict: _district,
      address: _address.text.trim(),
      pincode: _pincode.text.trim(),
      commission: _commission.text,
      notes: _notes.text.trim(),
      active: _active,
    );
    setState(() => _saving = true);
    try {
      final repo = CrmRecordsRepository.of(context);
      if (_editing) {
        await repo.updateAgent(_a!.id, body);
      } else {
        await repo.createAgent(body);
      }
      if (!mounted) return;
      showSnack(context, 'Agent "${_name.text.trim()}" ${_editing ? 'updated' : 'registered'} successfully');
      context.pop(true);
    } catch (e) {
      if (mounted) showCrmError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    IconData? icon,
    bool required = false,
    TextInputType? keyboardType,
    int maxLines = 1,
    String? Function(String v)? validator,
  }) => TextFormField(
    controller: controller,
    keyboardType: keyboardType,
    maxLines: maxLines,
    textInputAction: maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
    decoration: InputDecoration(
      labelText: required ? '$label *' : label,
      hintText: hint,
      alignLabelWithHint: maxLines > 1,
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
    ),
    validator: validator == null ? null : (v) => validator(v ?? ''),
  );

  Widget _select(
    String label, {
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
    required String message,
    String? hint,
    IconData? icon,
    Key? key,
  }) => WebDropdownField<String>(
    key: key,
    initialValue: items.contains(value) ? value : null,
    isExpanded: true,
    hint: hint == null ? null : Text(hint),
    decoration: InputDecoration(
      labelText: '$label *',
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
    ),
    items: [
      for (final i in items) DropdownMenuItem(value: i, child: Text(i, overflow: TextOverflow.ellipsis)),
    ],
    onChanged: onChanged,
    validator: (v) => v == null || v.isEmpty ? message : null,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final superAdmin = AgentPerms(context).superAdmin;
    final idText = _editing
        ? (_a!.agentId.isEmpty ? '—' : _a.agentId)
        : (_nextIdLoading ? 'Generating…' : (_nextId.isEmpty ? 'Auto-generated on save' : _nextId));
    final types = {..._types, ?_type}.toList();
    final districts = {...tamilNaduDistricts, ?_district}.toList();
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Agent (${_a!.agentId})' : 'Register New Agent')),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving ? null : () => context.pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c.action),
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_editing ? 'Save Changes' : 'Register Agent'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
          children: [
            InputDecorator(
              decoration: InputDecoration(
                labelText: 'Agent ID (System Auto-Generated)',
                prefixIcon: Icon(Icons.badge_outlined, size: 20, color: c.action),
                helperText: _editing ? null : 'Preview — the final Agent ID is assigned when the agent is registered.',
                helperMaxLines: 2,
              ),
              child: Text(idText, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.action)),
            ),
            const SizedBox(height: 12),
            _field(
              _name,
              'Agent Full Name',
              hint: 'e.g. Ramesh Kumar',
              required: true,
              icon: Icons.person_outline_rounded,
              validator: (v) => v.trim().isEmpty ? 'Please enter agent full name' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _select(
                    superAdmin ? 'Agent Type (Select or Add New)' : 'Agent Type',
                    key: ValueKey('type-$_type-${types.length}'),
                    value: _type,
                    items: types,
                    hint: superAdmin ? 'Select or add agent type' : 'Select agent type',
                    icon: Icons.category_outlined,
                    message: 'Please select an agent type',
                    onChanged: (v) => setState(() => _type = v),
                  ),
                ),
                if (superAdmin) ...[
                  IconButton(
                    tooltip: 'Add agent type',
                    onPressed: _addType,
                    icon: Icon(Icons.add_circle_outline_rounded, color: c.action),
                  ),
                  IconButton(
                    tooltip: 'Manage agent types',
                    onPressed: _manageTypes,
                    icon: const Icon(Icons.tune_rounded),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            _field(
              _email,
              'Agent Email Address',
              hint: 'agent@example.com',
              required: true,
              keyboardType: TextInputType.emailAddress,
              icon: RpcIcons.mail,
              validator: (v) => v.trim().isEmpty
                  ? 'Please enter agent email'
                  : (Validators.email(v.trim()) == null ? null : 'Please enter a valid email address'),
            ),
            const SizedBox(height: 12),
            _field(
              _phone,
              'Agent Phone / Mobile Number',
              hint: '9876543210',
              required: true,
              keyboardType: TextInputType.phone,
              icon: RpcIcons.call,
              validator: (v) => v.trim().isEmpty ? 'Please enter agent phone number' : null,
            ),
            const SizedBox(height: 12),
            _field(
              _company,
              'Company / Agency Name',
              hint: 'e.g. RK Realties & Associates',
              icon: Icons.apartment_rounded,
            ),
            const SizedBox(height: 12),
            _select(
              'Operating District',
              value: _district,
              items: districts,
              hint: 'Select District',
              icon: Icons.map_outlined,
              message: 'Please select agent district',
              onChanged: (v) => setState(() => _district = v),
            ),
            const SizedBox(height: 12),
            _field(_address, 'Office / Street Address', hint: 'Street name, landmark, area', icon: Icons.home_outlined),
            const SizedBox(height: 12),
            _field(
              _pincode,
              'Pincode',
              hint: 'e.g. 637001',
              keyboardType: TextInputType.number,
              icon: Icons.pin_drop_outlined,
            ),
            const SizedBox(height: 12),
            _field(
              _commission,
              'Commission (%)',
              hint: '0',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              icon: Icons.percent_rounded,
              validator: agentCommissionError,
            ),
            const SizedBox(height: 12),
            _field(
              _notes,
              'Additional Notes / Commission Details',
              hint: 'Optional notes, commission percentage, agreements...',
              maxLines: 2,
              icon: Icons.notes_rounded,
            ),
            const SizedBox(height: 6),
            PanelSwitchTile(
              label: 'Active Status',
              subtitle: _active ? 'Active' : 'Inactive',
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
          ],
        ),
      ),
    );
  }
}

/// SuperAdmin agent-type master (the form dropdown's add / delete).
class _AgentTypeManager extends StatefulWidget {
  const _AgentTypeManager({required this.onDeleted});
  final void Function(String name) onDeleted;

  @override
  State<_AgentTypeManager> createState() => _AgentTypeManagerState();
}

class _AgentTypeManagerState extends State<_AgentTypeManager> {
  late Future<List<Json>> _future = CrmRecordsRepository.of(context).agentTypes();

  void _reload() => setState(() => _future = CrmRecordsRepository.of(context).agentTypes());

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final repo = CrmRecordsRepository.of(context);
    return FutureBuilder<List<Json>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Text(crmErrorText(snap.error!), style: AppFonts.panel(size: 13, color: c.danger));
        }
        if (!snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final list = snap.data!;
        if (list.isEmpty) return const Padding(padding: EdgeInsets.all(12), child: Text('No data'));
        return Column(
          children: [
            for (final t in list)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.label_outline_rounded),
                title: Text(str(t, const ['name'])),
                trailing: IconButton(
                  tooltip: 'Delete ${str(t, const ['name'])}',
                  icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                  onPressed: () async {
                    final name = str(t, const ['name']);
                    final ok = await confirmAction(
                      context,
                      title: 'Delete Agent Type',
                      message: 'Are you sure you want to delete "$name" permanently?',
                      confirmLabel: 'Delete',
                      destructive: true,
                    );
                    if (ok &&
                        context.mounted &&
                        await crmRun(
                          context,
                          () => repo.deleteAgentType(idOf(t)),
                          success: 'Agent type "$name" deleted',
                        )) {
                      widget.onDeleted(name);
                      _reload();
                    }
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

// ─── Agent Overview ──────────────────────────────────────────────────────────

/// The web's "Agent Overview" (row click). The list row carries the lead /
/// customer counts, so a deep link reads the agent from the list first.
class AgentDetailScreen extends StatefulWidget {
  const AgentDetailScreen({super.key, required this.agentId, this.initial});
  final String agentId;
  final AgentRecord? initial;

  @override
  State<AgentDetailScreen> createState() => _AgentDetailScreenState();
}

class _AgentDetailScreenState extends State<AgentDetailScreen> {
  late AgentRecord? _agent = widget.initial?.id == widget.agentId ? widget.initial : null;
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (_agent == null) WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
  }

  Future<void> _fetch() async {
    final repo = CrmRecordsRepository.of(context);
    try {
      final list = await repo.agents();
      final found = list.where((a) => a.id == widget.agentId).firstOrNull ?? await repo.agent(widget.agentId);
      if (mounted) setState(() => _agent = found);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _edit(AgentRecord a) async {
    final saved = await context.push<bool>('/staff/agents/${a.id}/edit', extra: a);
    if (saved == true && mounted) _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = AgentPerms(context);
    final a = _agent;
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'agents',
      title: 'Agent Overview',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Row(
              children: [
                const Flexible(child: Text('Agent Overview', overflow: TextOverflow.ellipsis)),
                if (a != null && a.agentId.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Pill(a.agentId, color: c.action, dense: true),
                ],
              ],
            ),
          ),
flexibleSpace: const AppBarSkyline(),
        ),
        bottomNavigationBar: a == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(onPressed: () => context.pop(), child: const Text('Close')),
                      ),
                      if (perms.update) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: c.action),
                            onPressed: () => _edit(a),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit Agent'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        body: a != null
            ? _AgentOverview(agent: a)
            : _error != null
            ? MessageView.error(_error!, onRetry: () async {
                setState(() => _error = null);
                await _fetch();
              })
            : const LoadingView(),
      ),
    );
  }
}

class _AgentOverview extends StatelessWidget {
  const _AgentOverview({required this.agent});
  final AgentRecord agent;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = agent;
    String v(String k) => _raw(a, k);
    String dash(String s) => s.isEmpty ? '—' : s;
    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
            ),
          ),
          Expanded(child: value),
        ],
      ),
    );
    Widget text(String s) => Text(s, style: AppFonts.panel(size: 13.5, color: c.textPrimary));
    Widget left(Widget w) => Align(alignment: Alignment.centerLeft, child: w);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.bgSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                v('agentName').isEmpty ? 'Unnamed Agent' : v('agentName'),
                style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                v('agentCompany').isEmpty ? 'Independent / No Company' : v('agentCompany'),
                style: AppFonts.panel(size: 13, color: c.textMuted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (v('agentType').isNotEmpty) Pill(v('agentType'), color: c.primary, dense: true),
                  _StatusTag(active: agentIsActive(a)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PanelCard(
          child: Column(
            children: [
              row('Agent ID', left(Pill(a.agentId.isEmpty ? 'Pending' : a.agentId, color: c.action, dense: true))),
              row('Agent Type', text(dash(v('agentType')))),
              row('Phone / Mobile', text(dash(v('agentNumber')))),
              row('Email Address', text(dash(v('agentEmail')))),
              row('Operating District', text(dash(v('agentDistrict')))),
              row('Pincode', text(dash(v('pincode')))),
              row('Commission', text(agentCommissionText(a.raw['commission']))),
              row('Portal Login', left(_PortalTag(a.hasLogin))),
              row('Linked Leads', text('${a.leadCount}')),
              row('Linked Customers', text('${a.customerCount}')),
              row('Office Address', text(dash(v('address')))),
              row('Additional Notes', text(dash(v('notes')))),
            ],
          ),
        ),
      ],
    );
  }
}
