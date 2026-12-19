import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'contacts_pager.dart';
import 'contacts_transfer.dart';

// Contact Management (erp/crm-sales/contacts): Lead / Customer / Company /
// Staff / Additional contact directories (server-paged), district and
// category filters, the five directory KPIs, Additional contact CRUD with its
// overview, the category master, import and export.

/// Tabs: (key, title, stats key).
const contactTabs = [
  ('leads', 'Lead Contacts', 'leadCount'),
  ('customers', 'Customer Contacts', 'customerCount'),
  ('companyContacts', 'Company Contacts', 'companyContactCount'),
  ('staff', 'Staff Contacts', 'staffCount'),
  ('additional', 'Additional Contacts', 'additionalCount'),
];

/// KPI cards: (title, stats key, subtext).
const contactKpis = [
  ('Lead Contacts', 'leadCount', 'Active leads'),
  ('Customer Contacts', 'customerCount', 'Converted customers'),
  ('Company Contacts', 'companyContactCount', 'B2B accounts'),
  ('Staff Contacts', 'staffCount', 'Internal team'),
  ('Additional Contacts', 'additionalCount', 'Custom directory'),
];

/// The tab title with its count badge (hidden at 0, "9999+" above 9999).
String contactTabTitle(String title, num count) =>
    count <= 0 ? title : '$title (${count > 9999 ? '9999+' : count.toInt()})';

/// "District & Location" cell: "Location, District" with [fallback] for a
/// missing district.
String contactLocationText(String location, String district, String fallback) =>
    '${location.isNotEmpty ? '$location, ' : ''}${district.isEmpty ? fallback : district}';

final _phonePattern = RegExp(r'^[0-9+\s-]{7,15}$');
final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

