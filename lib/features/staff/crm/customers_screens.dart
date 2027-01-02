import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../permissions.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'customer_calendar.dart';
import 'customer_import.dart';
import 'customers_list_logic.dart';
import 'lead_inactivity_sheet.dart' show showCrmInactivitySheet;

export 'customer_form_screen.dart';

// Customer Management — the live web page F$e (list, KPIs, filters, Order
// Products modal, export) with mobile cards instead of the table. The
// create / edit form (z4) lives in customer_form_screen.dart.

const customerTypes = customerTypeList;

/// Lead / customer channels from GET /leads/enums (agent is picked separately).
const customerSources = customerDefaultSources;

String sourceLabel(String s) => switch (s.toLowerCase()) {
  'referel' || 'referral' => 'Referral',
  'indiamart' => 'IndiaMART',
  'whatsapp' => 'WhatsApp',
  _ => Fmt.label(s),
};

/// Permission helpers with the same keys the web customer pages check.
class CustomerPerms {
  CustomerPerms(BuildContext context, {bool listen = true}) : p = staffPermissions(context, listen: listen);
  final Permissions p;

  bool get create =>
      p.canCreate(ModuleKeys.crm, 'customers') ||
      p.canCreate(ModuleKeys.crm, 'customers', 'customers-create-edit');
  bool get update =>
      p.canUpdate(ModuleKeys.crm, 'customers') ||
      p.canUpdate(ModuleKeys.crm, 'customers', 'customers-create-edit');
  bool get delete => p.canDelete(ModuleKeys.crm, 'customers');
  bool get createRfq =>
      p.canCreate(ModuleKeys.crm, 'customer-rfq') ||
      p.canCreate(ModuleKeys.crm, 'customer-rfq', 'rfq-create');
  bool get viewRfqs => p.hasAccess(ModuleKeys.crm, 'customer-rfq');
  bool get viewOrders => p.hasAccess(ModuleKeys.orders);
  bool get recordOrderPayment => p.canCreate(ModuleKeys.payments);
  bool get superAdmin => p.isSuperAdmin;

  /// canImport (= canCreate) on customers, customers-directory or
  /// customers-create-edit.
  bool get import =>
      p.hasPermission(ModuleKeys.crm, submodule: 'customers', action: 'import') ||
      p.hasPermission(
        ModuleKeys.crm,
        submodule: 'customers',
        page: 'customers-directory',
        action: 'import',
      ) ||
      p.hasPermission(
        ModuleKeys.crm,
        submodule: 'customers',
        page: 'customers-create-edit',
        action: 'import',
      );
  bool get export =>
      p.hasPermission(ModuleKeys.crm, submodule: 'customers', action: 'export') ||
      p.hasPermission(ModuleKeys.crm, submodule: 'customers', page: 'customers-directory', action: 'export');
}

/// CRM no-order inactivity rule in words (the web's inactivityRuleText).
String customerInactivityRule(int? days) => days != null && days > 0
    ? 'no orders in the last $days day${days == 1 ? '' : 's'}'
    : 'no orders within the CRM inactivity days limit';

/// Payment status colour of the web cards (Paid / Partial / No Orders / Pending).
Color customerPaymentColor(BuildContext context, String status) {
  final c = context.panel;
  return switch (status) {
    'Paid' => c.success,
    'Partial' => c.warning,
    'No Orders' => c.textMuted,
    _ => c.danger,
  };
}

// ═══════════════════════════════════════════════════════════════════════════
// List
// ═══════════════════════════════════════════════════════════════════════════

class CustomersListScreen extends StatefulWidget {
  const CustomersListScreen({super.key});

  @override
  State<CustomersListScreen> createState() => _CustomersListScreenState();
}

class _CustomersListScreenState extends State<CustomersListScreen> {
  final _list = GlobalKey<RecordListState<CustomerRecord>>();

  /// Per-customer products, totals and payment status (order based).
  final Map<String, CustomerAccount> _accounts = {};
  List<Json> _agents = const [];
  bool _agentsRequested = false;

  /// GET /leads/enums sources (null until loaded → the default channels).
  List<String>? _sources;
  bool _sourcesRequested = false;
  List<CustomerRecord> _all = const [];

