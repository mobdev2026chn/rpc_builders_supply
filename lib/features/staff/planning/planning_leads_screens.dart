import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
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

// ═══════════════════════════════════════════════════════════════════════════
// List — live web "Planning CRM Leads & Follow-ups" (U3e): Kanban Board
// (page 1, limit 200, grouped by stage) or Table View (paged, 50 per page).
// ═══════════════════════════════════════════════════════════════════════════

class PlanningLeadsScreen extends StatefulWidget {
  const PlanningLeadsScreen({super.key});

  @override
  State<PlanningLeadsScreen> createState() => _PlanningLeadsScreenState();
}

class _PlanningLeadsScreenState extends State<PlanningLeadsScreen> {
  String _view = 'kanban';
  String _search = '';
  String _status = 'ALL';
  String _building = 'ALL';
  String _priority = 'ALL';
  int _page = 1;
  int _pageSize = 50;
  int _searchKey = 0;

  List<PlanningLead>? _items;
  int _total = 0;
  bool _loading = false;
  Object? _error;
  int _seq = 0;

  bool get _kanban => _view == 'kanban';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() => _loading = true);
    try {
      final res = await PlanningRepository.of(context).leads(
        page: _kanban ? 1 : _page,
        limit: _kanban ? 200 : _pageSize,
        search: _search,
        status: _status == 'ALL' ? null : _status,
        buildingType: _building == 'ALL' ? null : _building,
        priority: _priority == 'ALL' ? null : _priority,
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

  void _reset() => _set(() {
    _search = '';
    _status = 'ALL';
    _building = 'ALL';
    _priority = 'ALL';
    _page = 1;
    _searchKey++;
  });

  Future<void> _after(Future<bool> action) async {
    if (await action) _load();
  }

  Widget _tile(PlanningLead l) => PlanningLeadTile(
    lead: l,
    kanban: _kanban,
    onFollowUp: () => _after(logPlanningFollowUp(context, l)),
    onConvert: () => _after(convertPlanningLead(context, l)),
    onEdit: () => _after(editPlanningLead(context, l)),
    onDelete: () => _after(deletePlanningLead(context, l, kanban: _kanban)),
    onStatusChange: _kanban ? (s) => _after(movePlanningLead(context, l, s)) : null,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return RequireAccess(
      module: ModuleKeys.planning,
      title: 'Planning Leads',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Planning CRM Leads')),
flexibleSpace: const AppBarSkyline(),
          actions: [IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: const Color(0xFF1890FF),
          foregroundColor: Colors.white,
          onPressed: () => _after(context.push<bool>('/staff/planning/leads/new').then((v) => v == true)),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add New Lead'),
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
                  'Planning CRM Leads & Follow-ups',
                  'Capture architectural inquiries, track pipeline stages on the Kanban board, log follow-ups, and '
                      'convert to Job Work Orders.',
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'kanban', label: Text('Kanban Board'), icon: Icon(Icons.view_kanban_outlined)),
                    ButtonSegment(value: 'table', label: Text('Table View'), icon: Icon(Icons.table_rows_outlined)),
                  ],
                  selected: {_view},
                  onSelectionChanged: (v) => _set(() => _view = v.first),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: PanelSearchField(
                  key: ValueKey('search-$_searchKey'),
                  hint: 'Search by client name, phone, location, lead #...',
                  onChanged: (v) => _set(() {
                    _search = v;
                    _page = 1;
                  }),
                ),
              ),
              PlanningFilterRow(
                onReset: _reset,
                selects: [
                  PlanningSelect(
                    value: _status,
                    options: [('ALL', 'All Pipeline Stages'), for (final s in planningLeadStatuses) (s.$1, s.$2)],
                    onChanged: (v) => _set(() {
                      _status = v;
                      _page = 1;
                    }),
                  ),
                  PlanningSelect(
                    value: _building,
                    options: [('ALL', 'All Property Types'), for (final t in leadFilterBuildingTypes) (t, t)],
                    onChanged: (v) => _set(() {
                      _building = v;
                      _page = 1;
                    }),
                  ),
                  PlanningSelect(
                    value: _priority,
                    options: [('ALL', 'All Priorities'), for (final p in planningPriorityFilter) (p, p)],
                    onChanged: (v) => _set(() {
                      _priority = v;
                      _page = 1;
                    }),
                  ),
                ],
              ),
              if (_loading && _items != null) const LinearProgressIndicator(minHeight: 2),
              ..._body(c),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(PanelColors c) {
    final items = _items;
    if (items == null) {
      return [
        if (_error != null)
          SizedBox(height: 360, child: MessageView.error(_error!, onRetry: _load))
        else
          const SizedBox(height: 260, child: LoadingView()),
      ];
    }
    const pad = EdgeInsets.fromLTRB(14, 8, 14, 0);
    if (!_kanban) {
      return [
        if (items.isEmpty) const Padding(padding: pad, child: PanelCard(child: InlineEmptyText('No data'))),
        for (final l in items) Padding(padding: pad, child: _tile(l)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: PagerBar(
            total: _total,
            page: _page,
            pageSize: _pageSize,
            sizes: const [10, 20, 50, 100],
            noun: 'leads',
            onPage: (p) => _set(() => _page = p),
            onPageSize: (s) => _set(() {
              _pageSize = s;
              _page = 1;
            }),
          ),
        ),
      ];
    }
    final columns = kanbanColumns(items);
    return [
      for (final s in planningLeadStatuses) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
          child: Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Color(s.$3), width: 3))),
            child: Row(
              children: [
                Expanded(
                  child: Text(s.$2, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: Color(s.$3))),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Color(s.$3).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${columns[s.$1]!.length}',
                    style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: Color(s.$3)),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (columns[s.$1]!.isEmpty)
          Padding(
            padding: pad,
            child: Text('No leads in ${s.$2}', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          )
        else
          for (final l in columns[s.$1]!) Padding(padding: pad, child: _tile(l)),
      ],
    ];
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Create / edit — the web's lead modal (_9)
// ═══════════════════════════════════════════════════════════════════════════

/// `/staff/planning/leads/:id[/edit]` — the web has no lead page, only the
/// edit modal, so both routes open the edit form.
class PlanningLeadEditLoader extends StatelessWidget {
  const PlanningLeadEditLoader({super.key, required this.id, this.initial});
  final String id;
  final PlanningLead? initial;

  @override
  Widget build(BuildContext context) {
    if (initial != null) return PlanningLeadFormScreen(existing: initial);
    return AsyncBuilder<PlanningLead>(
      load: () => PlanningRepository.of(context).lead(id),
      frame: (child) => Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Edit Lead')), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (_, l, _) => PlanningLeadFormScreen(existing: l),
    );
  }
}

class PlanningLeadFormScreen extends StatefulWidget {
  const PlanningLeadFormScreen({super.key, this.existing});
  final PlanningLead? existing;

  @override
  State<PlanningLeadFormScreen> createState() => _PlanningLeadFormScreenState();
}

class _PlanningLeadFormScreenState extends State<PlanningLeadFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _e = widget.existing;
  late final _name = TextEditingController(text: _e?.clientName ?? '');
  late final _phone = TextEditingController(text: _e?.phone ?? '');
  late final _email = TextEditingController(text: _e?.email ?? '');
  late final _location = TextEditingController(text: _e?.location ?? '');
  late final _plot = TextEditingController(text: _e?.plotArea ?? '');
  late final _budget = TextEditingController(text: _e == null ? '' : _plain(_e.estimatedBudget));
  late final _notes = TextEditingController(text: _e?.notes ?? '');
  late String _building = _e == null || _e.buildingType.isEmpty ? 'Residential' : _e.buildingType;
  late String _priority = _e == null || _e.priority.isEmpty ? 'Medium' : _e.priority;
  late String _status = _e == null || _e.status.isEmpty ? 'New' : _e.status;
  late final List<String> _services = [...?_e?.servicesRequired];
  late List<PlanningFile> _existingFiles = _e?.attachments ?? [];
  List<PickedUpload> _newFiles = [];
  bool _saving = false;
  bool _servicesError = false;
  String? _error;

  bool get _editing => _e != null;

  static String _plain(num v) => v % 1 == 0 ? '${v.toInt()}' : '$v';

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _location, _plot, _budget, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final valid = _formKey.currentState!.validate();
    setState(() => _servicesError = _services.isEmpty);
    if (!valid || _services.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = PlanningRepository.of(context);
    try {
      final uploaded = <PlanningFile>[];
      for (final f in _newFiles) {
        uploaded.add(await repo.upload(f, folder: 'lead-attachments'));
      }
      final budgetText = _budget.text.trim().replaceAll(',', '');
      final body = <String, dynamic>{
        'clientName': _name.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'location': _location.text.trim(),
        'buildingType': _building,
        'plotArea': _plot.text.trim(),
        if (budgetText.isNotEmpty || _editing) 'estimatedBudget': num.tryParse(budgetText),
        'servicesRequired': _services,
        'priority': _priority,
        if (_editing) 'status': _status,
        'notes': _notes.text.trim(),
        'attachments': [for (final f in [..._existingFiles, ...uploaded]) f.toJson(category: '')],
      };
      if (_editing) {
        await repo.updateLead(_e!.id, body);
      } else {
        await repo.createLead(body);
      }
      if (!mounted) return;
      showSnack(context, _editing ? 'Planning lead updated successfully' : 'New planning lead added successfully');
      context.pop(true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException && e.message.isNotEmpty ? e.message : 'Operation failed. Please check inputs.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return RequireAccess(
      module: ModuleKeys.planning,
      title: 'Planning Lead',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(_editing ? 'Edit Lead - ${_e!.leadNumber}' : 'New Planning CRM Lead')),
          flexibleSpace: const AppBarSkyline(),
        ),
        bottomNavigationBar: SubmitBar(
          label: _editing ? 'Save Changes' : 'Create Lead',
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
                    controller: _name,
                    label: 'Client / Contact Person Name *',
                    hint: 'e.g. Rajesh Kumar',
                    validator: (v) => v.trim().isEmpty ? 'Please enter client name' : null,
                  ),
                  PanelTextField(
                    controller: _phone,
                    label: 'Phone Number *',
                    hint: 'e.g. +91 9876543210',
                    keyboardType: TextInputType.phone,
                    validator: (v) => v.trim().isEmpty ? 'Please enter contact number' : null,
                  ),
                  PanelTextField(
                    controller: _email,
                    label: 'Email Address',
                    hint: 'e.g. rajesh@example.com',
                    keyboardType: TextInputType.emailAddress,
                  ),
                  PanelTextField(
                    controller: _location,
                    label: 'Project / Site Location',
                    hint: 'e.g. Coimbatore, Sector 4',
                  ),
                ],
              ),
              PlanningFormGroup(
                children: [
                  PanelDropdown<String>(
                    label: 'Building / Property Type',
                    value: _building,
                    items: {...planningBuildingTypes, _building}.toList(),
                    onChanged: (v) => setState(() => _building = v ?? _building),
                  ),
                  PanelTextField(controller: _plot, label: 'Plot Dimensions / Area', hint: 'e.g. 2400 sq.ft (40x60)'),
                  PanelTextField(
                    controller: _budget,
                    label: 'Estimated Budget (₹)',
                    hint: 'e.g. 5000000',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                  Text(
                    'Services Required *',
                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in {...planningServices, ..._services})
                        FilterChip(
                          label: Text(s),
                          selected: _services.contains(s),
                          onSelected: (on) => setState(() {
                            on ? _services.add(s) : _services.remove(s);
                            if (_services.isNotEmpty) _servicesError = false;
                          }),
                        ),
                    ],
                  ),
                  if (_servicesError)
                    Text('Select at least one service', style: AppFonts.panel(size: 12, color: c.danger)),
                  PanelDropdown<String>(
                    label: 'Priority',
                    value: _priority,
                    items: {...planningPriorities, _priority}.toList(),
                    onChanged: (v) => setState(() => _priority = v ?? _priority),
                  ),
                  if (_editing)
                    PanelDropdown<String>(
                      label: 'Pipeline Status',
                      value: _status,
                      items: {for (final s in planningLeadStatuses) s.$1, _status}.toList(),
                      itemLabel: leadFormStatusLabel,
                      onChanged: (v) => setState(() => _status = v ?? _status),
                    ),
                  PanelTextField(
                    controller: _notes,
                    label: 'Client Requirements / Notes',
                    hint: 'Provide any special instructions, architectural preferences, or notes...',
                    maxLines: 3,
                  ),
                ],
              ),
              FormSection(
                title: 'Reference Documents / Site Photos / Sketches',
                icon: Icons.attach_file_rounded,
                children: [
                  FilePickField(
                    label: 'Upload Site Photos / Rough Sketches',
                    picked: _newFiles,
                    onPicked: (f) => setState(() => _newFiles = f),
                    existingUrls: [for (final f in _existingFiles) f.fileUrl],
                    onRemoveExisting: (url) => setState(
                      () => _existingFiles = _existingFiles.where((f) => f.fileUrl != url).toList(),
                    ),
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