const _cyan = Color(0xFF0891B2);
const _purple = Color(0xFF7C3AED);
const _geekblue = Color(0xFF2F54EB);

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: contactTabs.length, vsync: this)..addListener(_onTab);
  int _tabIndex = 0;
  String _search = '';
  int _searchVersion = 0;
  Set<String> _districts = {};
  Set<String> _categories = {};
  int _page = 1;
  int _pageSize = 10;
  Json _stats = const {};
  List<Json> _categoryMaster = const [];

  List<ContactRow> _rows = const [];
  int _total = 0;
  bool _loading = false;
  Object? _error;
  int _request = 0;

  String get _tab => contactTabs[_tabIndex].$1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reload();
      _loadCategories();
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// handleTabChange: page 1 and the search, districts and categories cleared.
  void _onTab() {
    if (_tabs.indexIsChanging || _tabs.index == _tabIndex) return;
    setState(() {
      _tabIndex = _tabs.index;
      _page = 1;
      _search = '';
      _searchVersion++;
      _districts = {};
      _categories = {};
    });
    _reload();
  }

  Future<void> _loadCategories() async {
    try {
      final list = await CrmRecordsRepository.of(context).contactCategories();
      if (mounted) setState(() => _categoryMaster = list);
    } catch (_) {}
  }

  List<String> get _categoryNames =>
      _categoryMaster.map((c) => str(c, const ['name'])).where((s) => s.isNotEmpty).toList();

  String? get _districtParam => _districts.isEmpty ? null : _districts.join(',');
  String? get _categoryParam => _tab == 'additional' && _categories.isNotEmpty ? _categories.join(',') : null;

  Future<void> _reload() => Future.wait([_loadPage(), _loadStats()]);

  /// GET /contacts/stats with the search, districts and (Additional) categories.
  Future<void> _loadStats() async {
    try {
      final s = await CrmRecordsRepository.of(
        context,
      ).contactStats(search: _search.isEmpty ? null : _search, district: _districtParam, category: _categoryParam);
      if (mounted) setState(() => _stats = s);
    } catch (_) {}
  }

  Future<void> _loadPage() async {
    final req = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await CrmRecordsRepository.of(context).contacts(
        _tab,
        page: _page,
        limit: _pageSize,
        search: _search,
        district: _districtParam,
        category: _categoryParam,
      );
      if (!mounted || req != _request) return;
      setState(() {
        _rows = res.items;
        _total = res.total;
      });
    } catch (e) {
      if (mounted && req == _request) {
        setState(() {
          _error = e;
          _rows = const [];
          _total = 0;
        });
      }
    } finally {
      if (mounted && req == _request) setState(() => _loading = false);
    }
  }

  void _setFilters(VoidCallback change) {
    setState(() {
      change();
      _page = 1;
    });
    _reload();
  }

  Future<void> _pickDistricts() async {
    final picked = await _showMultiPick(
      context,
      title: 'All Districts',
      options: tamilNaduDistricts,
      selected: _districts,
    );
    if (picked != null) _setFilters(() => _districts = picked);
  }

  Future<void> _pickCategories() async {
    final picked = await _showMultiPick(
      context,
      title: 'All Categories',
      options: _categoryNames,
      selected: _categories,
    );
    if (picked != null) _setFilters(() => _categories = picked);
  }

  void _categoryDeleted(String name) {
    if (_categories.contains(name)) _setFilters(() => _categories = {..._categories}..remove(name));
  }

  Future<void> _manageCategories() async {
    await showPanelSheet<void>(
      context,
      title: 'Manage Contact Categories',
      builder: (_) => _CategoryManager(onDeleted: _categoryDeleted),
    );
    _loadCategories();
  }

  Future<void> _editContact([ContactRow? row]) async {
    final body = await showPanelSheet<Json>(
      context,
      title: row == null ? 'Add New Contact' : 'Edit Contact Details',
      builder: (_) => _AdditionalContactForm(
        initial: row,
        categories: _categoryNames,
        onCategoriesChanged: _loadCategories,
        onManageCategories: _manageCategories,
      ),
    );
    if (body == null || !mounted) return;
    final repo = CrmRecordsRepository.of(context);
    final name = str(body, const ['name']);
    final ok = await crmRun(
      context,
      () => row == null ? repo.createContact(body) : repo.updateContact(row.id, body),
      success: row == null ? 'Contact "$name" created successfully!' : 'Contact "$name" updated successfully!',
    );
    if (ok) _reload();
  }

  Future<void> _viewContact(ContactRow row, {required bool canUpdate}) async {
    final edit = await showPanelSheet<bool>(
      context,
      title: 'Contact Overview',
      builder: (_) => _ContactOverview(row: row, canUpdate: canUpdate),
    );
    if (edit == true && mounted) _editContact(row);
  }

  /// ImportContactsModal — Additional contacts only.
  Future<void> _import() async {
    final repo = CrmRecordsRepository.of(context);
    final superAdmin = staffPermissions(context, listen: false).isSuperAdmin;
    if (await showCrmImport(context, contactImportSpec(repo, _categoryNames, superAdmin: superAdmin))) {
      _loadCategories();
      _reload();
    }
  }

  Future<void> _deleteContact(ContactRow row) async {
    final name = str(row.raw, const ['name']);
    final ok = await confirmAction(
      context,
      title: 'Delete contact "$name"?',
      message: 'Are you sure you want to permanently delete this contact?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (await crmRun(
      context,
      () => CrmRecordsRepository.of(context).deleteContact(row.id),
      success: 'Contact "$name" deleted.',
    )) {
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    // Contacts.jsx: hasPermission('crm-sales', 'contacts', action), and
    // canImport (= the create right) / canExport on contacts or contacts-list.
    bool right(String action) =>
        p.isSuperAdmin ||
        p.hasPermission(ModuleKeys.crm, submodule: 'contacts', action: action) ||
        p.hasPermission(ModuleKeys.crm, submodule: 'contacts', page: 'contacts-list', action: action);
    final canCreate = p.isSuperAdmin || p.canCreate(ModuleKeys.crm, 'contacts');
    final canUpdate = p.isSuperAdmin || p.canUpdate(ModuleKeys.crm, 'contacts');
    final canDelete = p.isSuperAdmin || p.canDelete(ModuleKeys.crm, 'contacts');
    final canImport = right('create');
    final canExport = right('export');
    final additional = _tab == 'additional';
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'contacts',
      title: 'Contact Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Contact Management')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(tooltip: 'Refresh directory', onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in contactTabs) Tab(text: contactTabTitle(t.$2, numOr(_stats, [t.$3])))],
          ),
        ),
        floatingActionButton: additional && canCreate
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => _editContact(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Contact'),
              )
            : null,
        body: Column(
          children: [
            CrmActionBar([
              if (canDelete)
                CrmAction(
                  'Deleted History',
                  Icons.history_rounded,
                  () => showDeletedHistory(
                    context,
                    entityType: 'contact',
                    title: 'Deleted Contacts History',
                    onRestored: _reload,
                  ),
                ),
              if (canExport)
                CrmAction(
                  'Export',
                  Icons.download_rounded,
                  () => exportContactsFlow(
                    context,
                    tab: _tab,
                    search: _search,
                    district: _districtParam,
                    category: _categories.isEmpty ? null : _categories.join(','),
                    loadedRows: [for (final r in _rows) r.raw],
                  ),
                ),
              if (canImport && additional) CrmAction('Import', Icons.upload_file_rounded, _import),
              if (p.isSuperAdmin && additional) CrmAction('Categories', Icons.sell_outlined, _manageCategories),
            ]),
            Expanded(child: _body(context, canUpdate: canUpdate, canDelete: canDelete)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, {required bool canUpdate, required bool canDelete}) {
    final c = context.panel;
    final additional = _tab == 'additional';
    final hasFilters = _search.isNotEmpty || _districts.isNotEmpty || _categories.isNotEmpty;
    final kpiColors = [c.action, c.primary, _cyan, _purple, c.success];
    const kpiIcons = [
      Icons.groups_2_outlined,
      Icons.storefront_outlined,
      Icons.apartment_rounded,
      Icons.badge_outlined,
      Icons.contact_phone_outlined,
    ];
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
        children: [
          Text(
            'Centrally manage and access verified contact numbers across Leads, Customers, Companies, '
            'Employees, and Custom Contacts.',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          PanelSearchField(
            key: ValueKey('search-$_searchVersion'),
            hint: 'Search by name, phone, email, company...',
            onChanged: (v) {
              if (v == _search) return;
              _setFilters(() => _search = v);
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ActionChip(
                avatar: const Icon(Icons.map_outlined, size: 16),
                label: Text(_districts.isEmpty ? 'All Districts' : '${_districts.length} District(s)'),
                onPressed: _pickDistricts,
              ),
              if (additional)
                ActionChip(
                  avatar: const Icon(Icons.category_outlined, size: 16),
                  label: Text(
                    _categories.isEmpty
                        ? 'All Categories'
                        : '${_categories.length} Categor${_categories.length == 1 ? 'y' : 'ies'}',
                  ),
                  onPressed: _pickCategories,
                ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Showing ${_rows.length} of $_total contacts',
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
              ),
              TextButton.icon(
                onPressed: hasFilters
                    ? () => _setFilters(() {
                        _search = '';
                        _searchVersion++;
                        _districts = {};
                        _categories = {};
                      })
                    : null,
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('Reset'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          KpiGrid(
            tiles: [
              for (var i = 0; i < contactKpis.length; i++)
                CrmKpi(
                  label: contactKpis[i].$1,
                  value: Fmt.number(numOr(_stats, [contactKpis[i].$2])),
                  caption: contactKpis[i].$3,
                  icon: kpiIcons[i],
                  color: kpiColors[i],
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_error != null && _rows.isEmpty)
            MessageView.error(_error!, onRetry: _reload)
          else if (_rows.isEmpty && _loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_rows.isEmpty)
            MessageView(
              icon: Icons.contacts_outlined,
              title: 'No contacts found in ${_tab.toUpperCase()} directory.',
            )
          else ...[
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            for (final row in _rows) ...[
              _ContactCard(
                row: row,
                tab: _tab,
                onView: additional ? () => _viewContact(row, canUpdate: canUpdate) : null,
                onEdit: additional && canUpdate ? () => _editContact(row) : null,
                onDelete: additional && canDelete ? () => _deleteContact(row) : null,
              ),
              const SizedBox(height: 8),
            ],
          ],
          if (_total > 0)
            ContactsPager(
              summary: contactRangeText(_total, _page, _pageSize, 'contacts'),
              total: _total,
              page: _page,
              pageSize: _pageSize,
              sizes: const [10, 25, 50, 100],
              onPage: (p) {
                setState(() => _page = p);
                _loadPage();
              },
              onPageSize: (s) {
                setState(() {
                  _pageSize = s;
                  _page = 1;
                });
                _loadPage();
              },
            ),
        ],
      ),
    );
  }
}

// ─── Cards ───────────────────────────────────────────────────────────────────

/// One directory row, laid out per tab with the web table's columns.
class _ContactCard extends StatelessWidget {
  const _ContactCard({required this.row, required this.tab, this.onView, this.onEdit, this.onDelete});
  final ContactRow row;
  final String tab;
  final VoidCallback? onView;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final raw = row.raw;
    String v(String k) => str(raw, [k]);
    final name = v('name');
    final email = _Kv('Email', _EmailText(v('email')));
    final created = _Kv('Created Date', _text(context, Fmt.date(row.createdAt)));

    Widget header(Widget avatar, List<Widget> lines) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        avatar,
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines),
        ),
        crmMenu(context, [
          if (onView != null) CrmMenuItem('View Contact Details', Icons.visibility_outlined, onView!),
          if (onEdit != null) CrmMenuItem('Edit Contact', Icons.edit_outlined, onEdit!),
          if (onDelete != null)
            CrmMenuItem('Delete Contact', Icons.delete_outline_rounded, onDelete!, destructive: true),
        ]),
      ],
    );
    Widget title(String text) => Text(
      text,
      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
    );

    final List<Widget> body;
    VoidCallback? onTap = onView;
    switch (tab) {
      case 'leads':
        body = [
          header(_Letter(name, 'L', c.action), [
            title(name),
            if (v('category').isNotEmpty) _gap(Pill(v('category'), color: c.action, dense: true)),
          ]),
          _PhoneBlock(phone: v('phone'), name: name),
          email,
          _Kv(
            'Lead ID & Status',
            _wrap([
              _text(context, v('referenceId').isEmpty ? '—' : v('referenceId'), bold: true),
              Pill(v('status').isEmpty ? 'New Lead' : v('status'), color: c.primary, dense: true),
            ]),
          ),
          _Kv('District & Location', _text(context, contactLocationText(v('location'), v('district'), 'Tamil Nadu'))),
          _Kv(
            'Assigned Staff',
            v('assignedTo').isEmpty
                ? Align(alignment: Alignment.centerLeft, child: Pill('Unassigned', color: c.textSubtle, dense: true))
                : _text(context, v('assignedTo'), bold: true),
          ),
          created,
        ];
      case 'customers':
        body = [
          header(_Letter(name, 'C', c.primary), [
            title(name),
            if (v('company').isNotEmpty)
              Row(
                children: [
                  Icon(Icons.apartment_rounded, size: 12, color: c.textMuted),
                  const SizedBox(width: 4),
                  Expanded(child: Text(v('company'), style: AppFonts.panel(size: 11.5, color: c.textMuted))),
                ],
              ),
          ]),
          _PhoneBlock(phone: v('phone'), name: name),
          email,
          _Kv(
            'Customer ID',
            _wrap([Pill(v('referenceId').isEmpty ? 'Customer' : v('referenceId'), color: _cyan, dense: true)]),
          ),
          _Kv('District & Location', _text(context, contactLocationText(v('location'), v('district'), 'Tamil Nadu'))),
          _Kv('Status', _wrap([Pill(v('status').isEmpty ? 'Active' : v('status'), color: c.success, dense: true)])),
          created,
        ];
      case 'staff':
        final active = raw['isActive'] == true;
        body = [
          header(_Letter(name, 'S', _purple, image: v('profileImage')), [
            title(name),
            if (v('designation').isNotEmpty) _gap(Pill(v('designation'), color: _purple, dense: true)),
          ]),
          _PhoneBlock(phone: v('phone'), name: name),
          email,
          _Kv('Role & Access', _wrap([Pill(v('role').isEmpty ? 'Staff' : v('role'), color: _geekblue, dense: true)])),
          _Kv('Location', _text(context, contactLocationText(v('location'), v('district'), 'HQ'))),
          _Kv(
            'Status',
            _wrap([Pill(active ? 'Active' : 'Inactive', color: active ? c.success : c.textSubtle, dense: true)]),
          ),
        ];
      case 'companyContacts':
        final companyRef = row.companyRef;
        final company = v('company');
        onTap = companyRef.isEmpty ? null : () => context.push('/staff/companies/$companyRef');
        body = [
          header(_Letter('', '', c.primary, icon: Icons.apartment_rounded), [
            Text(
              company.isEmpty ? '—' : company,
              style: AppFonts.panel(
                size: 14,
                weight: FontWeight.w700,
                color: companyRef.isEmpty ? c.textPrimary : c.primary,
              ),
            ),
            if (v('referenceId').isNotEmpty)
              Text(v('referenceId'), style: AppFonts.panel(size: 11, color: c.textMuted)),
          ]),
          _Kv('Company Phone Number', _PhoneBlock(phone: v('companyPhone'), name: company, inline: true)),
          _Kv(
            'Contact Name',
            _wrap([
              _text(context, name.isEmpty ? 'Unnamed Contact' : name, bold: true),
              row.isPrimary
                  ? Pill('Primary', color: c.action, dense: true)
                  : Pill('Contact Person', color: c.primary, dense: true),
            ]),
          ),
          _Kv('Designation', _text(context, v('designation').isEmpty ? '—' : v('designation'))),
          email,
          _Kv(
            'District & Location',
            _text(
              context,
              [v('district'), v('location')].where((s) => s.isNotEmpty).join(', ').ifEmpty('—'),
            ),
          ),
        ];
      default:
        body = [
          header(_Letter(name, 'A', c.success), [
            title(name),
            _gap(Pill(v('category').isEmpty ? 'General' : v('category'), color: c.success, dense: true)),
          ]),
          _PhoneBlock(phone: v('phone'), name: name),
          _Kv(
            'Company / Designation',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _text(context, v('company').isEmpty ? '—' : v('company'), bold: true),
                if (v('designation').isNotEmpty)
                  Text(v('designation'), style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              ],
            ),
          ),
          email,
          _Kv(
            'District & Location',
            _text(context, v('district').ifEmpty(v('location')).ifEmpty('—')),
          ),
          _Kv(
            'Created By',
            _wrap([
              Pill(v('createdByName').isEmpty ? 'Admin' : v('createdByName'), color: c.textSecondary, dense: true),
            ]),
          ),
        ];
    }
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: body),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
  String? get nullIfEmpty => isEmpty ? null : this;
}