  /// lastOrderInactivityDays from GET /settings/crm (super admin only).
  int? _inactivityDays;
  bool _settingsRequested = false;

  Future<void> _reload() async => _list.currentState?.reload();

  Future<void> _loadSettings() async {
    try {
      final s = await CrmRecordsRepository.of(context).crmSettings();
      final d = numOrNull(s, const ['lastOrderInactivityDays'])?.toInt();
      if (mounted) setState(() => _inactivityDays = d != null && d > 0 ? d : null);
    } catch (_) {}
  }

  Future<List<CustomerRecord>> _load() async {
    final repo = CrmRecordsRepository.of(context);
    final perms = CustomerPerms(context, listen: false);
    final me = context.read<AuthController>().user?.raw;
    if (perms.superAdmin && !_settingsRequested) {
      _settingsRequested = true;
      _loadSettings();
    }
    if (!_agentsRequested) {
      _agentsRequested = true;
      repo
          .agents()
          .then((a) => mounted ? setState(() => _agents = [for (final x in a) x.raw]) : null)
          .catchError((_) => null);
    }
    if (!_sourcesRequested) {
      _sourcesRequested = true;
      CustomerPageApi.of(context)
          .leadSources()
          .then((s) => mounted ? setState(() => _sources = s) : null)
          .catchError((_) => null);
    }
    final customersFuture = repo.customers();
    final ordersFuture = repo
        .orders()
        .then((o) => [for (final x in o) x.raw])
        .catchError((_) => <Json>[]);
    final rfqsFuture = repo.rfqs().then((r) => [for (final x in r) x.raw]).catchError((_) => <Json>[]);
    final rows = customerListRows([for (final c in await customersFuture) c.raw]);
    final orders = customerListOrderScope(await ordersFuture, rows, superAdmin: perms.superAdmin);
    final rfqs = customerListRfqScope(await rfqsFuture, me, superAdmin: perms.superAdmin);
    _accounts
      ..clear()
      ..addAll({for (final c in rows) c.id: customerAccount(c, orders, rfqs)});
    if (mounted) setState(() => _all = rows);
    return rows;
  }

  CustomerAccount _a(CustomerRecord c) => _accounts[c.id] ?? customerAccount(c, const [], const []);

  Future<void> _open(String path, {Object? extra}) async {
    final changed = await context.push<bool>(path, extra: extra);
    if (changed == true) _reload();
  }

  Future<void> _import() async {
    final repo = CrmRecordsRepository.of(context);
    var users = const <Json>[];
    try {
      users = await CustomerPageApi.of(context).users();
    } catch (_) {}
    if (!mounted) return;
    await showCustomerImport(context, customerImportSpec(repo, users.map(StaffOption.new).toList()));
    _reload();
  }

  Future<void> _export() async {
    final rows = [
      for (final x in _list.currentState?.visible ?? const <CustomerRecord>[])
        [
          x.raw['customerId'],
          x.raw['name'],
          x.raw['mobile'],
          x.raw['email'],
          x.raw['location'],
          x.raw['assignedTo'],
          _a(x).status,
          _a(x).totalAmount,
          _a(x).paidAmount,
          _a(x).balanceAmount,
        ],
    ];
    try {
      final saved = await saveCustomerCsv(customerExportCsv(rows));
      if (saved && mounted) showSnack(context, 'Customers exported successfully.');
    } catch (e) {
      if (mounted) showCrmError(context, e);
    }
  }

  Future<void> _openInactivity() async {
    if (await showCrmInactivitySheet(context)) {
      await _loadSettings();
      _reload();
    }
  }

  /// Status counts of the filtered list (the web's "Active (n)" labels).
  int _count(bool active) {
    final rows = _list.currentState?.visible ?? _all;
    return rows.where((x) => x.isActive == active).length;
  }

  String _sourceOptionLabel(String o, List<CustomerAgentOption> agents) {
    if (!o.startsWith('agent:')) return customerListSourceLabel(o);
    final a = agents.where((a) => a.value == o).firstOrNull;
    if (a == null) return 'Agent';
    return a.label.isEmpty ? a.agentName : a.label;
  }

