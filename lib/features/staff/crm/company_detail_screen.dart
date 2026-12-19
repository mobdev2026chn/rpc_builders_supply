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
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'companies_screens.dart';
import 'company_detail_data.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'matched_vendors.dart';
import 'rfq_detail_screen.dart' show showRfqInvoice;
import '../../../widgets/web_dropdown.dart';

// Company profile — the live web CompanyDetail ($Qe): Overview, Customers,
// Company Contacts, Task, Match Vendor, RFQ Quotation, Purchase,
// Sales & Products and Activity Logs, each tab label with the web's count.

const _contactDesignations = [
  'Accounts Manager',
  'Director',
  'General Manager',
  'Managing Director',
  'Procurement Manager',
  'Project Manager',
  'Purchase Manager',
  'Site Engineer',
  'Site Manager',
];

/// Product "Unit of Measurement" options: value → label.
const _productUnits = <String, String>{
  'Nos': 'Nos / Units',
  'Bags': 'Bags',
  'Tons': 'Tons / MT',
  'Kg': 'Kg',
  'Sq.Ft': 'Sq.Ft',
  'Boxes': 'Boxes',
  'Liters': 'Liters',
};

/// Web "Log Note / Activity" categories (value → label).
const _activityCategories = <String, String>{
  'note': 'Discussion Note',
  'task': 'Follow-up / Task',
  'transaction': 'Commercial / Payment Update',
  'audit': 'Status / Policy Audit',
};

const _orange = Color(0xFFEA580C);
const _green = Color(0xFF16A34A);
const _blue = Color(0xFF2563EB);
const _sky = Color(0xFF0284C7);
const _violet = Color(0xFF8B5CF6);
const _cyan = Color(0xFF0891B2);
const _gold = Color(0xFFCA8A04);
const _red = Color(0xFFDC2626);
const _geek = Color(0xFF4F46E5);
const _grey = Color(0xFF64748B);

num _n(Object? v) => v is num ? v : (num.tryParse('${v ?? ''}') ?? 0);
String _rs(Object? v) => '₹${Fmt.number(_n(v))}';
String _dash(String s) => s.isEmpty ? '—' : s;

/// Everything the page shows, loaded together like the web's queries.
class _CompanyData {
  _CompanyData({
    required this.company,
    required this.customers,
    required this.customersError,
    required this.contacts,
    required this.tasks,
    required this.rfqs,
    required this.purchases,
    required this.products,
  });

  final CompanyRecord company;
  final List<Json> customers;
  final Object? customersError;
  final List<Json> contacts;
  final List<Json> tasks;
  final List<RfqRecord> rfqs;
  final Json purchases;
  final List<Json> products;

  List<Json> get completedOrders => asJsonList(purchases['orders']);
  List<Json> get currentOrders => asJsonList(purchases['currentOrders']);
  List<Json> get sales => company.salesTransactions;

  late final List<CompanyActivityEntry> activity = buildCompanyActivity(
    company: company.raw,
    tasks: tasks,
    purchases: purchases,
    products: products,
  );
}

typedef _Mutate = Future<bool> Function(Future<void> Function() action, {String? success});

class CompanyDetailScreen extends StatefulWidget {
  const CompanyDetailScreen({super.key, required this.companyId, this.initial, this.initialTab});
  final String companyId;
  final CompanyRecord? initial;
  final String? initialTab;

  @override
  State<CompanyDetailScreen> createState() => _CompanyDetailScreenState();
}

class _CompanyDetailScreenState extends State<CompanyDetailScreen> {
  static const _tabIds = [
    'overview',
    'customers',
    'contacts',
    'tasks',
    'vendors',
    'rfqs',
    'purchase',
    'sales',
    'activity',
  ];

  final _key = GlobalKey<AsyncBuilderState<_CompanyData>>();
  bool _changed = false;
  int _vendorCount = 0;

  Future<_CompanyData> _load() async {
    final repo = CrmRecordsRepository.of(context);
    final id = widget.companyId;
    Object? customersError;
    final results = await Future.wait<Object?>([
      repo.company(id),
      repo.companyCustomers(id).then<Object?>(
        (v) => v,
        onError: (Object e) {
          customersError = e;
          return null;
        },
      ),
      repo.companyContacts(id).then<Object?>((v) => v, onError: (_) => null),
      repo.companyTasks(id).then<Object?>((v) => v, onError: (_) => null),
      repo.companyRfqs(id).then<Object?>((v) => v, onError: (_) => null),
      repo.companyPurchases(id).then<Object?>((v) => v, onError: (_) => null),
      repo.companyProducts(id).then<Object?>((v) => v, onError: (_) => null),
    ]);
    final company = results[0] as CompanyRecord;
    return _CompanyData(
      company: company,
      customers: results[1] is List<Json> ? results[1] as List<Json> : const [],
      customersError: customersError,
      contacts: results[2] is List<Json> ? results[2] as List<Json> : const [],
      // `tasks?.reminders || company.reminders`, `products || company.products`.
      tasks: results[3] is List<Json> ? results[3] as List<Json> : asJsonList(company.raw['reminders']),
      rfqs: results[4] is List<RfqRecord> ? results[4] as List<RfqRecord> : const [],
      purchases: results[5] is Json ? results[5] as Json : const {},
      products: results[6] is List<Json> ? results[6] as List<Json> : company.products,
    );
  }

  Future<void> _reload() async => _key.currentState?.reload();

  Future<bool> _mutate(Future<void> Function() action, {String? success}) async {
    final ok = await crmRun(context, action, success: success);
    if (ok) {
      _changed = true;
      await _reload();
    }
    return ok;
  }

  Future<void> _assignManager(CompanyRecord company) async {
    final picked = await showPanelSheet<_AssignResult>(
      context,
      title: 'Assign Account Manager',
      builder: (_) => _AssignForm(company: company),
    );
    if (picked == null || !mounted) return;
    await _mutate(
      () => CrmRecordsRepository.of(context).assignCompany(company.id, picked.userId),
      success: 'Staff assigned successfully',
    );
  }

  Future<void> _createRfq(CompanyRecord company, {Json? vendor}) async {
    final vendorId = vendor == null ? '' : str(vendor, const ['_id', 'id']);
    await context.push('/staff/rfqs/new?company=${company.id}${vendorId.isEmpty ? '' : '&vendor=$vendorId'}');
    _changed = true;
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final initial = _tabIds.indexOf(widget.initialTab ?? '');
    return CrmGate(
      module: ModuleKeys.crm,
      submodule: 'companies',
      page: 'companies-detail',
      title: 'Company',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: AsyncBuilder<_CompanyData>(
          key: _key,
          load: _load,
          frame: (child) => Scaffold(
            appBar: AppBar(
              title: LiveTitle(Text(widget.initial?.name ?? 'Company')),
              flexibleSpace: const AppBarSkyline(),
            ),
            body: child,
          ),
          builder: (context, data, reload) {
            final company = data.company;
            final labels = [
              'Overview',
              'Customers (${data.customers.length})',
              'Company Contacts (${data.contacts.length})',
              'Task (${data.tasks.where((t) => str(t, const ['status']) != 'Completed').length})',
              'Match Vendor ($_vendorCount)',
              'RFQ Quotation (${data.rfqs.length})',
              'Purchase (${data.completedOrders.length})',
              'Sales & Products (${data.products.length + data.sales.length})',
              'Activity Logs (${data.activity.length})',
            ];
            return DefaultTabController(
              length: labels.length,
              initialIndex: initial < 0 ? 0 : initial,
              child: Scaffold(
                appBar: AppBar(
                  title: LiveTitle(Text(company.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
flexibleSpace: const AppBarSkyline(),
                  actions: [
                    IconButton(
                      tooltip: 'Create RFQ',
                      icon: const Icon(Icons.request_quote_outlined),
                      onPressed: () => _createRfq(company),
                    ),
                    IconButton(
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        final saved = await context.push<bool>('/staff/companies/${company.id}/edit', extra: company);
                        if (saved == true) {
                          _changed = true;
                          _reload();
                        }
                      },
                    ),
                  ],
                  bottom: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [for (final l in labels) Tab(text: l)],
                  ),
                ),
                body: TabBarView(
                  children: [
                    _OverviewTab(company: company, onReload: reload, onAssign: () => _assignManager(company)),
                    _CustomersTab(data: data, onReload: reload, onMutate: _mutate),
                    _ContactsTab(data: data, onReload: reload, onMutate: _mutate),
                    _TasksTab(data: data, onReload: reload, onMutate: _mutate),
                    MatchedVendorsView(
                      host: VendorMatchHost.company,
                      entity: company.raw,
                      companyProducts: data.products,
                      onQuote: (v) => _createRfq(company, vendor: v),
                      onCount: (n) {
                        if (mounted && n != _vendorCount) setState(() => _vendorCount = n);
                      },
                    ),
                    _RfqsTab(
                      data: data,
                      onReload: reload,
                      onCreate: () => _createRfq(company),
                      onChanged: () => _changed = true,
                    ),
                    _PurchaseTab(data: data, onReload: reload),
                    _SalesTab(data: data, onReload: reload, onMutate: _mutate),
                    _ActivityTab(data: data, onReload: reload, onMutate: _mutate),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ─── Shared bits ─────────────────────────────────────────────────────────────

/// A card with the web's title (and optional subtitle / action) on top.
class _Section extends StatelessWidget {
  const _Section({required this.title, this.subtitle, this.action, required this.children});
  final String title;
  final String? subtitle;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: AppFonts.panel(size: 12, color: c.textMuted)),
        ],
        if (action != null) ...[const SizedBox(height: 8), Align(alignment: Alignment.centerLeft, child: action)],
        const SizedBox(height: 10),
        ...children,
      ],
    );
  }
}

Widget _addButton(BuildContext context, String label, VoidCallback onPressed, {Color color = _orange}) =>
    FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: color, visualDensity: VisualDensity.compact),
      onPressed: onPressed,
      icon: const Icon(Icons.add_rounded, size: 18),
      label: Text(label),
    );

/// Label above a value (the web's small grey caption + strong text).
class _Field extends StatelessWidget {
  const _Field(this.label, this.value, {this.mono = false, this.child});
  final String label;
  final String value;
  final bool mono;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
          const SizedBox(height: 2),
          child ??
              Text(
                value,
                style: mono
                    ? AppFonts.mono(size: 13, weight: FontWeight.w600, color: c.textPrimary)
                    : AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
              ),
        ],
      ),
    );
  }
}