Widget _gap(Widget child) => Padding(padding: const EdgeInsets.only(top: 3), child: child);

Widget _wrap(List<Widget> children) =>
    Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: children);

Widget _text(BuildContext context, String text, {bool bold = false}) {
  final c = context.panel;
  return Text(
    text,
    style: AppFonts.panel(
      size: 12.5,
      weight: bold ? FontWeight.w600 : FontWeight.w400,
      color: bold ? c.textPrimary : c.textSecondary,
    ),
  );
}

/// Label / value line of a contact card.
class _Kv extends StatelessWidget {
  const _Kv(this.label, this.child);
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Avatar with the name's first letter ([fallback] when unnamed), a photo or
/// an icon.
class _Letter extends StatelessWidget {
  const _Letter(this.name, this.fallback, this.color, {this.image = '', this.icon});
  final String name;
  final String fallback;
  final Color color;
  final String image;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final letter = (name.isEmpty ? fallback : name).characters.firstOrNull?.toUpperCase() ?? '';
    final initial = Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.2 : 0.12),
        shape: BoxShape.circle,
      ),
      child: icon != null
          ? RpcIcon(icon!, size: 19, color: color)
          : Text(letter, style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: color)),
    );
    if (image.isEmpty) return initial;
    return ClipOval(
      child: Image.network(
        image,
        width: 38,
        height: 38,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => initial,
      ),
    );
  }
}