  @override
  Widget build(BuildContext context) {
    final perms = CustomerPerms(context);
    final c = context.panel;
    final me = context.watch<AuthController>().user?.raw;
    final agents = customerAgentOptions(_agents);
    final agentLogin = customerAgentLogin(me, superAdmin: perms.superAdmin);
    final sourceOptions = customerSourceFilterOptions(
      sources: _sources ?? customerDefaultSources,
      agents: agents,
      agentLogin: agentLogin,
      agentLoginIds: agentLogin && me != null ? customerAgentLoginIds(me) : const [],
    );
    final rule = customerInactivityRule(_inactivityDays);
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'customers',
      title: 'Customer Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Customer Management')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        floatingActionButton: perms.create
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => _open('/staff/customers/new'),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Customer'),
              )
            : null,
        body: Column(
          children: [
            CrmActionBar([
              CrmAction(
                'Customer Activities',
                Icons.event_note_outlined,
                () => context.push('/staff/crm/activities?scope=customer'),
              ),
              if (perms.delete)
                CrmAction(
                  'Deleted History',
                  Icons.history_rounded,
                  () => showDeletedHistory(
                    context,
                    entityType: 'customer',
                    title: 'Deleted Customers History',
                    onRestored: _reload,
                  ),
                ),
              if (perms.superAdmin)
                CrmAction(
                  'Inactivity: ${_inactivityDays == null ? 'Off' : '${_inactivityDays}d'}',
                  Icons.schedule_rounded,
                  _openInactivity,
                ),
              if (perms.import) CrmAction('Import', Icons.upload_file_rounded, _import),
              if (perms.export) CrmAction('Export', Icons.download_rounded, _export),
            ]),
            Expanded(
              child: RecordList<CustomerRecord>(
                key: _list,
                load: _load,
                noun: 'customer',
                pageSize: 10,
                searchHint: 'Search by name, mobile, email, ID…',
                emptyIcon: Icons.contacts_outlined,
                emptyTitle: 'No customers found',
                // Each field on its own line so a query never spans two fields.
                searchText: (x) => [
                  x.raw['name'],
                  x.raw['customerId'],
                  x.raw['mobile'],
                  x.raw['email'],
                  x.raw['location'],
                  x.raw['gst'],
                  x.raw['assignedTo'],
                ].map(jsStr).join('\n'),
                dateOf: (x) => x.createdAt,
                filters: [
                  RecordFilter(
                    label: 'Status',
                    allLabel: 'All Status',
                    options: const ['active', 'inactive'],
                    labelOf: (o) => o == 'active' ? 'Active (${_count(true)})' : 'Inactive (${_count(false)})',
                    test: (x, f) => f == 'active' ? x.isActive : !x.isActive,
                  ),
                  RecordFilter(
                    label: 'Source',
                    allLabel: 'All Sources',
                    options: sourceOptions,
                    labelOf: (o) => _sourceOptionLabel(o, agents),
                    test: (x, f) => customerMatchesSource(x.raw, f),
                  ),
                  RecordFilter(
                    label: 'Customer Type',
                    allLabel: 'All Types',
                    options: customerTypeFilterOptions(_all),
                    test: (x, f) => jsStr(x.raw['customerType']).toLowerCase() == f.toLowerCase(),
                  ),
                  RecordFilter(
                    label: 'GST',
                    allLabel: 'All GST',
                    multi: false,
                    options: const ['yes', 'no'],
                    labelOf: (o) => o == 'yes' ? 'GST: Yes' : 'GST: No',
                    test: (x, f) => f == 'yes' ? customerHasGst(x) : !customerHasGst(x),
                  ),
                  RecordFilter(
                    label: 'Payment',
                    allLabel: 'All Payments',
                    options: const ['Paid', 'Partial', 'Pending', 'No Orders'],
                    test: (x, f) => _a(x).status == f,
                  ),
                ],
                columns: [
                  RecordColumn(
                    'Customer ID',
                    _customerCode,
                    width: 148,
                    cellBuilder: (ctx, x) => Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: ctx.panel.info, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _customerCode(x),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: ctx.panel.action),
                          ),
                        ),
                      ],
                    ),
                  ),
                  RecordColumn(
                    'Customer Name',
                    (x) => jsStr(x.raw['name']),
                    width: 168,
                    cellBuilder: (ctx, x) => Text(
                      jsStr(x.raw['name']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: ctx.panel.textPrimary),
                    ),
                  ),
                  RecordColumn(
                    'District',
                    (x) => x.district.isEmpty ? '—' : x.district,
                    width: 132,
                    cellBuilder: (ctx, x) => Row(
                      children: [
                        Icon(Icons.location_on_outlined, size: 13, color: ctx.panel.info),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            x.district.isEmpty ? '—' : x.district,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 12.5, color: ctx.panel.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  RecordColumn(
                    'Source',
                    (x) => _customerSourceLabel(x),
                    width: 118,
                    cellBuilder: (ctx, x) => Align(
                      alignment: Alignment.centerLeft,
                      child: _CustomerSourcePill(customer: x),
                    ),
                  ),
                  RecordColumn(
                    'Assigned To',
                    (x) => _assignee(x).isEmpty ? 'Unassigned' : _assignee(x),
                    width: 136,
                    cellBuilder: (ctx, x) {
                      final name = _assignee(x);
                      return Text(
                        name.isEmpty ? 'Unassigned' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(
                          size: 12,
                          weight: name.isEmpty ? FontWeight.w400 : FontWeight.w500,
                          color: name.isEmpty ? ctx.panel.textMuted : ctx.panel.textPrimary,
                        ).copyWith(fontStyle: name.isEmpty ? FontStyle.italic : null),
                      );
                    },
                  ),
                  RecordColumn(
                    'Status',
                    (x) => x.isActive ? 'Active' : 'Inactive',
                    width: 118,
                    cellBuilder: (ctx, x) => Align(
                      alignment: Alignment.centerLeft,
                      child: _CustomerStatusBadge(
                        active: x.isActive,
                        onTap: perms.update
                            ? () => toggleCustomerStatus(ctx, x, onDone: _reload, inactivityRule: rule)
                            : null,
                      ),
                    ),
                  ),
                  RecordColumn(
                    'Available Credit',
                    (x) => rupees(customerAvailableCredit(x)),
                    width: 132,
                    numeric: true,
                    cellBuilder: (ctx, x) {
                      final avail = customerAvailableCredit(x);
                      return Text(
                        rupees(avail),
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(
                          size: 12.5,
                          weight: FontWeight.w700,
                          color: avail > 0 ? ctx.panel.success : ctx.panel.danger,
                        ),
                      );
                    },
                  ),
                  RecordColumn(
                    'Created Date',
                    (x) => Fmt.date(_customerCreatedDate(x)),
                    width: 118,
                    cellBuilder: (ctx, x) => Text(
                      Fmt.date(_customerCreatedDate(x)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12, color: ctx.panel.textPrimary),
                    ),
                  ),
                  RecordColumn(
                    'Time',
                    (x) => Fmt.time(x.createdAt),
                    width: 96,
                    cellBuilder: (ctx, x) => Text(
                      Fmt.time(x.createdAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12, color: ctx.panel.textMuted),
                    ),
                  ),
                  RecordColumn(
                    'Actions',
                    (_) => '',
                    width: 64,
                    cellBuilder: (ctx, x) => Center(
                      child: _customerRowMenu(
                        ctx,
                        customer: x,
                        account: _a(x),
                        perms: perms,
                        onOpen: _open,
                        onChanged: _reload,
                        inactivityRule: rule,
                      ),
                    ),
                  ),
                ],
                onRowTap: (x) => _open('/staff/customers/${x.id}'),
                calendar: (context, visible, header) => CustomerCalendarView(
                  customers: visible,
                  statusOf: (x) => _a(x).status,
                  header: header,
                ),
                header: (context, all, visible) {
                  final status = _list.currentState?.selectedOf(0) ?? const <String>{};
                  return _CustomerKpis(
                    visible: visible,
                    accountOf: _a,
                    activeFiltered: status.contains('active'),
                    onTotal: () {
                      if (status.isNotEmpty) _list.currentState?.selectFilter(0, const {});
                    },
                    onActive: () => _list.currentState?.selectFilter(
                      0,
                      status.contains('active') ? ({...status}..remove('active')) : {...status, 'active'},
                    ),
                  );
                },
                itemBuilder: (context, cust, reload) => _CustomerCard(
                  customer: cust,
                  account: _a(cust),
                  onOpen: _open,
                  onChanged: reload,
                  inactivityRule: rule,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _assignee(CustomerRecord x) => jsStr(x.raw['assignedTo']).trim();

DateTime? _customerCreatedDate(CustomerRecord x) =>
    x.createdAt ?? dateOrNull(x.raw, const ['customerDate']);

String _customerSourceLabel(CustomerRecord x) {
  final tag = customerSourceTag(x.raw);
  return tag.isEmpty ? 'Website' : tag;
}

String _customerPaymentPath(CustomerRecord cust, CustomerAccount account) {
  final orderId = customerPaymentOrderId(account);
  return orderId != null ? '/staff/payments/order/$orderId' : '/staff/customers/${cust.id}?pay=1';
}

Widget _customerRowMenu(
  BuildContext context, {
  required CustomerRecord customer,
  required CustomerAccount account,
  required CustomerPerms perms,
  required Future<void> Function(String path, {Object? extra}) onOpen,
  required Future<void> Function() onChanged,
  String? inactivityRule,
}) {
  final payments = _customerPaymentPath(customer, account);
  return crmMenu(context, [
    CrmMenuItem(
      'View Products',
      Icons.inventory_2_outlined,
      () => showCustomerProductsSheet(context, customer, account),
    ),
    CrmMenuItem('Payment Details', Icons.receipt_long_outlined, () => onOpen(payments)),
    CrmMenuItem('Update Payment', Icons.payments_outlined, () => onOpen(payments)),
    if (perms.update)
      CrmMenuItem(
        'Edit Customer',
        Icons.edit_outlined,
        () => onOpen('/staff/customers/${customer.id}/edit', extra: customer),
      ),
    if (perms.update)
      CrmMenuItem(
        customer.isActive ? 'Mark Inactive' : 'Mark Active',
        customer.isActive ? Icons.block_rounded : Icons.check_circle_outline,
        () => toggleCustomerStatus(context, customer, onDone: onChanged, inactivityRule: inactivityRule),
      ),
    if (perms.delete)
      CrmMenuItem(
        'Delete Customer',
        Icons.delete_outline_rounded,
        () => deleteCustomerFlow(context, customer, outstanding: account.balanceAmount, onDone: onChanged),
        destructive: true,
      ),
  ]);
}

class _CustomerStatusBadge extends StatelessWidget {
  const _CustomerStatusBadge({required this.active, this.onTap});
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final fg = active ? c.success : c.danger;
    final bg = active
        ? (c.isDark ? c.success.withValues(alpha: 0.18) : const Color(0xFFF0FDF4))
        : (c.isDark ? c.danger.withValues(alpha: 0.18) : const Color(0xFFFEF2F2));
    final border = active
        ? (c.isDark ? c.success.withValues(alpha: 0.35) : const Color(0xFFBBF7D0))
        : (c.isDark ? c.danger.withValues(alpha: 0.35) : const Color(0xFFFECACA));
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(active ? Icons.check_circle_rounded : Icons.block_rounded, size: 12, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              active ? 'Active' : 'Inactive',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: fg),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return pill;
    return InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: pill);
  }
}

class _CustomerSourcePill extends StatelessWidget {
  const _CustomerSourcePill({required this.customer});
  final CustomerRecord customer;

  @override
  Widget build(BuildContext context) {
    final raw = customer.raw;
    final key = customerSourceKey(raw);
    final label = _customerSourceLabel(customer);
    final color = switch (key) {
      'agent' => const Color(0xFF0891B2),
      'referel' => context.panel.success,
      _ => context.panel.info,
    };
    return Pill(label, color: color, dense: true);
  }
}

/// Customer ID cell: the code, else the first 10 id characters, else CUST-001.
String _customerCode(CustomerRecord x) {
  final code = jsStr(x.raw['customerId']);
  if (code.isNotEmpty) return code;
  final id = jsStr(x.raw['id']);
  return id.isEmpty ? 'CUST-001' : (id.length > 10 ? id.substring(0, 10) : id).toUpperCase();
}

class _CustomerKpis extends StatelessWidget {
  const _CustomerKpis({
    required this.visible,
    required this.accountOf,
    required this.activeFiltered,
    this.onTotal,
    this.onActive,
  });
  final List<CustomerRecord> visible;
  final CustomerAccount Function(CustomerRecord) accountOf;
  final bool activeFiltered;
  final VoidCallback? onTotal;
  final VoidCallback? onActive;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = visible.where((x) => x.isActive).length;
    num revenue = 0;
    num outstanding = 0;
    for (final x in visible) {
      final a = accountOf(x);
      revenue += a.totalAmount;
      outstanding += a.balanceAmount;
    }
    return KpiGrid(
      tiles: [
        CrmKpi(
          label: 'Total Customers',
          value: '${visible.length}',
          caption: '$active Active · ${visible.length - active} Inactive',
          icon: Icons.groups_2_outlined,
          color: c.primary,
          onTap: onTotal,
        ),
        CrmKpi(
          label: 'Active Customers',
          value: '$active',
          caption: activeFiltered ? 'Filtered Active' : 'Active Only',
          icon: Icons.verified_user_outlined,
          color: c.success,
          onTap: onActive,
        ),
        CrmKpi(
          label: 'Total Revenue',
          value: rupees(revenue),
          icon: Icons.receipt_long_outlined,
          color: c.action,
        ),
        CrmKpi(
          label: 'Outstanding Balance',
          value: rupees(outstanding),
          icon: Icons.pending_actions_rounded,
          color: c.warning,
        ),
      ],
    );
  }
}