/// A tappable phone / email line (the web's tel: / mailto: links).
class _LinkLine extends StatelessWidget {
  const _LinkLine(this.icon, this.text, this.onTap, {this.color});
  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color ?? c.textSubtle),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 12.5, color: onTap == null ? c.textMuted : c.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _phoneLine(String phone) =>
    phone.isEmpty ? const _LinkLine(RpcIcons.call, '—', null) : _LinkLine(RpcIcons.call, phone, () => callNumber(phone));

Widget _emailLine(String email) =>
    email.isEmpty ? const _LinkLine(RpcIcons.mail, '—', null) : _LinkLine(RpcIcons.mail, email, () => sendEmail(email));

Widget _stars(num rating, {double size = 18}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (var i = 1; i <= 5; i++)
      Icon(
        rating >= i ? Icons.star_rounded : (rating >= i - 0.5 ? Icons.star_half_rounded : Icons.star_border_rounded),
        size: size,
        color: _orange,
      ),
  ],
);

ListView _tabList(List<Widget> children) => ListView(
  physics: const AlwaysScrollableScrollPhysics(),
  padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
  children: children,
);

/// A required text input with the web's own message.
Widget _requiredField(
  TextEditingController controller,
  String label,
  String message, {
  String? hint,
  int maxLines = 1,
  int? maxLength,
  TextInputType? keyboardType,
  String? Function(String value)? extra,
}) => TextFormField(
  controller: controller,
  maxLines: maxLines,
  maxLength: maxLength,
  keyboardType: keyboardType,
  decoration: InputDecoration(
    labelText: '$label *',
    hintText: hint,
    counterText: maxLength == null ? null : '',
    alignLabelWithHint: maxLines > 1,
  ),
  validator: (v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return message;
    return extra?.call(t);
  },
);

// ─── Overview ────────────────────────────────────────────────────────────────

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.company, required this.onReload, required this.onAssign});
  final CompanyRecord company;
  final Future<void> Function() onReload;
  final VoidCallback onAssign;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final x = company;
    final raw = x.raw;
    final limit = _n(raw['creditLimit']);
    final used = _n(raw['usedCredit']);
    final available = raw.containsKey('availableCredit')
        ? _n(raw['availableCredit'])
        : (limit - used > 0 ? limit - used : 0);
    final outstanding = _n(raw['totalOutstanding']);
    final sales = _n(raw['totalSales']);
    final purchases = _n(raw['totalPurchases']);
    final status = str(raw, const ['status'], 'Active');
    final city = str(raw, const ['city']);
    final manager = str(raw, const ['assignedToName']);
    final dueDays = _n(raw['creditDueDays']) == 0 ? 30 : _n(raw['creditDueDays']);
    final rating = _n(raw['rating']) == 0 ? 5 : _n(raw['rating']);
    return RefreshIndicator(
      onRefresh: onReload,
      child: _tabList([
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(x.name, style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Pill(_dash(x.companyId), color: _orange, dense: true),
                  Pill(status, color: status == 'Active' ? _green : _grey, dense: true),
                  Pill(str(raw, const ['companyType'], 'Client'), color: _blue, dense: true),
                ],
              ),
              if (x.legalName.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text.rich(
                  TextSpan(
                    text: 'Legal Name: ',
                    children: [
                      TextSpan(
                        text: x.legalName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
              ],
              const SizedBox(height: 6),
              if (city.isNotEmpty)
                _LinkLine(Icons.place_outlined, '$city, ${str(raw, const ['state'], 'Tamil Nadu')}', null, color: _red),
              if (x.phone.isNotEmpty) _LinkLine(RpcIcons.call, x.phone, () => callNumber(x.phone), color: _green),
              if (x.email.isNotEmpty) _LinkLine(RpcIcons.mail, x.email, () => sendEmail(x.email), color: _sky),
              if (x.gstin.isNotEmpty) _LinkLine(Icons.verified_outlined, 'GSTIN: ${x.gstin}', null, color: _violet),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                decoration: BoxDecoration(
                  color: _orange.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _orange.withValues(alpha: 0.2)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.groups_2_outlined, color: _orange, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ACCOUNT MANAGER',
                            style: AppFonts.panel(
                              size: 10,
                              weight: FontWeight.w600,
                              color: c.textSubtle,
                              letterSpacing: 0.4,
                            ),
                          ),
                          Text(
                            manager.isEmpty ? 'Unassigned' : manager,
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: _orange),
                      onPressed: onAssign,
                      child: Text(manager.isEmpty ? 'Assign' : 'Change'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        KpiGrid(
          tiles: [
            CrmKpi(
              label: 'Credit Limit',
              value: _rs(limit),
              caption: 'Terms: ${str(raw, const ['paymentTerms'], '30 Days Credit')}',
              icon: Icons.account_balance_outlined,
              color: _sky,
            ),
            CrmKpi(
              label: 'Available Credit',
              value: _rs(available),
              caption: 'Due in: ${Fmt.number(dueDays)} days',
              icon: Icons.account_balance_wallet_outlined,
              color: available > 0 ? _green : _red,
            ),
            CrmKpi(
              label: 'Total Outstanding',
              value: _rs(outstanding),
              caption: 'Used: ${_rs(used)}',
              icon: Icons.warning_amber_rounded,
              color: outstanding > 0 ? _orange : _green,
            ),
            CrmKpi(
              label: 'Net Turnover',
              value: _rs(sales + purchases),
              caption: 'Sales: ${_rs(sales)}',
              icon: Icons.trending_up_rounded,
              color: _violet,
            ),
          ],
        ),
        const SizedBox(height: 10),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PanelSectionTitle('Company Information'),
              _Field('Industry', str(raw, const ['industry'], 'Commercial & Infrastructure')),
              _Field('Company Type', str(raw, const ['companyType'], 'Client / Buyer')),
              _Field('Rating', '', child: _stars(rating)),
              _Field(
                'Registered Office',
                '${str(raw, const ['address'], '—')}, ${str(raw, const ['city'])} ${str(raw, const ['pincode'])}',
              ),
              _Field(
                'Primary Contact',
                '${str(raw, const ['contactPerson', 'name'])} (${str(raw, const ['contactPhone', 'phone'], '—')})',
              ),
              _Field('Official Email', _dash(x.email)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PanelSectionTitle('Tax & Statutory Identifiers'),
              _Field('GSTIN Number', _dash(x.gstin), mono: true),
              _Field('PAN Number', _dash(x.panNumber), mono: true),
              _Field('CIN Number', _dash(x.cinNumber), mono: true),
              _Field('MSME / Udyam', _dash(x.msmeNumber), mono: true),
            ],
          ),
        ),
        const SizedBox(height: 10),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PanelSectionTitle('Banking Details'),
              _Field('Bank Name', _dash(x.bankName)),
              _Field('Account Number', _dash(x.accountNumber), mono: true),
              _Field('IFSC Code', _dash(x.ifscCode), mono: true),
              _Field('Branch Name', _dash(x.branchName)),
            ],
          ),
        ),
      ]),
    );
  }
}