class _EmailText extends StatelessWidget {
  const _EmailText(this.email);
  final String email;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (email.isEmpty) return Text('—', style: AppFonts.panel(size: 12.5, color: c.textMuted));
    return InkWell(
      onTap: () => sendEmail(email),
      child: Text(email, style: AppFonts.panel(size: 12.5, color: c.primary)),
    );
  }
}

Future<void> _copyPhone(BuildContext context, String phone, String name) async {
  if (phone.isEmpty) {
    showSnack(context, 'No phone number to copy.');
    return;
  }
  final n = phone.replaceAll(RegExp(r'[^\d+]'), '');
  await Clipboard.setData(ClipboardData(text: n));
  if (context.mounted) showSnack(context, 'Copied ${name.isNotEmpty ? "$name's" : ''} number: $n');
}

/// The phone cell: formatted number with Copy, Call and WhatsApp, or
/// "No phone provided".
class _PhoneBlock extends StatelessWidget {
  const _PhoneBlock({required this.phone, required this.name, this.inline = false});
  final String phone;
  final String name;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final shown = contactPhoneDisplay(phone);
    final Widget content;
    if (shown == null) {
      content = Align(
        alignment: Alignment.centerLeft,
        child: Pill('No phone provided', color: c.textSubtle, dense: true),
      );
    } else {
      final linkable = contactDialDigits(phone).isNotEmpty;
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  shown,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              IconButton(
                tooltip: 'Copy Phone Number',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () => _copyPhone(context, phone, name),
                icon: Icon(Icons.copy_rounded, color: c.textMuted),
              ),
            ],
          ),
          if (linkable)
            Wrap(
              spacing: 6,
              children: [
                _LinkChip(
                  icon: RpcIcons.call,
                  label: 'Call',
                  color: c.success,
                  onTap: () => callNumber(phone),
                ),
                _LinkChip(
                  icon: RpcIcons.whatsapp,
                  label: 'WhatsApp',
                  color: RpcIcons.whatsappGreen,
                  onTap: () => openWhatsApp(phone),
                ),
              ],
            ),
        ],
      );
    }
    if (inline) return content;
    return Padding(padding: const EdgeInsets.only(top: 8, right: 10), child: content);
  }
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = context.panel.isDark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: dark ? 0.18 : 0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            RpcIcon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Text(label, style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: color)),
          ],
        ),
      ),
    );
  }
}