/// The web's customer card (card view) with the table row's ⋮ actions.
class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    required this.customer,
    required this.account,
    required this.onOpen,
    required this.onChanged,
    this.inactivityRule,
  });
  final CustomerRecord customer;
  final CustomerAccount account;
  final Future<void> Function(String path, {Object? extra}) onOpen;
  final Future<void> Function() onChanged;
  final String? inactivityRule;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cust = customer;
    final perms = CustomerPerms(context);
    final payColor = customerPaymentColor(context, account.status);
    final sourceTag = customerSourceTag(cust.raw);
    final isAgent =
        cust.raw['source'] == 'agent' || jsStr(cust.raw['agent']).isNotEmpty || jsStr(cust.raw['agentName']).isNotEmpty;
    final mobile = jsStr(cust.raw['mobile']);
    final email = jsStr(cust.raw['email']);
    final location = jsStr(cust.raw['location']);
    final assigned = _assignee(cust);
    // The web opens its order payment modal for the first unpaid order;
    // without orders it opens the customer account payment.
    final orderId = customerPaymentOrderId(account);
    final payments = orderId != null
        ? '/staff/payments/order/$orderId'
        : '/staff/customers/${cust.id}?pay=1';
    // Contact lines two to a row: mobile | location, email | assignee.
    final lines = [
      _line(c, RpcIcons.call, mobile.isEmpty ? '—' : mobile, c.success),
      if (location.isNotEmpty) _line(c, Icons.location_on_outlined, location, c.textSubtle),
      if (email.isNotEmpty) _line(c, RpcIcons.mail, email, c.info),
      _line(
        c,
        Icons.person_outline_rounded,
        assigned.isEmpty ? 'Unassigned' : assigned,
        c.info,
        muted: assigned.isEmpty,
      ),
    ];
    return PanelCard(
      onTap: () => onOpen('/staff/customers/${cust.id}'),
      padding: const EdgeInsets.fromLTRB(12, 10, 2, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InitialsAvatar(jsStr(cust.raw['name']), color: payColor, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  jsStr(cust.raw['name']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (cust.customerId.isNotEmpty)
                      Text(cust.customerId, style: AppFonts.mono(size: 11.5, color: c.textMuted)),
                    _CustomerStatusBadge(
                      active: cust.isActive,
                      onTap: perms.update
                          ? () => toggleCustomerStatus(context, cust, onDone: onChanged, inactivityRule: inactivityRule)
                          : null,
                    ),
                    Pill(account.status, color: payColor, dense: true),
                    if (sourceTag.isNotEmpty) Pill(sourceTag, color: isAgent ? c.info : c.textMuted, dense: true),
                  ],
                ),
                const SizedBox(height: 4),
                for (var i = 0; i < lines.length; i += 2)
                  Row(
                    children: [
                      Expanded(child: lines[i]),
                      const SizedBox(width: 8),
                      Expanded(child: i + 1 < lines.length ? lines[i + 1] : const SizedBox.shrink()),
                    ],
                  ),
                const SizedBox(height: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onOpen(payments),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: c.bgSubtle,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        _amount(c, 'Total', rupees(account.totalAmount), c.textPrimary),
                        _amount(c, 'Paid', rupees(account.paidAmount), c.success),
                        _amount(c, 'Balance', rupees(account.balanceAmount), c.action),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          _customerRowMenu(
            context,
            customer: cust,
            account: account,
            perms: perms,
            onOpen: onOpen,
            onChanged: onChanged,
            inactivityRule: inactivityRule,
          ),
        ],
      ),
    );
  }

  /// One column of the amounts strip: a small label over the value.
  Widget _amount(PanelColors c, String label, String value, Color color) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppFonts.panel(size: 10.5, color: c.textMuted)),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: color),
        ),
      ],
    ),
  );

  Widget _line(PanelColors c, IconData icon, String text, Color iconColor, {bool muted = false}) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Row(
      children: [
        Icon(icon, size: 13, color: iconColor),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(
              size: 12.5,
              color: muted ? c.textSubtle : c.textSecondary,
              weight: muted ? FontWeight.w400 : FontWeight.w500,
            ).copyWith(fontStyle: muted ? FontStyle.italic : null),
          ),
        ),
      ],
    ),
  );
}