class _AssignResult {
  const _AssignResult(this.userId);
  final String? userId;
}

/// "Assign Account Manager": staff options (or, for a super admin with no
/// staff options, GET /users) and an allow-clear select; OK saves the choice.
class _AssignForm extends StatefulWidget {
  const _AssignForm({required this.company});
  final CompanyRecord company;

  @override
  State<_AssignForm> createState() => _AssignFormState();
}

class _AssignFormState extends State<_AssignForm> {
  late String? _value = widget.company.assignedTo.isEmpty ? null : widget.company.assignedTo;
  late final Future<List<Json>> _future = _staff();

  Future<List<Json>> _staff() async {
    final repo = CrmRecordsRepository.of(context);
    final superAdmin = CompanyPerms(context, listen: false).superAdmin;
    var staff = <Json>[];
    try {
      staff = (await repo.staffOptions()).map((s) => s.raw).toList();
    } catch (_) {}
    if (staff.isEmpty && superAdmin) {
      try {
        staff = await repo.userDocuments();
      } catch (_) {}
    }
    return companyAssignStaff(staff, widget.company.raw);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Json>>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final staff = snap.data!;
        final ids = [for (final s in staff) str(s, const ['_id', 'id'])];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelDropdown<String>(
              label: 'Select Staff Member',
              value: _value,
              items: ids,
              hint: 'Choose staff member',
              icon: Icons.person_search_rounded,
              itemLabel: (id) => companyAssignStaffLabel(staff[ids.indexOf(id)]),
              onChanged: (v) => setState(() => _value = v),
            ),
            if (_value != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: () => setState(() => _value = null), child: const Text('Clear')),
              ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () => Navigator.pop(context, _AssignResult(_value)),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }
}

// ─── Customers ───────────────────────────────────────────────────────────────

class _CustomersTab extends StatelessWidget {
  const _CustomersTab({required this.data, required this.onReload, required this.onMutate});
  final _CompanyData data;
  final Future<void> Function() onReload;
  final _Mutate onMutate;