// ─── Contact Overview (Additional contacts) ──────────────────────────────────

/// Pops true when "Edit Contact" is pressed.
class _ContactOverview extends StatelessWidget {
  const _ContactOverview({required this.row, required this.canUpdate});
  final ContactRow row;
  final bool canUpdate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final raw = row.raw;
    String v(String k) => str(raw, [k]);
    final name = v('name');
    Widget line(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 13, color: c.textMuted)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: color ?? c.textSecondary),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.bgSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderCard),
          ),
          child: Row(
            children: [
              _Letter(name, 'C', c.success),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary)),
                    const SizedBox(height: 4),
                    _wrap([
                      Pill(v('category').isEmpty ? 'General' : v('category'), color: c.success, dense: true),
                      if (v('company').isNotEmpty)
                        Text('at ${v('company')}', style: AppFonts.panel(size: 12, color: c.textMuted)),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        line('Phone:', contactPhoneDisplay(v('phone')) ?? '—', color: c.textPrimary),
        if (v('phone').isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _copyPhone(context, v('phone'), name),
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  label: const Text('Copy'),
                ),
                _LinkChip(icon: RpcIcons.call, label: 'Call', color: c.success, onTap: () => callNumber(v('phone'))),
                _LinkChip(
                  icon: RpcIcons.whatsapp,
                  label: 'WhatsApp',
                  color: RpcIcons.whatsappGreen,
                  onTap: () => openWhatsApp(v('phone')),
                ),
              ],
            ),
          ),
        const Divider(height: 16),
        line('Email:', v('email').ifEmpty('—'), color: c.primary),
        line('Designation:', v('designation').ifEmpty('—')),
        line('District / Location:', contactLocationText(v('location'), v('district'), 'Tamil Nadu')),
        if (v('notes').isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.bgSubtle,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Notes:', style: AppFonts.panel(size: 12, color: c.textMuted)),
                const SizedBox(height: 4),
                Text(v('notes'), style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Text('Created By:', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              const Spacer(),
              Text(
                '${v('createdByName')} on ${Fmt.date(row.createdAt)}',
                style: AppFonts.panel(size: 11.5, color: c.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
            ),
            if (canUpdate) ...[
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: c.action),
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit Contact'),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

// ─── Filters ─────────────────────────────────────────────────────────────────

Future<Set<String>?> _showMultiPick(
  BuildContext context, {
  required String title,
  required List<String> options,
  required Set<String> selected,
}) {
  return showPanelSheet<Set<String>>(
    context,
    title: title,
    builder: (_) => _MultiPick(options: options, selected: selected),
  );
}

class _MultiPick extends StatefulWidget {
  const _MultiPick({required this.options, required this.selected});
  final List<String> options;
  final Set<String> selected;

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
                label: Text(o),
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

// ─── Add / Edit Additional contact ───────────────────────────────────────────

/// Validation of the Add / Edit contact form (null when valid).
String? contactNameError(String v) {
  if (v.trim().isEmpty) return 'Contact name is required';
  if (v.length > 100) return 'Name cannot exceed 100 characters';
  return null;
}

String? contactPhoneError(String v) {
  if (v.trim().isEmpty) return 'Phone number is required';
  if (!_phonePattern.hasMatch(v.trim())) return 'Please enter a valid phone number (min 7 digits)';
  return null;
}

String? contactEmailError(String v) =>
    v.trim().isEmpty || _emailPattern.hasMatch(v.trim()) ? null : 'Please enter a valid email address';

class _AdditionalContactForm extends StatefulWidget {
  const _AdditionalContactForm({
    this.initial,
    required this.categories,
    required this.onCategoriesChanged,
    required this.onManageCategories,
  });
  final ContactRow? initial;
  final List<String> categories;
  final Future<void> Function() onCategoriesChanged;
  final Future<void> Function() onManageCategories;

  @override
  State<_AdditionalContactForm> createState() => _AdditionalContactFormState();
}

class _AdditionalContactFormState extends State<_AdditionalContactForm> {
  final _formKey = GlobalKey<FormState>();
  late final Json _raw = widget.initial?.raw ?? const {};
  String _v(String k) => str(_raw, [k]);
  late final _name = TextEditingController(text: _v('name'));
  late final _phone = TextEditingController(text: _v('phone'));
  late final _email = TextEditingController(text: _v('email'));
  late final _company = TextEditingController(text: _v('company'));
  late final _designation = TextEditingController(text: _v('designation'));
  late final _location = TextEditingController(text: _v('location'));
  late final _notes = TextEditingController(text: _v('notes'));
  // openCreate: the first category and "Erode"; openEdit: the record's
  // category (or "General") and district.
  late String? _category = widget.initial == null
      ? widget.categories.firstOrNull
      : _v('category').ifEmpty('General');
  late String? _district = widget.initial == null ? 'Erode' : _v('district').nullIfEmpty;
  late List<String> _categoryNames = [...widget.categories];

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _company, _designation, _location, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _addCategory() async {
    final name = await promptText(
      context,
      title: 'Add category',
      label: 'Type new category...',
      confirmLabel: 'Add',
      required: false,
      maxLines: 1,
    );
    if (name == null || !mounted) return;
    if (name.trim().isEmpty) {
      showSnack(context, 'Please enter a category name');
      return;
    }
    final t = name.trim();
    final ok = await crmRun(
      context,
      () => CrmRecordsRepository.of(context).addContactCategory(t),
      success: 'Category "$t" added successfully!',
    );
    if (!ok || !mounted) return;
    setState(() {
      _categoryNames = {..._categoryNames, t}.toList();
      _category = t;
    });
    widget.onCategoriesChanged();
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

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final superAdmin = staffPermissions(context).isSuperAdmin;
    final categories = {..._categoryNames, ?_category}.toList();
    final districts = {...tamilNaduDistricts, ?_district}.toList();
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(
            _name,
            'Full Name',
            hint: 'e.g. Ramesh Kumar',
            required: true,
            icon: Icons.person_outline_rounded,
            validator: contactNameError,
          ),
          const SizedBox(height: 10),
          _field(
            _phone,
            'Phone Number',
            hint: 'e.g. 9876543210',
            required: true,
            keyboardType: TextInputType.phone,
            icon: RpcIcons.call,
            validator: contactPhoneError,
          ),
          const SizedBox(height: 10),
          _field(
            _email,
            'Email Address',
            hint: 'e.g. ramesh@example.com',
            keyboardType: TextInputType.emailAddress,
            icon: RpcIcons.mail,
            validator: contactEmailError,
          ),
          const SizedBox(height: 10),
          _field(_company, 'Company / Entity', hint: 'e.g. RK Foundations', icon: Icons.apartment_rounded),
          const SizedBox(height: 10),
          _field(_designation, 'Designation / Role', hint: 'e.g. Chief Contractor', icon: Icons.badge_outlined),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PanelDropdown<String>(
                  key: ValueKey('cat-$_category-${categories.length}'),
                  label: 'Contact Category',
                  value: _category,
                  items: categories,
                  hint: superAdmin ? 'Select or add category' : 'Select category',
                  icon: Icons.category_outlined,
                  onChanged: (v) => setState(() => _category = v),
                ),
              ),
              if (superAdmin) ...[
                IconButton(
                  tooltip: 'Add category',
                  onPressed: _addCategory,
                  icon: Icon(Icons.add_circle_outline_rounded, color: c.action),
                ),
                TextButton(
                  onPressed: () async {
                    final repo = CrmRecordsRepository.of(context);
                    await widget.onManageCategories();
                    final names = await repo.contactCategories().catchError((_) => <Json>[]);
                    if (!mounted) return;
                    setState(() {
                      _categoryNames = names.map((x) => str(x, const ['name'])).where((s) => s.isNotEmpty).toList();
                      if (_category != null && !_categoryNames.contains(_category)) _category = null;
                    });
                  },
                  child: const Text('Manage'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          PanelDropdown<String>(
            label: 'District',
            value: _district,
            items: districts,
            icon: Icons.map_outlined,
            onChanged: (v) => setState(() => _district = v),
          ),
          const SizedBox(height: 10),
          _field(_location, 'Location / City', hint: 'e.g. Perundurai Road, Erode', icon: Icons.place_outlined),
          const SizedBox(height: 10),
          _field(
            _notes,
            'Notes & Background Info',
            hint: 'Additional remarks, supplier details, or reference history...',
            maxLines: 3,
            icon: Icons.notes_rounded,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c.action),
                  onPressed: () {
                    if (!(_formKey.currentState?.validate() ?? false)) return;
                    Navigator.pop(context, <String, dynamic>{
                      'name': _name.text.trim(),
                      'phone': _phone.text.trim(),
                      'email': _email.text.trim(),
                      'company': _company.text.trim(),
                      'designation': _designation.text.trim(),
                      'category': _category ?? '',
                      'district': _district ?? '',
                      'location': _location.text.trim(),
                      'notes': _notes.text.trim(),
                    });
                  },
                  child: Text(widget.initial == null ? 'Create Contact' : 'Update Contact'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Manage Contact Categories (super admin) ─────────────────────────────────

class _CategoryManager extends StatefulWidget {
  const _CategoryManager({required this.onDeleted});
  final void Function(String name) onDeleted;

  @override
  State<_CategoryManager> createState() => _CategoryManagerState();
}

class _CategoryManagerState extends State<_CategoryManager> {
  late Future<List<Json>> _future = CrmRecordsRepository.of(context).contactCategories();
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _future = CrmRecordsRepository.of(context).contactCategories());

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, 'Please enter a category name');
      return;
    }
    if (await crmRun(
      context,
      () => CrmRecordsRepository.of(context).addContactCategory(name),
      success: 'Category "$name" added successfully!',
    )) {
      _name.clear();
      _reload();
    }
  }

  Future<void> _delete(Json cat) async {
    final name = str(cat, const ['name']);
    final ok = await confirmAction(
      context,
      title: 'Delete Category',
      message: 'Are you sure you want to delete "$name"?',
      confirmLabel: 'Yes, Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (await crmRun(
      context,
      () => CrmRecordsRepository.of(context).deleteContactCategory(idOf(cat)),
      success: 'Category "$name" deleted!',
    )) {
      widget.onDeleted(name);
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Add or delete contact categories dynamically. Changes update all category dropdowns and filters in real time.',
          style: AppFonts.panel(size: 13, color: c.textMuted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _name,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
                decoration: const InputDecoration(hintText: 'Enter new category name...'),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: c.action),
              onPressed: _add,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Category'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<Json>>(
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
            if (list.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No categories added yet',
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 13, color: c.textMuted),
                ),
              );
            }
            return Column(
              children: [
                for (final cat in list)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                    decoration: BoxDecoration(
                      color: c.bgSubtle,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Pill(str(cat, const ['name']), color: c.action),
                        const Spacer(),
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: c.danger),
                          onPressed: () => _delete(cat),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: const Text('Delete'),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.action),
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
