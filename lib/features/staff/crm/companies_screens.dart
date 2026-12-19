import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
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
import 'company_detail_data.dart';
import 'lead_inactivity_sheet.dart' show showCrmInactivitySheet;

// Companies (erp/crm-sales/companies, web `KQe`): server search, Type /
// Industry / Location filters, the four KPI cards, the company rows (Company
// ID, Company, Assigned To, Location, Sales, Purchases, actions) with a
// 10-row pager, Export, Inactivity (super admin) and Deleted History.

const companyTypes = [
  'Client / Buyer',
  'Supplier / Vendor',
  'Contractor',
  'Subcontractor',
  'Partner',
  'Manufacturer',
  'Dealer / Distributor',
  'Both (Client & Supplier)',
];

const companyIndustries = [
  'Commercial & Infrastructure',
  'Residential & Commercial',
  'Steel & Fabrication',
  'RMC & Concrete',
  'Government Contracts',
  'Industrial PEB & Warehousing',
  'Civil Contracting & Roads',
  'Raw Materials Supply',
  'Other',
];

const companyStatuses = ['Active', 'Prospect', 'On Hold', 'Inactive'];

const companyPaymentTerms = [
  'Immediate / Advance Payment',
  '7 Days Credit',
  '15 Days Credit',
  '30 Days Credit',
  '45 Days Credit',
  '60 Days Credit',
  '90 Days Credit',
  '50% Advance, Balance on Delivery',
];

class CompanyPerms {
  CompanyPerms(BuildContext context, {bool listen = true}) : p = staffPermissions(context, listen: listen);
  final Permissions p;

  /// Web: hasPermission('crm-sales', 'create' / 'update' / 'delete', 'companies').
  bool get create => p.canCreate(ModuleKeys.crm, 'companies');
  bool get update => p.canUpdate(ModuleKeys.crm, 'companies');
  bool get delete => p.canDelete(ModuleKeys.crm, 'companies');
  bool get superAdmin => p.isSuperAdmin;
  bool get viewCustomers => p.isSuperAdmin || p.hasAccess(ModuleKeys.crm, 'customers');
  bool get attachCustomers =>
      p.isSuperAdmin ||
      (viewCustomers &&
          (p.canUpdate(ModuleKeys.crm, 'customers') ||
              p.canUpdate(ModuleKeys.crm, 'customers', 'customers-create-edit')));
  bool get createRfq =>
      p.canCreate(ModuleKeys.crm, 'customer-rfq') ||
      p.canCreate(ModuleKeys.crm, 'customer-rfq', 'rfq-create');

  /// isSuperAdmin || canExport('crm-sales', 'companies') || canExport(…, 'companies-list').
  bool get export =>
      p.isSuperAdmin ||
      p.hasPermission(ModuleKeys.crm, submodule: 'companies', action: 'export') ||
      p.hasPermission(ModuleKeys.crm, submodule: 'companies', page: 'companies-list', action: 'export');
}

/// The list's type tag: Supplier → purple, Client → blue, else cyan.
Color companyTypeColor(BuildContext context, String type) => switch (companyTypeTone(type)) {
  'purple' => const Color(0xFF7C3AED),
  'blue' => context.panel.info,
  _ => const Color(0xFF0891B2),
};