  Future<void> _attach(BuildContext context) async {
    final company = data.company;
    final repo = CrmRecordsRepository.of(context);
    final picked = await showPanelSheet<String>(
      context,
      title: 'Attach Customer to ${company.name}',
      builder: (_) => _AttachCustomerForm(
        load: () async => attachableCustomers(
          (await repo.customers()).map((c) => c.raw).toList(),
          data.customers,
          company.id,
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    await onMutate(() => repo.attachCustomer(company.id, picked), success: 'Customer attached to the company');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final company = data.company;
    final perms = CompanyPerms(context);
    final repo = CrmRecordsRepository.of(context);
    final error = data.customersError;
    return RefreshIndicator(
      onRefresh: onReload,
      child: _tabList([
        _Section(
          title: 'Customers linked to ${company.name}',
          action: perms.attachCustomers ? _addButton(context, 'Attach Customer', () => _attach(context)) : null,
          children: [
            if (error != null)
              Text(
                crmErrorText(error).isEmpty ? 'Failed to load customers for this company.' : crmErrorText(error),
                style: AppFonts.panel(size: 13, color: c.danger),
              )
            else if (data.customers.isEmpty)
              const TabMessage(icon: Icons.people_outline_rounded, title: 'No customers are linked to this company yet.')
            else
              for (final j in data.customers) ...[
                Builder(
                  builder: (context) {
                    final id = str(j, const ['_id']);
                    final name = str(j, const ['customerName', 'name'], 'Unnamed customer');
                    final legacy = j['isLegacyCompanyMatch'] == true;
                    final active = j['isActive'] != false;
                    return PanelCard(
                      onTap: id.isEmpty ? null : () => context.push('/staff/customers/$id'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              InitialsAvatar(name, size: 36, color: _blue),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                                    ),
                                    Text(
                                      str(j, const ['customerId', '_id']),
                                      style: AppFonts.panel(size: 11, color: c.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          _phoneLine(str(j, const ['mobile'])),
                          _emailLine(str(j, const ['email'])),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Type: ${str(j, const ['customerType'], '—')}',
                                style: AppFonts.panel(size: 12, color: c.textMuted),
                              ),
                              Pill(active ? 'Active' : 'Inactive', color: active ? _green : _red, dense: true),
                              Pill(
                                legacy ? 'Legacy name match' : 'Linked',
                                color: legacy ? _gold : _blue,
                                dense: true,
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 4,
                            children: [
                              TextButton.icon(
                                onPressed: id.isEmpty ? null : () => context.push('/staff/customers/$id'),
                                icon: const Icon(Icons.visibility_outlined, size: 16),
                                label: const Text('View'),
                              ),
                              if (!legacy && perms.attachCustomers)
                                TextButton(
                                  style: TextButton.styleFrom(foregroundColor: c.danger),
                                  onPressed: () async {
                                    final ok = await confirmAction(
                                      context,
                                      title: 'Detach customer?',
                                      message:
                                          '${str(j, const ['name', 'customerName'], 'This customer')} will no longer '
                                          'be linked to ${company.name}.',
                                      confirmLabel: 'Detach',
                                      destructive: true,
                                    );
                                    if (ok && context.mounted) {
                                      await onMutate(
                                        () => repo.detachCustomer(company.id, id),
                                        success: 'Customer detached from the company',
                                      );
                                    }
                                  },
                                  child: const Text('Detach'),
                                ),
                              if (legacy && perms.attachCustomers)
                                TextButton(
                                  onPressed: () => onMutate(
                                    () => repo.attachCustomer(company.id, id),
                                    success: 'Customer attached to the company',
                                  ),
                                  child: const Text('Link'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ]),
    );
  }
}

/// "Attach Customer to …": a searchable single choice over the customers
/// that are not linked to another company.
class _AttachCustomerForm extends StatefulWidget {
  const _AttachCustomerForm({required this.load});
  final Future<List<Json>> Function() load;

  @override
  State<_AttachCustomerForm> createState() => _AttachCustomerFormState();
}

class _AttachCustomerFormState extends State<_AttachCustomerForm> {
  late final Future<List<Json>> _future = widget.load();
  String _query = '';
  String? _picked;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Customers already linked to another company are not listed.',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        PanelSearchField(
          hint: 'Search customer by name, ID or mobile',
          onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<Json>>(
          future: _future,
          builder: (context, snap) {
            if (!snap.hasData && !snap.hasError) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Loading customers…', style: AppFonts.panel(size: 13, color: c.textMuted)),
              );
            }
            final all = snap.data ?? const <Json>[];
            final list = all.where((x) => attachCustomerLabel(x).toLowerCase().contains(_query)).toList();
            if (list.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text('No customers available to attach', style: AppFonts.panel(size: 13, color: c.textMuted)),
              );
            }
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
              child: RadioGroup<String>(
                groupValue: _picked,
                onChanged: (v) => setState(() => _picked = v),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final x in list)
                      RadioListTile<String>(
                        dense: true,
                        value: str(x, const ['_id', 'id']),
                        title: Text(attachCustomerLabel(x), style: AppFonts.panel(size: 13, color: c.textPrimary)),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _orange),
          onPressed: _picked == null ? null : () => Navigator.pop(context, _picked),
          child: const Text('Attach Customer'),
        ),
      ],
    );
  }
}

// ─── Company contacts ────────────────────────────────────────────────────────

class _ContactsTab extends StatelessWidget {
  const _ContactsTab({required this.data, required this.onReload, required this.onMutate});
  final _CompanyData data;
  final Future<void> Function() onReload;
  final _Mutate onMutate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final company = data.company;
    final perms = CompanyPerms(context);
    final manage = perms.superAdmin || perms.p.canUpdate(ModuleKeys.crm, 'companies');
    final repo = CrmRecordsRepository.of(context);

    Future<void> edit([Json? existing]) async {
      final body = await showPanelSheet<Json>(
        context,
        title: existing == null ? 'Add Contact Person for this Company' : 'Edit Contact Person',
        builder: (_) => _ContactForm(initial: existing),
      );
      if (body == null || !context.mounted) return;
      await onMutate(
        () => existing == null
            ? repo.addCompanyContact(company.id, body)
            : repo.updateCompanyContact(company.id, idOf(existing), body),
        success: existing == null ? 'Contact added to company' : 'Company contact updated',
      );
    }

    return RefreshIndicator(
      onRefresh: onReload,
      child: _tabList([
        _Section(
          title: 'Company Representatives & Contacts',
          action: manage ? _addButton(context, 'Add Contact', () => edit()) : null,
          children: [
            if (data.contacts.isEmpty)
              TabMessage(
                icon: Icons.contacts_outlined,
                title: manage
                    ? "No contacts linked yet. Click 'Add Contact' to register this company's team members."
                    : 'No contacts linked to this company yet.',
              ),
            for (final ct in data.contacts) ...[
              Builder(
                builder: (context) {
                  final name = str(ct, const ['name']);
                  final created = dateOrNull(ct, const ['createdAt']);
                  final place = [
                    str(ct, const ['location']),
                    str(ct, const ['district']),
                  ].where((s) => s.isNotEmpty).join(', ');
                  return PanelCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InitialsAvatar(name.isEmpty ? '?' : name, size: 36, color: _blue),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _dash(name),
                                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                              Text(
                                str(ct, const ['designation'], 'Representative'),
                                style: AppFonts.panel(size: 11.5, color: c.textMuted),
                              ),
                              const SizedBox(height: 4),
                              _phoneLine(str(ct, const ['phone'])),
                              _emailLine(str(ct, const ['email'])),
                              _LinkLine(Icons.place_outlined, _dash(place), null),
                              const SizedBox(height: 4),
                              Text(
                                'Added By: ${str(ct, const ['createdByName'], '—')}'
                                '${created == null ? '' : ' · ${Fmt.date(created)}'}',
                                style: AppFonts.panel(size: 11.5, color: c.textSubtle),
                              ),
                            ],
                          ),
                        ),
                        if (manage)
                          crmMenu(context, [
                            CrmMenuItem('Edit', Icons.edit_outlined, () => edit(ct)),
                            CrmMenuItem('Delete', Icons.delete_outline_rounded, () async {
                              final ok = await confirmAction(
                                context,
                                title: 'Delete contact?',
                                message: 'Delete $name from this company?',
                                confirmLabel: 'OK',
                                destructive: true,
                              );
                              if (ok && context.mounted) {
                                await onMutate(
                                  () => repo.deleteCompanyContact(company.id, idOf(ct)),
                                  success: 'Company contact deleted',
                                );
                              }
                            }, destructive: true),
                          ]),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ]),
    );
  }
}

class _ContactForm extends StatefulWidget {
  const _ContactForm({this.initial});
  final Json? initial;

  @override
  State<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<_ContactForm> {
  final _formKey = GlobalKey<FormState>();
  late final Json _i = widget.initial ?? const {};
  late final _name = TextEditingController(text: str(_i, const ['name']));
  late final _designation = TextEditingController(text: str(_i, const ['designation']));
  late final _phone = TextEditingController(text: str(_i, const ['phone']));
  late final _email = TextEditingController(text: str(_i, const ['email']));
  late final _location = TextEditingController(text: str(_i, const ['location']));
  late final _address = TextEditingController(text: str(_i, const ['address']));
  late String? _district = str(_i, const ['district']).isEmpty ? null : str(_i, const ['district']);

  @override
  void dispose() {
    for (final c in [_name, _designation, _phone, _email, _location, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _requiredField(_name, 'Contact Name', 'Please enter contact name', hint: 'Full Name'),
          const SizedBox(height: 10),
          PanelTextField(controller: _designation, label: 'Designation', hint: 'Select or add a designation'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final d in _contactDesignations)
                ChoiceChip(
                  label: Text(d),
                  selected: _designation.text == d,
                  onSelected: (on) => setState(() => _designation.text = on ? d : ''),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 10),
          _requiredField(
            _phone,
            'Phone Number',
            'Please enter phone number',
            hint: '10-digit mobile number',
            maxLength: 10,
            keyboardType: TextInputType.phone,
            extra: (v) => RegExp(r'^\d{10}$').hasMatch(v) ? null : 'Phone number must be exactly 10 digits',
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: _email,
            label: 'Email',
            hint: 'email@company.com',
            keyboardType: TextInputType.emailAddress,
            validator: (v) => Validators.email(v) == null ? null : 'Please enter a valid email address',
          ),
          const SizedBox(height: 10),
          PanelTextField(controller: _location, label: 'Location', hint: 'City, district, or site location'),
          const SizedBox(height: 10),
          PanelDropdown<String>(
            label: 'District',
            value: _district,
            items: {...tamilNaduDistricts, ?_district}.toList(),
            hint: 'Select district',
            onChanged: (v) => setState(() => _district = v),
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: _address,
            label: 'Address',
            maxLines: 2,
            hint: 'Street address or site address',
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (!(_formKey.currentState?.validate() ?? false)) return;
              Navigator.pop(context, <String, dynamic>{
                'name': _name.text.trim(),
                'designation': _designation.text.trim(),
                'phone': _phone.text.trim(),
                'email': _email.text.trim(),
                'location': _location.text.trim(),
                'district': ?_district,
                'address': _address.text.trim(),
              });
            },
            child: Text(widget.initial == null ? 'Add Contact' : 'Update Contact'),
          ),
        ],
      ),
    );
  }
}

// ─── Tasks ───────────────────────────────────────────────────────────────────

class _TasksTab extends StatelessWidget {
  const _TasksTab({required this.data, required this.onReload, required this.onMutate});
  final _CompanyData data;
  final Future<void> Function() onReload;
  final _Mutate onMutate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final company = data.company;
    final repo = CrmRecordsRepository.of(context);
    return RefreshIndicator(
      onRefresh: onReload,
      child: _tabList([
        _Section(
          title: 'Actionable Reminders & Tasks',
          action: _addButton(context, 'Add Task', () async {
            final body = await showPanelSheet<Json>(
              context,
              title: 'Create New Task',
              builder: (_) => _TaskForm(companyName: company.name),
            );
            if (body == null || !context.mounted) return;
            await onMutate(() => repo.addCompanyTask(company.id, body), success: 'Task created successfully!');
          }),
          children: [
            if (data.tasks.isEmpty)
              const TabMessage(icon: Icons.task_alt_rounded, title: 'No tasks for this company or its attached customers.'),
            for (final t in data.tasks) ...[
              Builder(
                builder: (context) {
                  final status = str(t, const ['status']);
                  final done = status == 'Completed';
                  final fromCustomer = str(t, const ['source']) == 'customer';
                  final custId = str(t, const ['customerDbId']);
                  final code = str(t, const ['customerCode']);
                  final priority = str(t, const ['priority'], 'Medium');
                  final description = str(t, const ['description']);
                  final assigned = str(t, const ['assignedToName']);

                  Future<void> toggle() async {
                    final next = done ? 'Pending' : 'Completed';
                    await onMutate(
                      () => fromCustomer && custId.isNotEmpty
                          ? repo.updateCustomerReminder(custId, idOf(t), {'status': next})
                          : repo.updateCompanyTask(company.id, idOf(t), {'status': next}),
                      success: 'Task marked as $next',
                    );
                  }

                  return PanelCard(
                    padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                str(t, const ['title']),
                                style: AppFonts.panel(
                                  size: 14,
                                  weight: FontWeight.w700,
                                  color: c.textPrimary,
                                ).copyWith(decoration: done ? TextDecoration.lineThrough : null),
                              ),
                              const SizedBox(height: 4),
                              GestureDetector(
                                onTap: fromCustomer && custId.isNotEmpty
                                    ? () => context.push('/staff/customers/$custId')
                                    : null,
                                child: Pill(
                                  fromCustomer
                                      ? 'Customer: ${str(t, const ['customerName'])}${code.isEmpty ? '' : ' ($code)'}'
                                      : 'Company',
                                  color: fromCustomer ? _geek : _orange,
                                  dense: true,
                                ),
                              ),
                              if (description.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(description, style: AppFonts.panel(size: 12, color: c.textMuted)),
                              ],
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Pill(
                                    priority,
                                    color: priority == 'Urgent' || priority == 'High'
                                        ? _red
                                        : (priority == 'Medium' ? _orange : _green),
                                    dense: true,
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.calendar_month_outlined, size: 14, color: _orange),
                                      const SizedBox(width: 4),
                                      Text(
                                        str(t, const ['date']),
                                        style: AppFonts.panel(size: 12, color: c.textSecondary),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    assigned.isNotEmpty
                                        ? assigned
                                        : (fromCustomer ? 'Customer Staff' : 'Company Manager'),
                                    style: AppFonts.panel(size: 12, color: assigned.isEmpty ? c.textSubtle : c.textMuted),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              done
                                  ? FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: _green,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: toggle,
                                      icon: const Icon(Icons.check_rounded, size: 16),
                                      label: const Text('Completed'),
                                    )
                                  : OutlinedButton(
                                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                      onPressed: toggle,
                                      child: const Text('Mark Done'),
                                    ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Delete task',
                          icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                          onPressed: () async {
                            final ok = await confirmAction(
                              context,
                              title: 'Delete task?',
                              message: str(t, const ['title']),
                              confirmLabel: 'OK',
                              destructive: true,
                            );
                            if (!ok || !context.mounted) return;
                            await onMutate(
                              () => fromCustomer && custId.isNotEmpty
                                  ? repo.deleteCustomerReminder(custId, idOf(t))
                                  : repo.deleteCompanyTask(company.id, idOf(t)),
                              success: 'Task removed',
                            );
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ]),
    );
  }
}

/// The web "Create New Task" modal for a company: Task Validator (fills the
/// default name / description), Task Name, Due Date (not in the past) and
/// Description.
class _TaskForm extends StatefulWidget {
  const _TaskForm({required this.companyName});
  final String companyName;

  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  final _formKey = GlobalKey<FormState>();
  static final _defaults = companyTaskTemplates.firstWhere((t) => t.$1 == 'Follow-up Call');
  String _validator = _defaults.$1;
  late final _title = TextEditingController(text: _defaults.$1);
  late final _description = TextEditingController(text: _defaults.$2);
  DateTime? _due = DateTime.now().add(const Duration(hours: 1));

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  void _pickValidator(String? v) {
    if (v == null) return;
    final t = companyTaskTemplates.firstWhere((x) => x.$1 == v);
    setState(() {
      _validator = v;
      final title = _title.text.trim();
      if (title.isEmpty || companyTaskTemplates.any((x) => x.$1 == title)) _title.text = t.$1;
      final desc = _description.text;
      if (desc.isEmpty || companyTaskTemplates.any((x) => x.$2 == desc)) _description.text = t.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelDropdown<String>(
            label: 'Task Validator',
            required: true,
            value: _validator,
            items: [for (final t in companyTaskTemplates) t.$1],
            onChanged: _pickValidator,
          ),
          const SizedBox(height: 10),
          _requiredField(_title, 'Task Name', 'Please enter task name', hint: 'e.g. Follow-up Call'),
          const SizedBox(height: 10),
          PanelDateField(
            label: 'Due Date',
            value: _due,
            withTime: true,
            required: true,
            firstDate: DateTime(now.year, now.month, now.day),
            onChanged: (v) => setState(() => _due = v),
          ),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Company Name *'),
            child: Text(widget.companyName),
          ),
          const SizedBox(height: 10),
          PanelTextField(controller: _description, label: 'Description', maxLines: 4),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _blue),
            onPressed: () {
              if (!(_formKey.currentState?.validate() ?? false) || _due == null) return;
              if (_due!.isBefore(DateTime.now().subtract(const Duration(minutes: 1)))) {
                showSnack(context, 'Due date and time cannot be in the past.');
                return;
              }
              Navigator.pop(
                context,
                companyTaskBody(
                  validator: _validator,
                  title: _title.text,
                  description: _description.text,
                  due: _due!,
                ),
              );
            },
            child: const Text('Create Task'),
          ),
        ],
      ),
    );
  }
}

// ─── RFQ quotation ───────────────────────────────────────────────────────────

class _RfqsTab extends StatelessWidget {
  const _RfqsTab({required this.data, required this.onReload, required this.onCreate, required this.onChanged});
  final _CompanyData data;
  final Future<void> Function() onReload;
  final VoidCallback onCreate;
  final VoidCallback onChanged;

  Future<void> _accept(BuildContext context, RfqRecord r) async {
    final ok = await confirmAction(
      context,
      title: 'Accept RFQ and convert to Sales Order?',
      message: 'This will lock quotation rates, create the sales order, and begin fulfillment.',
      confirmLabel: 'Accept & Move to Order',
    );
    if (!ok || !context.mounted) return;
    final done = await crmRun(
      context,
      () => CrmRecordsRepository.of(context).acceptRfq(r.id, const {}),
      success: 'RFQ "${str(r.raw, const ['rfqNumber'])}" accepted! Moved to Sales Order.',
    );
    if (done) {
      onChanged();
      await onReload();
    }
  }

  Future<void> _open(BuildContext context, RfqRecord r) async {
    final changed = await context.push<bool>('/staff/rfqs/${r.id}', extra: r);
    if (changed == true) {
      onChanged();
      await onReload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return RefreshIndicator(
      onRefresh: onReload,
      child: _tabList([
        _Section(
          title: 'Customer RFQs Raised for this Company',
          action: _addButton(context, 'Create RFQ', onCreate),
          children: [
            if (data.rfqs.isEmpty)
              const TabMessage(icon: Icons.request_quote_outlined, title: 'No RFQ quotations found for this company.'),
            for (final r in data.rfqs) ...[
              Builder(
                builder: (context) {
                  final raw = r.raw;
                  final linkedName = str(raw, const ['linkedCustomerName']);
                  final linkedId = str(raw, const ['linkedCustomerDbId']);
                  final status = str(raw, const ['status']);
                  final created = dateOrNull(raw, const ['createdAt']);
                  final hasInvoice = str(asJson(raw['invoice']), const ['invoiceNumber']).isNotEmpty;
                  return PanelCard(
                    onTap: () => _open(context, r),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              str(raw, const ['rfqNumber']),
                              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: _orange),
                            ),
                            const Spacer(),
                            Pill(
                              status,
                              color: status == 'Accepted' || status == 'accepted'
                                  ? _green
                                  : (status == 'Declined' ? _red : _gold),
                              dense: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        GestureDetector(
                          onTap: linkedName.isNotEmpty ? () => context.push('/staff/customers/$linkedId') : null,
                          child: Pill(
                            linkedName.isNotEmpty ? 'Customer: $linkedName' : 'Company',
                            color: linkedName.isNotEmpty ? _geek : _orange,
                            dense: true,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              '${asJsonList(raw['items']).length} material(s)',
                              style: AppFonts.panel(size: 12.5, color: c.textMuted),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                Fmt.date(created ?? DateTime.now()),
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 12, color: c.textSubtle),
                              ),
                            ),
                            Text(
                              _rs(companyRfqValue(raw)),
                              style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (status.toLowerCase() == 'pending')
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: _green,
                                ),
                                onPressed: () => _accept(context, r),
                                child: const Text('Accept & Move to Order'),
                              ),
                            IconButton(
                              tooltip: hasInvoice ? 'View Quotation Invoice' : 'Generate Quotation Invoice',
                              icon: const Icon(Icons.receipt_long_outlined, size: 20),
                              onPressed: () => showRfqInvoice(
                                context,
                                r,
                                onGenerated: () {
                                  onChanged();
                                  onReload();
                                },
                              ),
                            ),
                            IconButton(
                              tooltip: 'View Details',
                              icon: const Icon(Icons.visibility_outlined, size: 20),
                              onPressed: () => _open(context, r),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Current Orders',
          children: [
            if (data.currentOrders.isEmpty)
              const TabMessage(icon: Icons.local_shipping_outlined, title: 'No orders linked to this company yet.'),
            for (final o in data.currentOrders) ...[
              PanelCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          str(o, const ['orderNumber', 'soNumber'], '—'),
                          style: AppFonts.mono(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'RFQ # ${str(o, const ['rfqNumber'], '—')}',
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 11.5, color: c.textSubtle),
                          ),
                        ),
                        Text(
                          dateOrNull(o, const ['createdAt']) == null ? '—' : Fmt.date(dateOrNull(o, const ['createdAt'])),
                          style: AppFonts.panel(size: 11.5, color: c.textSubtle),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          '${asJsonList(o['items']).length} material(s)',
                          style: AppFonts.panel(size: 12.5, color: c.textMuted),
                        ),
                        const Spacer(),
                        Text(
                          _rs(o['totalAmount']),
                          style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        Pill(
                          str(o, const ['status'], 'Pending'),
                          color: companyOrderDelivered(o) ? _green : _blue,
                          dense: true,
                        ),
                        Pill(
                          str(o, const ['paymentStatus'], 'Pending'),
                          color: str(o, const ['paymentStatus']).toLowerCase() == 'paid' ? _green : _orange,
                          dense: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ]),
    );
  }
}

// ─── Purchase ────────────────────────────────────────────────────────────────

class _PurchaseTab extends StatelessWidget {
  const _PurchaseTab({required this.data, required this.onReload});
  final _CompanyData data;
  final Future<void> Function() onReload;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final orders = data.completedOrders;
    return RefreshIndicator(
      onRefresh: onReload,
      child: _tabList([
        _Section(
          title: 'Completed RFQ Purchase Orders (Fulfillment & Auto-Product Catalog)',
          subtitle:
              'When an order is both Delivered and fully Paid, its materials automatically list under the '
              'Company Products catalog.',
          children: [
            if (orders.isEmpty)
              const TabMessage(
                icon: Icons.shopping_bag_outlined,
                title: 'No live RFQ purchase orders linked yet. Convert an RFQ above to generate an order.',
              ),
            for (final o in orders) ...[
              Builder(
                builder: (context) {
                  final items = asJsonList(o['items']);
                  final names = items
                      .map((i) => str(i, const ['name', 'itemDescription']))
                      .where((s) => s.isNotEmpty)
                      .take(2)
                      .join(', ');
                  final rfq = str(o, const ['rfqNumber']);
                  final paid = companyOrderPaid(o);
                  return PanelCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    str(o, const ['orderNumber', 'soNumber'], 'PO-ORD'),
                                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: _sky),
                                  ),
                                  if (rfq.isNotEmpty)
                                    Text('RFQ: $rfq', style: AppFonts.panel(size: 11, color: c.textSubtle)),
                                ],
                              ),
                            ),
                            Text(
                              Fmt.date(dateOrNull(o, const ['createdAt']) ?? DateTime.now()),
                              style: AppFonts.panel(size: 11.5, color: c.textSubtle),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${items.length} item(s)',
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        if (names.isNotEmpty || items.length > 2)
                          Text(
                            '$names${items.length > 2 ? '...' : ''}',
                            style: AppFonts.panel(size: 11, color: c.textSecondary),
                          ),
                        const SizedBox(height: 6),
                        Text(
                          _rs(o['totalAmount']),
                          style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Pill(
                              str(o, const ['status'], 'Pending'),
                              color: companyOrderDelivered(o) ? _green : _blue,
                              dense: true,
                            ),
                            Pill(
                              paid ? 'Paid' : str(o, const ['paymentStatus'], 'Pending'),
                              color: paid ? _green : _orange,
                              dense: true,
                            ),
                            o['catalogListed'] == true
                                ? const Pill('Listed in Products', color: _cyan, dense: true)
                                : const Pill('Product Catalog Sync Pending', color: _grey, dense: true),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ]),
    );
  }
}

// ─── Sales & products ────────────────────────────────────────────────────────

class _SalesTab extends StatelessWidget {
  const _SalesTab({required this.data, required this.onReload, required this.onMutate});
  final _CompanyData data;
  final Future<void> Function() onReload;
  final _Mutate onMutate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final company = data.company;
    final repo = CrmRecordsRepository.of(context);
    final products = data.products;
    final sales = data.sales;
    return RefreshIndicator(
      onRefresh: onReload,
      child: _tabList([
        _Section(
          title: 'Company Sales Products Catalog (${products.length})',
          subtitle: 'Products supplied by this company. Can be selected when adding inventory in Inventory Management.',
          action: _addButton(context, 'Create Product by Company', () async {
            final body = await showPanelSheet<Json>(
              context,
              title: 'Register Product Supplied by ${company.name}',
              builder: (_) => const _ProductForm(),
            );
            if (body == null || !context.mounted) return;
            await onMutate(
              () => repo.addCompanyProduct(company.id, body),
              success: 'Product "${body['name']}" registered to company catalog!',
            );
          }, color: _green),
          children: [
            if (products.isEmpty)
              const TabMessage(
                icon: Icons.inventory_2_outlined,
                title:
                    "No products created for this company yet. Click '+ Create Product by Company' or fulfill a "
                    'purchase order.',
              ),
            for (final p in products) ...[
              Builder(
                builder: (context) {
                  final unit = str(p, const ['unit']);
                  final rate = _n(p['rate']);
                  final spec = str(p, const ['specification']);
                  final sub = str(p, const ['subCategory']);
                  final purchased = str(p, const ['productSource']) == 'Purchased';
                  final qty = p['quantityAvailable'];
                  return PanelCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                str(p, const ['name']),
                                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                              if (spec.isNotEmpty) Text(spec, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Pill(str(p, const ['category'], 'General'), color: _blue, dense: true),
                                  if (sub.isNotEmpty) Text(sub, style: AppFonts.panel(size: 11, color: c.textMuted)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Brand: ${str(p, const ['brand'], '—')}  ·  Unit: ${unit.isEmpty ? 'Nos' : unit}',
                                style: AppFonts.panel(size: 12, color: c.textSecondary),
                              ),
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: rate != 0 ? '₹${Fmt.number(rate)}/${unit.isEmpty ? 'unit' : unit}' : '—',
                                      style: rate != 0
                                          ? const TextStyle(fontWeight: FontWeight.w700, color: _green)
                                          : null,
                                    ),
                                    TextSpan(
                                      text: '  ·  Available: ${qty ?? 0} ${unit.isEmpty ? 'Nos' : unit}',
                                    ),
                                  ],
                                ),
                                style: AppFonts.panel(size: 12, color: c.textSecondary),
                              ),
                              const SizedBox(height: 6),
                              Pill(
                                purchased ? 'Purchased (Order Delivered & Paid)' : 'Sales Catalog',
                                color: purchased ? _cyan : _green,
                                dense: true,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove Product',
                          icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                          onPressed: () async {
                            final ok = await confirmAction(
                              context,
                              title: 'Remove Product?',
                              message: 'Remove this product from the company sales catalog?',
                              confirmLabel: 'Delete',
                              destructive: true,
                            );
                            if (ok && context.mounted) {
                              await onMutate(
                                () => repo.deleteCompanyProduct(company.id, str(p, const ['_id', 'productId'])),
                                success: 'Product deleted from company catalog',
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Company Outward Sales Orders & Invoices',
          action: _addButton(context, 'Record Sale', () async {
            final body = await showPanelSheet<Json>(
              context,
              title: 'Record Sales Transaction',
              builder: (_) => _SaleForm(company: company),
            );
            if (body == null || !context.mounted) return;
            await onMutate(
              () => repo.addCompanySale(company.id, body),
              success: 'Sales transaction recorded successfully!',
            );
          }),
          children: [
            if (sales.isEmpty)
              const TabMessage(icon: Icons.receipt_long_outlined, title: 'No sales transactions recorded.'),
            for (final s in sales) ...[
              Builder(
                builder: (context) {
                  final payment = str(s, const ['paymentStatus']);
                  final dispatch = str(s, const ['dispatchStatus']);
                  return PanelCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SO # ${str(s, const ['soNumber'], '—')}',
                                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                              Text(
                                'Invoice # ${str(s, const ['invoiceNumber'])}',
                                style: AppFonts.mono(size: 12, color: c.textSecondary),
                              ),
                              const SizedBox(height: 4),
                              Text(str(s, const ['itemDescription']), style: AppFonts.panel(size: 12.5, color: c.textPrimary)),
                              Text(
                                [str(s, const ['date']), str(s, const ['plantName'])].where((x) => x.isNotEmpty).join(' · '),
                                style: AppFonts.panel(size: 11.5, color: c.textSubtle),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    _rs(s['totalAmount']),
                                    style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary),
                                  ),
                                  if (payment.isNotEmpty)
                                    Pill(payment, color: payment == 'Paid' ? _green : _orange, dense: true),
                                  if (dispatch.isNotEmpty) Pill(dispatch, color: _blue, dense: true),
                                ],
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () => showPanelSheet<void>(
                                    context,
                                    title: 'Sales Invoice — ${str(s, const ['invoiceNumber'])}',
                                    builder: (_) => _SaleVoucher(sale: s, companyName: company.name),
                                  ),
                                  child: const Text('Voucher'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Delete sale',
                          icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                          onPressed: () async {
                            final ok = await confirmAction(
                              context,
                              title: 'Delete sale record?',
                              message: str(s, const ['invoiceNumber']),
                              confirmLabel: 'OK',
                              destructive: true,
                            );
                            if (ok && context.mounted) {
                              await onMutate(
                                () => repo.deleteCompanySale(company.id, idOf(s)),
                                success: 'Sale record deleted',
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ]),
    );
  }
}

/// The web "Sales Invoice — …" voucher (f4).
class _SaleVoucher extends StatelessWidget {
  const _SaleVoucher({required this.sale, required this.companyName});
  final Json sale;
  final String companyName;

  @override
  Widget build(BuildContext context) {
    final s = sale;
    final total = _n(s['totalAmount']);
    final paid = _n(s['paidAmount']);
    final status = str(s, const ['paymentStatus'], 'Pending');
    final tax = _n(s['taxPercent']) == 0 ? 18 : _n(s['taxPercent']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoRow('Company', companyName),
        InfoRow('Reference', str(s, const ['invoiceNumber'])),
        InfoRow('Date', str(s, const ['date'])),
        InfoRow('Item', str(s, const ['itemDescription'])),
        InfoRow(
          'Qty × Rate',
          '${str(s, const ['quantity'])} ${str(s, const ['unit'])} @ ₹${Fmt.number(_n(s['unitRate']))}',
        ),
        InfoRow('GST', '${Fmt.number(tax)}%'),
        InfoRow('Total', _rs(total)),
        InfoRow('Paid', _rs(paid)),
        InfoRow('Balance', _rs(total - paid > 0 ? total - paid : 0)),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Text('Status', style: AppFonts.panel(size: 13, color: context.panel.textMuted)),
              const Spacer(),
              Pill(
                status,
                color: switch (status) {
                  'Paid' => _green,
                  'Partially Paid' => _orange,
                  'Pending' || 'Overdue' => _red,
                  _ => _grey,
                },
                dense: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _orange),
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _ProductForm extends StatefulWidget {
  const _ProductForm();

  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _sub = TextEditingController();
  final _rate = TextEditingController();
  final _qty = TextEditingController();
  final _spec = TextEditingController();
  final _desc = TextEditingController();
  String _unit = 'Nos';
  String? _category;
  List<String> _categories = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final list = await CrmRecordsRepository.of(context).productCategories();
        if (mounted) {
          setState(
            () => _categories = list
                .map((c) => str(c, const ['name', 'title']))
                .where((s) => s.isNotEmpty)
                .toList(),
          );
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _brand, _sub, _rate, _qty, _spec, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String? optionalNumber(String v) => num.tryParse(v) == null || num.parse(v) < 0 ? 'Enter a valid number' : null;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _requiredField(_name, 'Product Name', 'Please enter product name', hint: 'e.g. UltraTech Super Cement 53G'),
          const SizedBox(height: 10),
          PanelTextField(controller: _brand, label: 'Brand', hint: 'e.g. UltraTech, Tata Steel'),
          const SizedBox(height: 10),
          WebDropdownField<String>(
            key: ValueKey('cat-${_categories.length}'),
            initialValue: _category,
            isExpanded: true,
            hint: const Text('Select category'),
            decoration: const InputDecoration(labelText: 'Category *'),
            items: [
              for (final cat in _categories)
                DropdownMenuItem(value: cat, child: Text(cat, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _category = v),
            validator: (v) => v == null ? 'Please enter or choose category' : null,
          ),
          const SizedBox(height: 10),
          PanelTextField(controller: _sub, label: 'Sub-Category', hint: 'e.g. Grade 53, Fe 550D'),
          const SizedBox(height: 10),
          PanelDropdown<String>(
            label: 'Unit of Measurement',
            required: true,
            value: _unit,
            items: _productUnits.keys.toList(),
            itemLabel: (u) => _productUnits[u] ?? u,
            onChanged: (v) => setState(() => _unit = v ?? 'Nos'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PanelTextField(
                  controller: _rate,
                  label: 'Rate / Unit Price (₹)',
                  hint: '350',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: optionalNumber,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PanelTextField(
                  controller: _qty,
                  label: 'Available Quantity',
                  hint: '1000',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: optionalNumber,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: _spec,
            label: 'Technical Specification',
            hint: 'e.g. IS 269:2015 Compliant, 50kg HDPE Bag',
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: _desc,
            label: 'Description & Notes',
            maxLines: 2,
            hint: 'Optional product description or sourcing remarks...',
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _green),
            onPressed: () {
              if (!(_formKey.currentState?.validate() ?? false)) return;
              String? text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
              Navigator.pop(context, <String, dynamic>{
                'name': _name.text.trim(),
                'brand': ?text(_brand),
                'category': _category,
                'subCategory': ?text(_sub),
                'unit': _unit,
                if (_rate.text.trim().isNotEmpty) 'rate': num.parse(_rate.text.trim()),
                if (_qty.text.trim().isNotEmpty) 'quantityAvailable': num.parse(_qty.text.trim()),
                'specification': ?text(_spec),
                'description': ?text(_desc),
              });
            },
            child: const Text('Add to Catalog'),
          ),
        ],
      ),
    );
  }
}

/// "Record Sales Transaction" (u4) with the "From Customer Orders" quick fill.
class _SaleForm extends StatefulWidget {
  const _SaleForm({required this.company});
  final CompanyRecord company;

  @override
  State<_SaleForm> createState() => _SaleFormState();
}

class _SaleFormState extends State<_SaleForm> {
  final _formKey = GlobalKey<FormState>();
  late final List<Json> _plants = asJsonList(widget.company.raw['plants']);
  late final _invoice = TextEditingController(text: companySaleNumber('INV'));
  late final _so = TextEditingController(text: companySaleNumber('SO'));
  final _item = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _rate = TextEditingController(text: '0');
  final _tax = TextEditingController(text: '18');
  final _total = TextEditingController(text: '0');
  final _paid = TextEditingController(text: '0');
  late final _address = TextEditingController(text: widget.company.address);
  late String _plant = _plants.isNotEmpty && str(_plants.first, const ['name']).isNotEmpty
      ? str(_plants.first, const ['name'])
      : 'Main Batching Plant (Perundurai)';
  DateTime? _date = DateTime.now();
  String _unit = 'cu.m';
  String _payment = 'Pending';
  String _dispatch = 'Delivered';
  List<Json> _orders = const [];
  String? _order;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final orders = (await CrmRecordsRepository.of(context).orders()).map((o) => o.raw).toList();
        if (mounted) setState(() => _orders = orders);
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    for (final c in [_invoice, _so, _item, _qty, _rate, _tax, _total, _paid, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  String _num(num v) => v == v.truncate() ? '${v.toInt()}' : '$v';

  void _recalc() {
    _total.text = _num(
      companySaleTotal(num.tryParse(_qty.text) ?? 0, num.tryParse(_rate.text) ?? 0, num.tryParse(_tax.text) ?? 0),
    );
  }

  static String _orderKey(Json o) => str(o, const ['_id', 'id', 'orderNumber']);

  void _fillFromOrder(String? key) {
    final o = _orders.where((x) => _orderKey(x) == key).firstOrNull;
    setState(() => _order = key);
    if (o == null) return;
    final f = saleFromOrder(o, widget.company.address);
    setState(() {
      _so.text = '${f['soNumber']}';
      _invoice.text = '${f['invoiceNumber']}';
      _item.text = '${f['itemDescription']}';
      _qty.text = _num(f['quantity'] as num);
      _rate.text = _num(f['unitRate'] as num);
      _tax.text = '18';
      _total.text = _num(f['totalAmount'] as num);
      _paid.text = _num(f['paidAmount'] as num);
      _payment = '${f['paymentStatus']}';
      _dispatch = '${f['dispatchStatus']}';
      _address.text = '${f['destinationAddress']}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final plants = companySalePlants(_plants);
    String? numeric(String v) => num.tryParse(v) == null ? 'Enter a number' : null;
    const payments = {'Paid': 'Paid in Full', 'Partially Paid': 'Partially Paid', 'Pending': 'Pending', 'Overdue': 'Overdue'};
    const dispatches = ['Delivered', 'In Transit', 'Dispatched', 'Pending'];
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _green.withValues(alpha: c.isDark ? 0.14 : 0.07),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _green.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '⚡ Quick-Fill from Catalog or Orders',
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: _green),
                ),
                const SizedBox(height: 8),
                WebDropdownField<String>(
                  key: ValueKey('orders-${_orders.length}'),
                  initialValue: _order,
                  isExpanded: true,
                  hint: const Text('Search order...'),
                  decoration: const InputDecoration(labelText: 'From Customer Orders', isDense: true),
                  items: [
                    for (final o in _orders)
                      if (_orderKey(o).isNotEmpty)
                        DropdownMenuItem(
                          value: _orderKey(o),
                          child: Text(saleOrderLabel(o), overflow: TextOverflow.ellipsis),
                        ),
                  ],
                  onChanged: _fillFromOrder,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _requiredField(_invoice, 'Invoice Number', "'invoiceNumber' is required", hint: 'INV-2026-0012'),
          const SizedBox(height: 10),
          PanelTextField(controller: _so, label: 'Sales Order (SO)', hint: 'SO-2026-0912'),
          const SizedBox(height: 10),
          PanelDateField(label: 'Invoice Date', required: true, value: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: 10),
          PanelDropdown<String>(
            label: 'Dispatch Plant',
            value: _plant,
            items: plants.keys.toList(),
            itemLabel: (p) => plants[p] ?? p,
            onChanged: (v) => setState(() => _plant = v ?? _plant),
          ),
          const SizedBox(height: 10),
          _requiredField(
            _item,
            'Material / Product',
            "'itemDescription' is required",
            hint: 'e.g. Ready Mix Concrete M30 Grade',
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PanelTextField(
                  controller: _qty,
                  label: 'Quantity',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => _recalc(),
                  validator: numeric,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PanelDropdown<String>(
                  label: 'Unit',
                  value: _unit,
                  items: companySaleUnits.keys.toList(),
                  itemLabel: (u) => companySaleUnits[u] ?? u,
                  onChanged: (v) => setState(() => _unit = v ?? _unit),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PanelTextField(
                  controller: _rate,
                  label: 'Rate (₹)',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => _recalc(),
                  validator: numeric,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PanelTextField(
                  controller: _tax,
                  label: 'GST %',
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _recalc(),
                  validator: (v) {
                    final n = num.tryParse(v);
                    return n == null || n < 0 || n > 28 ? 'Enter 0–28' : null;
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _requiredField(
            _total,
            'Total Amount (₹)',
            "'totalAmount' is required",
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            extra: numeric,
          ),
          const SizedBox(height: 10),
          PanelTextField(
            controller: _paid,
            label: 'Paid (₹)',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: numeric,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() {
                final total = num.tryParse(_total.text) ?? 0;
                _paid.text = _num(total);
                _payment = total > 0 ? 'Paid' : 'Pending';
              }),
              child: const Text('Mark Full Paid'),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: PanelDropdown<String>(
                  key: ValueKey('pay-$_payment'),
                  label: 'Payment Status',
                  value: _payment,
                  items: {...payments.keys, _payment}.toList(),
                  itemLabel: (p) => payments[p] ?? p,
                  onChanged: (v) => setState(() => _payment = v ?? 'Pending'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PanelDropdown<String>(
                  key: ValueKey('dispatch-$_dispatch'),
                  label: 'Dispatch Status',
                  value: _dispatch,
                  items: {...dispatches, _dispatch}.toList(),
                  onChanged: (v) => setState(() => _dispatch = v ?? 'Delivered'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PanelTextField(controller: _address, label: 'Delivery Address', hint: 'Site address'),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _green),
            onPressed: () {
              if (!(_formKey.currentState?.validate() ?? false) || _date == null) return;
              final d = _date!;
              Navigator.pop(context, <String, dynamic>{
                'invoiceNumber': _invoice.text.trim(),
                'soNumber': _so.text.trim(),
                'date': '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
                'plantName': _plant,
                'itemDescription': _item.text.trim(),
                'quantity': num.tryParse(_qty.text.trim()) ?? 1,
                'unit': _unit,
                'unitRate': num.tryParse(_rate.text.trim()) ?? 0,
                'taxPercent': num.tryParse(_tax.text.trim()) ?? 0,
                'totalAmount': num.tryParse(_total.text.trim()) ?? 0,
                'paidAmount': num.tryParse(_paid.text.trim()) ?? 0,
                'paymentStatus': _payment,
                'dispatchStatus': _dispatch,
                'destinationAddress': _address.text.trim(),
              });
            },
            child: const Text('Save Sale'),
          ),
        ],
      ),
    );
  }
}

// ─── Activity logs ───────────────────────────────────────────────────────────

class _ActivityTab extends StatefulWidget {
  const _ActivityTab({required this.data, required this.onReload, required this.onMutate});
  final _CompanyData data;
  final Future<void> Function() onReload;
  final _Mutate onMutate;

  @override
  State<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<_ActivityTab> {
  String _filter = 'all';

  static (Color, IconData) _tone(String category) => switch (category) {
    'task' => (_orange, Icons.event_available_rounded),
    'transaction' => (_sky, Icons.currency_rupee_rounded),
    'product' => (_green, Icons.inventory_2_outlined),
    'note' => (_violet, Icons.sticky_note_2_outlined),
    _ => (_blue, Icons.history_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final entries = widget.data.activity;
    final visible = filterCompanyActivity(entries, _filter);
    return RefreshIndicator(
      onRefresh: widget.onReload,
      child: _tabList([
        _Section(
          title: 'Company Audit Trail & Interconnected Activities',
          subtitle:
              'Chronological activity timeline interconnected with tasks, orders, payments, products, and '
              'status audits.',
          action: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final f in companyActivityFilters.entries)
                ChoiceChip(
                  label: Text('${f.value} (${companyActivityCount(entries, f.key)})'),
                  selected: _filter == f.key,
                  onSelected: (_) => setState(() => _filter = f.key),
                  visualDensity: VisualDensity.compact,
                ),
              Tooltip(
                message: 'Log activity',
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _orange, visualDensity: VisualDensity.compact),
                  onPressed: () async {
                    final body = await showPanelSheet<Json>(
                      context,
                      title: 'Log Note / Activity',
                      builder: (_) => const _ActivityForm(),
                    );
                    if (body == null || !context.mounted) return;
                    await widget.onMutate(
                      () => CrmRecordsRepository.of(context).addCompanyActivity(
                        widget.data.company.id,
                        str(body, const ['action']),
                        str(body, const ['description']),
                        category: str(body, const ['category'], 'note'),
                      ),
                      success: 'Activity logged',
                    );
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Log Note'),
                ),
              ),
            ],
          ),
          children: [
            if (visible.isEmpty) const TabMessage(icon: Icons.history_rounded, title: 'No activities found for this category.'),
            for (final e in visible)
              Builder(
                builder: (context) {
                  final (color, icon) = _tone(e.category);
                  return PanelCard(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 18, color: color),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    e.action,
                                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                                  ),
                                  Pill(e.category.toUpperCase(), color: color, dense: true),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${dayjsFromNow(e.timestamp)} (${dayjsDateTime(e.timestamp)})',
                                style: AppFonts.panel(size: 11, color: c.textSubtle),
                              ),
                              if (e.description.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(e.description, style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
                              ],
                              const SizedBox(height: 4),
                              Text.rich(
                                TextSpan(
                                  text: 'Logged by: ',
                                  children: [
                                    TextSpan(
                                      text: e.performedBy.isEmpty ? 'System' : e.performedBy,
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                                style: AppFonts.panel(size: 11, color: c.textSubtle),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ]),
    );
  }
}

class _ActivityForm extends StatefulWidget {
  const _ActivityForm();

  @override
  State<_ActivityForm> createState() => _ActivityFormState();
}

class _ActivityFormState extends State<_ActivityForm> {
  final _formKey = GlobalKey<FormState>();
  final _action = TextEditingController();
  final _description = TextEditingController();
  String _category = 'note';

  @override
  void dispose() {
    _action.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelDropdown<String>(
            label: 'Category',
            required: true,
            value: _category,
            items: _activityCategories.keys.toList(),
            itemLabel: (k) => _activityCategories[k] ?? k,
            onChanged: (v) => setState(() => _category = v ?? 'note'),
          ),
          const SizedBox(height: 10),
          _requiredField(
            _action,
            'Action Title',
            'Please enter action title',
            hint: 'e.g. Client Site Visit, Credit Review, Rate Negotiation',
          ),
          const SizedBox(height: 10),
          _requiredField(
            _description,
            'Description',
            'Please describe the activity',
            maxLines: 3,
            hint: 'Describe the discussion or update...',
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (!(_formKey.currentState?.validate() ?? false)) return;
              Navigator.pop(context, <String, dynamic>{
                'category': _category,
                'action': _action.text.trim(),
                'description': _description.text.trim(),
              });
            },
            child: const Text('OK'), // the web modal's default OK button
          ),
        ],
      ),
    );
  }
}