/// Status badge / menu: an inactive customer is reactivated with PATCH
/// /customers/:id/status; active customers are never deactivated by hand
/// (they go inactive automatically under the CRM inactivity rule).
Future<void> toggleCustomerStatus(
  BuildContext context,
  CustomerRecord cust, {
  required Future<void> Function() onDone,
  String? inactivityRule,
}) async {
  if (!CustomerPerms(context, listen: false).update) {
    showSnack(context, 'You do not have permission to update customer status.');
    return;
  }
  if (cust.isActive) {
    showSnack(
      context,
      'Active customers cannot be manually deactivated. They become inactive automatically when there are ${inactivityRule ?? customerInactivityRule(null)}.',
    );
    return;
  }
  final name = jsStr(cust.raw['name']).isNotEmpty
      ? jsStr(cust.raw['name'])
      : (jsStr(cust.raw['customerName']).isNotEmpty ? jsStr(cust.raw['customerName']) : 'Customer');
  try {
    await CrmRecordsRepository.of(context).setCustomerActive(cust.id, true);
    if (context.mounted) showSnack(context, 'Customer "$name" reactivated to Active successfully!');
    await onDone();
  } catch (e) {
    if (context.mounted) {
      showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to reactivate customer.');
    }
  }
}

/// Delete with the web's guard: a customer with an outstanding balance
/// cannot be deleted; otherwise it moves to Deleted History.
Future<void> deleteCustomerFlow(
  BuildContext context,
  CustomerRecord cust, {
  num? outstanding,
  required Future<void> Function() onDone,
}) async {
  if (!CustomerPerms(context, listen: false).delete) {
    showSnack(context, 'You do not have permission to delete customers.');
    return;
  }
  final name = jsStr(cust.raw['name']);
  final due = outstanding ?? cust.balanceAmount;
  if (due > 0) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('This customer cannot be deleted'),
        content: Text(
          '"$name" has an outstanding amount of ${rupees(due)}. Clear the outstanding balance before deleting this customer.',
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
    return;
  }
  final ok = await confirmAction(
    context,
    title: 'Delete Customer',
    message: 'Are you sure you want to delete "$name"?',
    confirmLabel: 'Delete',
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  try {
    await CrmRecordsRepository.of(context).deleteCustomer(cust.id);
    if (context.mounted) showSnack(context, 'Customer "$name" deleted. You can restore it from Deleted History.');
    await onDone();
  } catch (e) {
    if (context.mounted) showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to delete customer.');
  }
}

// ─── Order Products (the web's "View Products" modal) ────────────────────────

Future<void> showCustomerProductsSheet(BuildContext context, CustomerRecord customer, CustomerAccount account) =>
    showPanelSheet<void>(
      context,
      title: 'Order Products',
      builder: (_) => _CustomerProducts(customer: customer, account: account),
    );

class _CustomerProducts extends StatefulWidget {
  const _CustomerProducts({required this.customer, required this.account});
  final CustomerRecord customer;
  final CustomerAccount account;

  @override
  State<_CustomerProducts> createState() => _CustomerProductsState();
}

class _CustomerProductsState extends State<_CustomerProducts> {
  static const _pageSize = 5;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cust = widget.customer;
    final a = widget.account;
    final items = a.items;
    final pages = (items.length / _pageSize).ceil();
    final start = items.length > _pageSize ? _page * _pageSize : 0;
    final shown = items.length > _pageSize ? items.skip(start).take(_pageSize).toList() : items;
    final name = jsStr(cust.raw['name']);
    final code = jsStr(cust.raw['customerId']);
    final mobile = jsStr(cust.raw['mobile']);
    final location = jsStr(cust.raw['location']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$name${code.isEmpty ? '' : ' ($code)'}',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: c.bgSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (mobile.isNotEmpty) _chip(c, RpcIcons.call, mobile, c.success),
              if (location.isNotEmpty) _chip(c, Icons.location_on_outlined, location, c.action),
              Pill(
                '${items.length} Product${items.length == 1 ? '' : 's'} • '
                '${a.orderCount} Order${a.orderCount == 1 ? '' : 's'}',
                color: c.action,
                dense: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              children: [
                Icon(Icons.inventory_2_outlined, size: 40, color: c.textSubtle),
                const SizedBox(height: 8),
                Text(
                  'No Ordered Products Found',
                  style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'This customer has not placed any material orders yet.',
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                if (a.rfqCount > 0) ...[
                  const SizedBox(height: 8),
                  Pill('${a.rfqCount} RFQ${a.rfqCount > 1 ? 's' : ''} requested', color: c.info),
                ],
              ],
            ),
          )
        else ...[
          for (var i = 0; i < shown.length; i++) _ProductRow(index: start + i + 1, line: shown[i]),
          if (pages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  onPressed: _page == 0 ? null : () => setState(() => _page--),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Text('${_page + 1} / $pages', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                IconButton(
                  onPressed: _page >= pages - 1 ? null : () => setState(() => _page++),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: c.bgSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.borderSubtle),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Total Products: ${items.length}',
                    style: AppFonts.panel(size: 12, color: c.textMuted),
                  ),
                ),
                Text('Total Amount: ', style: AppFonts.panel(size: 13, color: c.textMuted)),
                Text(
                  rupees(a.totalAmount),
                  style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.action),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.action),
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _chip(PanelColors c, IconData icon, String text, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: color),
      const SizedBox(width: 5),
      Text(text, style: AppFonts.panel(size: 12, color: c.textSecondary)),
    ],
  );
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.index, required this.line});
  final int index;
  final CustomerProductLine line;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$index.', style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.name,
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (line.specs.isNotEmpty)
                      Text(line.specs, style: AppFonts.panel(size: 11, color: c.textMuted)),
                  ],
                ),
              ),
              Text(
                rupees(line.amount),
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Pill(line.orderNumber.isEmpty ? '—' : line.orderNumber, color: c.info, dense: true),
              Pill(line.qty.isEmpty ? '1 unit' : line.qty, color: c.action, dense: true),
              Text(
                'Rate ${line.unitPrice > 0 ? rupees(line.unitPrice) : '—'}',
                style: AppFonts.panel(size: 11.5, color: c.textMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