/// The list's "Delete Company" popconfirm and DELETE /companies/:id.
Future<bool> deleteCompanyFlow(BuildContext context, CompanyRecord company) async {
  final name = str(company.raw, const ['name']);
  final ok = await confirmAction(
    context,
    title: 'Delete Company Account',
    message:
        'Delete company "$name"? All associated plants, sales and purchase records will be permanently removed.',
    confirmLabel: 'Delete Company',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return crmRun(
    context,
    () => CrmRecordsRepository.of(context).deleteCompany(company.id),
    success: 'Company "$name" deleted successfully.',
  );
}

/// Web `Me`: type, industry and city filters (`g4`) over the server-searched
/// list, sorted by name (case-insensitive, ascending).
List<CompanyRecord> filterCompanies(
  List<CompanyRecord> all, {
  Set<String> types = const {},
  Set<String> industries = const {},
  Set<String> locations = const {},
}) {
  String key(CompanyRecord c) => str(c.raw, const ['name']).toLowerCase();
  return all
      .where(
        (c) =>
            companyFilterMatch(str(c.raw, const ['companyType']), types) &&
            companyFilterMatch(str(c.raw, const ['industry']), industries) &&
            companyFilterMatch(str(c.raw, const ['city']), locations),
      )
      .toList()
    ..sort((a, b) => key(a).compareTo(key(b)));
}

class CompaniesListScreen extends StatefulWidget {
  const CompaniesListScreen({super.key});

  @override
  State<CompaniesListScreen> createState() => _CompaniesListScreenState();
}

class _CompaniesListScreenState extends State<CompaniesListScreen> {
  List<CompanyRecord>? _all;
  Object? _error;
  bool _loading = false;
  int _request = 0;
  Json? _stats;
  String _search = '';
  int _searchVersion = 0;
  Set<String> _types = {};
  Set<String> _industries = {};
  Set<String> _locations = {};
  int _page = 1;
  int _pageSize = 10;

  /// lastOrderInactivityDays from GET /settings/crm (super admin only).
  int? _inactivityDays;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _loadStats();
      if (CompanyPerms(context, listen: false).superAdmin) _loadSettings();
    });
  }

  /// GET /companies?search=… (the web searches on the server).
  Future<void> _load() async {
    final req = ++_request;
    setState(() => _loading = true);
    try {
      final list = await CrmRecordsRepository.of(context).companies(search: _search);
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

  Future<void> _loadStats() async {
    try {
      final s = await CrmRecordsRepository.of(context).companyStats();
      if (mounted) setState(() => _stats = s);
    } catch (_) {}
  }

  Future<void> _loadSettings() async {
    try {
      final s = await CrmRecordsRepository.of(context).crmSettings();
      final d = numOrNull(s, const ['lastOrderInactivityDays'])?.toInt();
      if (mounted) setState(() => _inactivityDays = d != null && d > 0 ? d : null);
    } catch (_) {}
  }

  Future<void> _reload() => Future.wait([_load(), _loadStats()]);

  Future<void> _open(CompanyRecord c) async {
    await context.push('/staff/companies/${c.id}', extra: c);
    if (mounted) _reload();
  }

  Future<void> _add() async {
    await context.push('/staff/companies/new');
    if (mounted) _reload();
  }

  Future<void> _openInactivity() async {
    if (await showCrmInactivitySheet(context)) {
      await _loadSettings();
      _reload();
    }
  }

  void _setFilters(VoidCallback change) => setState(() {
    change();
    _page = 1;
  });

  Future<void> _pick(String title, List<String> options, Set<String> selected, ValueChanged<Set<String>> apply) async {
    final picked = await showPanelSheet<Set<String>>(
      context,
      title: title,
      builder: (_) => _MultiPick(options: options, selected: selected),
    );
    if (picked != null) _setFilters(() => apply(picked));
  }

  /// exportExcelCols → RPC_Companies_Directory, over the filtered rows.
  Future<void> _export(List<CompanyRecord> rows) => crmExport(
    context,
    fileBase: 'RPC_Companies_Directory',
    sheetName: 'Companies',
    noun: 'companies',
    headers: const [
      'Company ID',
      'Company Name',
      'Type',
      'Industry',
      'GSTIN',
      'Phone',
      'Email',
      'City',
      'Total Sales (₹)',
      'Total Purchases (₹)',
      'Credit Limit (₹)',
      'Status',
    ],
    rows: [
      for (final x in rows)
        [
          for (final k in const [
            'companyId',
            'name',
            'companyType',
            'industry',
            'gstin',
            'phone',
            'email',
            'city',
            'totalSales',
            'totalPurchases',
            'creditLimit',
            'status',
          ])
            x.raw[k] ?? '',
        ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = CompanyPerms(context);
    final visible = _all == null
        ? const <CompanyRecord>[]
        : filterCompanies(_all!, types: _types, industries: _industries, locations: _locations);
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'companies',
      title: 'Companies',
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Companies'),
                Text(
                  'Manage B2B enterprise accounts, plants & transactions',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
              ],
            ),
          ),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: () async {
                await _reload();
                if (!mounted) return;
                showSnack(this.context, 'Companies refreshed.');
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        floatingActionButton: perms.create
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: _add,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Company'),
              )
            : null,
        body: Column(
          children: [
            CrmActionBar([
              if (perms.export) CrmAction('Export', Icons.download_rounded, () => _export(visible)),
              if (perms.superAdmin)
                CrmAction(
                  'Inactivity: ${_inactivityDays == null ? 'Off' : '${_inactivityDays}d'}',
                  Icons.schedule_rounded,
                  _openInactivity,
                ),
              if (perms.delete)
                CrmAction(
                  'Deleted History',
                  Icons.history_rounded,
                  () => showDeletedHistory(
                    context,
                    entityType: 'company',
                    title: 'Deleted Companies History',
                    onRestored: _reload,
                  ),
                ),
            ]),
            Expanded(child: _body(context, perms, visible)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, CompanyPerms perms, List<CompanyRecord> visible) {
    final c = context.panel;
    if (_all == null && _error != null) return MessageView.error(_error!, onRetry: _reload);
    if (_all == null) return const LoadingView(message: 'Loading companies...');
    final filtered = _search.trim().isNotEmpty || _types.isNotEmpty || _industries.isNotEmpty || _locations.isNotEmpty;
    final kpi = companyListKpis(stats: _stats, filtered: filtered, rows: [for (final x in visible) x.raw]);
    final rows = contactPageSlice(visible, _page, _pageSize);
    String chip(Set<String> sel, String all) => sel.isEmpty ? all : '${sel.length} selected';
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
        children: [
          PanelSearchField(
            key: ValueKey('company-search-$_searchVersion'),
            hint: 'Search by name, GSTIN, phone, or plant...',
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
                label: Text(chip(_types, 'All Types')),
                onPressed: () => _pick('All Types', companyTypes, _types, (s) => _types = s),
              ),
              ActionChip(
                avatar: const Icon(Icons.business_center_outlined, size: 16),
                label: Text(chip(_industries, 'All Industries')),
                onPressed: () => _pick('All Industries', companyIndustries, _industries, (s) => _industries = s),
              ),
              ActionChip(
                avatar: const Icon(Icons.place_outlined, size: 16),
                label: Text(chip(_locations, 'All Locations')),
                onPressed: () => _pick('All Locations', companyLocationOptions, _locations, (s) => _locations = s),
              ),
              TextButton.icon(
                onPressed: filtered
                    ? () {
                        final searched = _search.isNotEmpty;
                        _setFilters(() {
                          _search = '';
                          _searchVersion++;
                          _types = {};
                          _industries = {};
                          _locations = {};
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
                label: 'Total Companies',
                value: Fmt.number(kpi.totalCompanies),
                caption: 'Registered accounts',
                icon: Icons.apartment_rounded,
                color: c.info,
              ),
              CrmKpi(
                label: 'Sales Turnover',
                value: '₹${Fmt.number(kpi.totalSales)}',
                caption: 'Invoiced sales',
                icon: Icons.currency_rupee_rounded,
                color: c.success,
              ),
              CrmKpi(
                label: 'Completed RFQ Purchases',
                value: '₹${Fmt.number(kpi.totalPurchases)}',
                caption: 'Delivered and fully paid orders',
                icon: Icons.shopping_bag_outlined,
                color: const Color(0xFF7C3AED),
              ),
              CrmKpi(
                label: 'Associated Plants',
                value: Fmt.number(kpi.totalPlants),
                caption: 'Batching plants & yards',
                icon: Icons.place_outlined,
                color: c.action,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (visible.isEmpty)
            MessageView(
              icon: Icons.apartment_rounded,
              title: 'No companies found',
              actionLabel: 'Add First Company',
              onAction: _add,
            )
          else ...[
            for (final x in rows) ...[
              _CompanyCard(company: x, perms: perms, onOpen: () => _open(x), onChanged: _reload),
              const SizedBox(height: 8),
            ],
            ContactsPager(
              summary: contactRangeText(visible.length, _page, _pageSize, '').trim(),
              total: visible.length,
              page: _page,
              pageSize: _pageSize,
              sizes: const [10, 25, 50, 100],
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _pageSize = s;
                _page = 1;
              }),
            ),
          ],
        ],
      ),
    );
  }
}

/// One company row: the web table's Company ID, Company (type tag and
/// contacts count), Assigned To, Location, Sales and Purchases columns.
class _CompanyCard extends StatelessWidget {
  const _CompanyCard({required this.company, required this.perms, required this.onOpen, required this.onChanged});
  final CompanyRecord company;
  final CompanyPerms perms;
  final VoidCallback onOpen;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final raw = company.raw;
    String v(String k) => str(raw, [k]);
    final name = v('name');
    final type = v('companyType').isEmpty ? 'Client' : v('companyType');
    final assignee = v('assignedToName');
    final salesCount = companySalesCount(raw);
    final purchasesCount = numOr(raw, const ['purchasesCount']).toInt();
    return PanelCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(name.isEmpty ? 'C' : name, size: 38, color: c.info),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          v('companyId').isEmpty ? '—' : v('companyId'),
                          style: AppFonts.mono(size: 11.5, color: c.action),
                        ),
                        Pill(type, color: companyTypeColor(context, type), dense: true),
                        Text(
                          '${numOr(raw, const ['customersCount']).toInt()} contacts',
                          style: AppFonts.panel(size: 11, color: c.textMuted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              crmMenu(context, [
                CrmMenuItem('View Details', Icons.visibility_outlined, onOpen),
                if (perms.update)
                  CrmMenuItem('Edit Company', Icons.edit_outlined, () async {
                    await context.push('/staff/companies/${company.id}/edit', extra: company);
                    onChanged();
                  }),
                if (perms.delete)
                  CrmMenuItem('Delete Company', Icons.delete_outline_rounded, () async {
                    if (await deleteCompanyFlow(context, company)) onChanged();
                  }, destructive: true),
              ]),
            ],
          ),
          const SizedBox(height: 8),
          _Line(
            label: 'Assigned To',
            child: assignee.isEmpty
                ? Text(
                    'Unassigned',
                    style: AppFonts.panel(size: 12, color: c.textMuted).copyWith(fontStyle: FontStyle.italic),
                  )
                : Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: assignee,
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        if (v('assignedToEmail').isNotEmpty)
                          TextSpan(
                            text: '\n${v('assignedToEmail')}',
                            style: AppFonts.panel(size: 11, color: c.textMuted),
                          ),
                      ],
                    ),
                  ),
          ),
          _Line(
            label: 'Location',
            child: Text(
              '${v('city').isEmpty ? 'TN' : v('city')}, ${v('state').isEmpty ? 'TN' : v('state')}',
              style: AppFonts.panel(size: 12.5, color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Row(
              children: [
                _Amount(
                  label: 'Sales',
                  value: '₹${Fmt.number(numOr(raw, const ['totalSales']))}',
                  sub: '$salesCount invoices',
                  color: c.success,
                ),
                _Amount(
                  label: 'Purchases',
                  value: '₹${Fmt.number(numOr(raw, const ['totalPurchases']))}',
                  sub: '$purchasesCount POs',
                  color: c.info,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(top: 4, right: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount({required this.label, required this.value, required this.sub, required this.color});
  final String label;
  final String value;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 10.5, color: c.textSubtle)),
          Text(value, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: color)),
          Text(sub, style: AppFonts.panel(size: 10.5, color: c.textMuted)),
        ],
      ),
    );
  }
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
