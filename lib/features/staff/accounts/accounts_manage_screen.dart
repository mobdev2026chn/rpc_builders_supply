import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../hr/hr_widgets.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'accounts_models.dart';
import 'accounts_repository.dart';
import 'accounts_widgets.dart';
import 'payment_approvals_tab.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Accounts Management (live web: r2e at /admin/erp/accounts/manage/:tab)
// Tabs: Purchase · Sales · Expense · Payments · Payment Approvals. The header
// has Export (Excel / CSV), Refresh and the active tab's create button.
// ═══════════════════════════════════════════════════════════════════════════

const _kpiBlue = Color(0xFF2563EB);
const _kpiGreen = Color(0xFF16A34A);
const _kpiOrange = Color(0xFFEA580C);
const _kpiPurple = Color(0xFF7C3AED);
const _kpiRed = Color(0xFFDC2626);

/// One GET /orders (plus GET /vendors for purchase vendor names) shared by
/// the Purchase, Sales and Payments tabs — the web's RTK Query cache: a
/// refetch from any tab refreshes all three.
class AccountsOrdersStore extends ChangeNotifier {
  AccountsOrdersStore(this._repo);
  final AccountsRepository _repo;

  List<AccountOrder>? orders;
  Map<String, String> vendors = const {};
  Object? error;
  bool loading = false;
  bool _vendorsLoaded = false;
  bool _disposed = false;
  Future<void>? _inflight;

  /// Loads once; later calls reuse the cached orders.
  Future<void> ensureLoaded() => orders != null ? Future.value() : (_inflight ?? refetch());

  /// Re-reads the orders. Failures are kept in [error], never thrown.
  Future<void> refetch() => _inflight ??= _fetch().whenComplete(() => _inflight = null);

  Future<void> _fetch() async {
    // Tabs call this from initState: never notify while the tree is building.
    await Future<void>.value();
    loading = true;
    _notify();
    try {
      final list = await _repo.orders();
      if (!_vendorsLoaded) {
        vendors = await _repo.vendorNames();
        _vendorsLoaded = true;
      }
      orders = list;
      error = null;
    } catch (e) {
      error = e;
    } finally {
      loading = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class AccountsManageScreen extends StatefulWidget {
  const AccountsManageScreen({super.key, this.initialTab, this.ledger});

  /// `purchase` | `sales` | `expense` (or `expenses`) | `payments` | `approvals`.
  final String? initialTab;

  /// The page-state ledger; a fresh one (Expense tab seeded like the web)
  /// when null. Tests pass their own.
  final AccountsLocalLedger? ledger;

  @override
  State<AccountsManageScreen> createState() => _AccountsManageScreenState();
}

class _AccountsManageScreenState extends State<AccountsManageScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: accountsTabs.length,
    vsync: this,
    initialIndex: accountsTabs.indexOf(normalizeAccountsTab(widget.initialTab)),
  )..addListener(() => setState(() {}));
  late final AccountsLocalLedger _ledger = widget.ledger ?? AccountsLocalLedger();
  late final AccountsOrdersStore _store = AccountsOrdersStore(AccountsRepository.of(context));
  final _tabKeys = [for (final t in accountsTabs) GlobalKey(debugLabel: 'accounts-$t')];
  int _pending = 0;

  @override
  void initState() {
    super.initState();
    _loadPendingCount();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _store.dispose();
    if (widget.ledger == null) _ledger.dispose();
    super.dispose();
  }

  /// The tab badge: GET /orders/payment-approvals?status=pending → length.
  Future<void> _loadPendingCount() async {
    try {
      final list = await AccountsRepository.of(context).paymentApprovals('pending');
      if (mounted) setState(() => _pending = list.length);
    } catch (_) {
      // The badge is optional; the Payment Approvals tab shows its own errors.
    }
  }

  AccountsTabActions? get _active => _tabKeys[_tabs.index].currentState as AccountsTabActions?;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tab = accountsTabs[_tabs.index];
    // r2e shows the create button for every tab but approvals, without a
    // permission check (the entries are page state only).
    final (String fabLabel, VoidCallback? fabAction) = switch (tab) {
      'purchase' => ('New Purchase Entry', () => editPurchase(context, _ledger)),
      'sales' => ('New Invoice', () => newSalesInvoice(context)),
      'expense' => ('Add Expense', () => editExpense(context, _ledger)),
      'payments' => ('Add Ledger Entry', () => editLedgerEntry(context, _ledger)),
      _ => ('', null),
    };

    return RequireAccess(
      module: ModuleKeys.accounts,
      submodule: AccountsKeys.manage,
      title: 'Accounts Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Accounts Management')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            PopupMenuButton<bool>(
              tooltip: 'Export',
              icon: const Icon(Icons.download_rounded),
              onSelected: (csv) => _active?.export(csv: csv),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: false,
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.table_chart_outlined),
                    title: Text('Export as Excel (.xlsx)'),
                  ),
                ),
                PopupMenuItem(
                  value: true,
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.description_outlined),
                    title: Text('Export as CSV (.csv)'),
                  ),
                ),
              ],
            ),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => _active?.refresh(),
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              const Tab(icon: Icon(Icons.shopping_cart_outlined, size: 20), text: 'Purchase'),
              const Tab(icon: Icon(Icons.receipt_outlined, size: 20), text: 'Sales'),
              const Tab(icon: Icon(Icons.account_balance_wallet_outlined, size: 20), text: 'Expense'),
              const Tab(icon: Icon(Icons.swap_horiz_rounded, size: 20), text: 'Payments'),
              Tab(
                icon: Badge(
                  isLabelVisible: _pending > 0,
                  label: Text('$_pending'),
                  backgroundColor: c.action,
                  child: const Icon(Icons.verified_user_outlined, size: 20),
                ),
                text: 'Payment Approvals',
              ),
            ],
          ),
        ),
        floatingActionButton: fabAction == null
            ? null
            : FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: fabAction,
                icon: const Icon(Icons.add_rounded),
                label: Text(fabLabel),
              ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _PurchaseTab(key: _tabKeys[0], store: _store, ledger: _ledger),
            _SalesTab(key: _tabKeys[1], store: _store),
            _ExpenseTab(key: _tabKeys[2], ledger: _ledger),
            _PaymentsTab(key: _tabKeys[3], store: _store, ledger: _ledger),
            PaymentApprovalsTab(key: _tabKeys[4], onPendingCount: (n) => setState(() => _pending = n)),
          ],
        ),
      ),
    );
  }
}

// ─── Shared bits ───────────────────────────────────────────────────────────────

/// Rows from the orders store: loading / error / data.
Widget _ordersGate(AccountsOrdersStore store, Widget Function() build) {
  if (store.orders == null && store.error != null && !store.loading) {
    return MessageView.error(store.error!, onRetry: store.refetch);
  }
  return build();
}

Future<void> _refetchOrders(BuildContext context, AccountsOrdersStore store, String success) async {
  await store.refetch();
  if (!context.mounted) return;
  if (store.error != null) {
    showErrorSnack(context, store.error!);
  } else {
    showSnack(context, success);
  }
}

String? _amountValidator(String v) => parseAmount(v) == null ? 'Enter a valid amount' : null;

Widget _kpis(List<StatItem> items) => StatGrid(items: items);

// ═══════════════════════════════════════════════════════════════════════════
// Purchase (N0e) — orders with a purchase cost + manual page-state entries
// ═══════════════════════════════════════════════════════════════════════════

Future<void> editPurchase(BuildContext context, AccountsLocalLedger ledger, [PurchaseEntry? initial]) async {
  final saved = await showPanelSheet<PurchaseEntry>(
    context,
    title: initial == null ? 'New Purchase Entry' : 'Edit Purchase Entry (${initial.poNumber})',
    builder: (_) => _PurchaseForm(initial: initial),
  );
  if (saved == null || !context.mounted) return;
  ledger.savePurchase(saved);
  showSnack(context, initial == null ? 'Purchase entry created!' : 'Purchase updated!');
}

class _PurchaseTab extends StatefulWidget {
  const _PurchaseTab({super.key, required this.store, required this.ledger});
  final AccountsOrdersStore store;
  final AccountsLocalLedger ledger;

  @override
  State<_PurchaseTab> createState() => _PurchaseTabState();
}

class _PurchaseTabState extends State<_PurchaseTab> with AutomaticKeepAliveClientMixin implements AccountsTabActions {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.store.ensureLoaded();
  }

  /// D = [...manual, ...derived].
  List<PurchaseEntry> get _rows => [
    ...widget.ledger.purchases,
    ...PurchaseEntry.fromOrders(widget.store.orders ?? const [], widget.store.vendors),
  ];

  @override
  Future<void> refresh() => _refetchOrders(context, widget.store, 'Purchase records refreshed.');

  @override
  Future<void> export({required bool csv}) => exportAccountsRows<PurchaseEntry>(
    context,
    fileBase: 'RPC_Accounts_Purchase',
    csv: csv,
    rows: _rows,
    success: 'Purchase records exported as ${csv ? 'CSV' : 'Excel'}',
    columns: [
      ('PO Number', (r) => r.poNumber),
      ('Vendor', (r) => r.vendor),
      ('Purchase Invoice', (r) => r.purchaseInvoice),
      ('Amount (₹)', (r) => jsNum(r.amount)),
      ('Paid (₹)', (r) => jsNum(r.paid)),
      ('Payment Status', (r) => r.paymentStatus),
    ],
  );

  Future<void> _delete(PurchaseEntry r) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Purchase Record',
      message: 'Delete purchase record "${r.poNumber}" for ${r.vendor}?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!yes || !mounted) return;
    widget.ledger.removePurchase(r.id);
    showSnack(context, 'Purchase record "${r.poNumber}" deleted.');
  }

  List<SheetAction> _actions(PurchaseEntry r, {required bool canUpdate, required bool canDelete}) => [
    if (canUpdate && !r.isDerived)
      SheetAction(Icons.edit_outlined, 'Edit Entry', () => editPurchase(context, widget.ledger, r)),
    if (canDelete)
      r.isDerived
          ? SheetAction(
              Icons.open_in_new_rounded,
              'View Source Order',
              () => showSnack(context, 'This entry is derived from an order. Open the source order to modify it.'),
            )
          : SheetAction(Icons.delete_outline_rounded, 'Delete Entry', () => _delete(r), destructive: true),
  ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = staffPermissions(context);
    final canUpdate = p.canUpdate(ModuleKeys.accounts, AccountsKeys.purchase);
    final canDelete = p.canDelete(ModuleKeys.accounts, AccountsKeys.purchase);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.store, widget.ledger]),
      builder: (context, _) => _ordersGate(widget.store, () {
        final rows = _rows;
        final t = PurchaseTotals(rows);
        return AccountsList<PurchaseEntry>(
          rows: rows,
          loading: widget.store.orders == null,
          onRefresh: refresh,
          noun: 'entry',
          emptyIcon: Icons.shopping_cart_outlined,
          emptyTitle: 'No purchase records found',
          emptyMessage: 'Create a new purchase entry or complete orders with purchase cost.',
          header: _kpis([
            StatItem('Total Purchase Value', rupees(t.total), Icons.shopping_cart_outlined, _kpiBlue, caption: 'Total'),
            StatItem(
              'Paid to Vendors',
              rupees(t.paid),
              Icons.account_balance_wallet_outlined,
              _kpiGreen,
              caption: 'Settled',
            ),
            StatItem(
              'Pending Payables',
              rupees(t.pending),
              Icons.storefront_outlined,
              _kpiOrange,
              caption: 'Outstanding',
            ),
            StatItem('Purchase Entries', '${t.count}', Icons.description_outlined, _kpiPurple, caption: 'Records'),
          ]),
          itemBuilder: (context, r) {
            final actions = _actions(r, canUpdate: canUpdate, canDelete: canDelete);
            return _PurchaseCard(
              entry: r,
              onTap: actions.isEmpty
                  ? null
                  : () => showActionsSheet(context, title: r.poNumber, subtitle: r.vendor, actions: actions),
              onStatus: canUpdate
                  ? (s) {
                      widget.ledger.setPurchaseStatus(r.id, s);
                      showSnack(context, 'Payment status updated to "$s"');
                    }
                  : null,
            );
          },
        );
      }),
    );
  }
}

class _PurchaseCard extends StatelessWidget {
  const _PurchaseCard({required this.entry, this.onTap, this.onStatus});
  final PurchaseEntry entry;
  final VoidCallback? onTap;
  final ValueChanged<String>? onStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = entry;
    return PanelCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AccountsRowIcon(Icons.receipt_long_outlined),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.poNumber, style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: c.textPrimary)),
                    const SizedBox(height: 2),
                    MetaLine(Icons.storefront_outlined, r.vendor),
                  ],
                ),
              ),
              if (onTap == null) const AccountsViewOnly(),
            ],
          ),
          const SizedBox(height: 6),
          MetaLine(Icons.description_outlined, r.purchaseInvoice.isEmpty ? '—' : r.purchaseInvoice),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: AccountsAmountStrip([
                  ('AMOUNT', rupees(r.amount), null),
                  ('PAID', r.paid != 0 ? rupees(r.paid) : '₹0', r.paid > 0 ? c.success : c.textSubtle),
                ]),
              ),
              const SizedBox(width: 10),
              StatusMenuPill(
                value: r.paymentStatus,
                options: purchaseStatuses,
                colorOf: purchaseStatusColor,
                onChanged: onStatus,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PurchaseForm extends StatefulWidget {
  const _PurchaseForm({this.initial});
  final PurchaseEntry? initial;

  @override
  State<_PurchaseForm> createState() => _PurchaseFormState();
}

class _PurchaseFormState extends State<_PurchaseForm> {
  final _form = GlobalKey<FormState>();
  late final _po = TextEditingController(text: widget.initial?.poNumber ?? '');
  late final _vendor = TextEditingController(text: widget.initial?.vendor ?? '');
  late final _invoice = TextEditingController(text: widget.initial?.purchaseInvoice ?? '');
  late final _amount = TextEditingController(text: amountText(widget.initial?.amount));
  late String _status = widget.initial?.paymentStatus ?? 'Pending';

  @override
  void dispose() {
    for (final c in [_po, _vendor, _invoice, _amount]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final i = widget.initial;
    final po = _po.text.trim();
    final now = DateTime.now().millisecondsSinceEpoch.toString();
    Navigator.pop(
      context,
      PurchaseEntry(
        id: i?.id ?? AccountsLocalLedger.newId('manual-po'),
        // u?.poNumber || f.poNumber || `PO-<last 6 digits of Date.now()>`
        poNumber: i?.poNumber ?? (po.isNotEmpty ? po : 'PO-${now.substring(now.length - 6)}'),
        vendor: _vendor.text.trim(),
        purchaseInvoice: _invoice.text.trim(),
        amount: parseAmount(_amount.text) ?? 0,
        paid: i?.paid ?? 0,
        paymentStatus: _status,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTextField(
            controller: _po,
            label: 'PO Number',
            hint: 'Enter PO number',
            enabled: widget.initial == null,
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _vendor,
            label: 'Vendor Name',
            hint: 'Enter vendor name',
            icon: Icons.storefront_outlined,
            required: true,
          ),
          const SizedBox(height: 12),
          PanelTextField(controller: _invoice, label: 'Purchase Invoice Number', hint: 'Enter invoice number'),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _amount,
            label: 'Amount (₹)',
            hint: 'Enter amount',
            required: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            validator: _amountValidator,
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Payment Status',
            value: _status,
            items: purchaseStatuses,
            onChanged: (v) => setState(() => _status = v ?? _status),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: _save,
            child: Text(widget.initial == null ? 'Create Entry' : 'Save Changes'),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Sales (L0e) — invoices derived from non-cancelled orders; Void = cancel order
// ═══════════════════════════════════════════════════════════════════════════

/// "New Invoice": the web form only checks the fields and points to Orders.
Future<void> newSalesInvoice(BuildContext context) async {
  final created = await showPanelSheet<String>(
    context,
    title: 'New Sales Invoice',
    builder: (_) => const _SalesInvoiceForm(),
  );
  if (created == null || !context.mounted) return;
  showSnack(context, 'New sales invoices are created via the Orders module. Please create an order first.');
}

class _SalesTab extends StatefulWidget {
  const _SalesTab({super.key, required this.store});
  final AccountsOrdersStore store;

  @override
  State<_SalesTab> createState() => _SalesTabState();
}

class _SalesTabState extends State<_SalesTab> with AutomaticKeepAliveClientMixin implements AccountsTabActions {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.store.ensureLoaded();
  }

  List<AccountOrder> get _rows => (widget.store.orders ?? const <AccountOrder>[]).where((o) => !o.isCancelled).toList();

  @override
  Future<void> refresh() => _refetchOrders(context, widget.store, 'Sales invoices refreshed.');

  @override
  Future<void> export({required bool csv}) => exportAccountsRows<AccountOrder>(
    context,
    fileBase: 'RPC_Accounts_Sales',
    csv: csv,
    rows: _rows,
    success: 'Sales invoices exported as ${csv ? 'CSV' : 'Excel'}',
    columns: [
      ('Invoice Number', (o) => o.invoiceNumber),
      ('Order Number', (o) => o.orderNumber),
      ('Customer', (o) => o.customer),
      ('Invoice Amount (₹)', (o) => jsNum(o.amount)),
      ('Paid Amount (₹)', (o) => jsNum(o.paid)),
      ('Balance (₹)', (o) => jsNum(o.balance)),
      ('Collection Status', (o) => o.collectionStatus),
    ],
  );

  /// Cancels the source order (PATCH /orders/:id/status {status: Cancelled})
  /// straight away, like L0e (no confirmation there).
  Future<void> _void(AccountOrder o) async {
    await AccountsRepository.of(context).voidOrder(o.id);
    await widget.store.refetch();
  }

  /// The row "Collection Status" select (k in L0e).
  Future<void> _setStatus(AccountOrder o, String status) async {
    try {
      if (status == 'Void') await _void(o);
      if (mounted) showSnack(context, 'Invoice status updated to "$status"');
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to update status.');
    }
  }

  Future<void> _edit(AccountOrder o) async {
    final status = await showPanelSheet<String>(
      context,
      title: 'Edit Sales Invoice (${o.invoiceNumber})',
      builder: (_) => _SalesInvoiceForm(initial: o),
    );
    if (status == null || !mounted) return;
    try {
      if (status == 'Void') await _void(o);
      if (mounted) showSnack(context, 'Invoice status updated!');
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to update invoice.');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = staffPermissions(context);
    final canUpdate = p.canUpdate(ModuleKeys.accounts, AccountsKeys.sales);
    final canDelete = p.canDelete(ModuleKeys.accounts, AccountsKeys.sales);
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) => _ordersGate(widget.store, () {
        final rows = _rows;
        final t = SalesTotals(rows);
        return AccountsList<AccountOrder>(
          rows: rows,
          loading: widget.store.orders == null,
          onRefresh: refresh,
          noun: 'invoice',
          emptyIcon: Icons.receipt_outlined,
          emptyTitle: 'No sales invoices found',
          emptyMessage: 'Sales invoices are generated automatically when orders are placed.',
          header: _kpis([
            StatItem('Total Invoiced', rupees(t.invoiced), Icons.receipt_outlined, _kpiBlue, caption: 'Total'),
            StatItem(
              'Amount Collected',
              rupees(t.collected),
              Icons.check_circle_outline_rounded,
              _kpiGreen,
              caption: 'Received',
            ),
            StatItem(
              'Outstanding Receivables',
              rupees(t.outstanding),
              Icons.schedule_rounded,
              _kpiOrange,
              caption: 'Pending',
            ),
            StatItem(
              'Total Invoices',
              '${t.count}',
              Icons.account_balance_wallet_outlined,
              _kpiPurple,
              caption: 'Records',
            ),
          ]),
          itemBuilder: (context, o) {
            final actions = [
              if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Invoice', () => _edit(o)),
              if (canDelete)
                SheetAction(
                  Icons.delete_outline_rounded,
                  'Delete / Void Invoice',
                  () => showSnack(
                    context,
                    'Sales invoices are derived from orders. Delete or cancel the source order instead.',
                  ),
                  destructive: true,
                ),
            ];
            return SalesInvoiceCard(
              order: o,
              onTap: actions.isEmpty
                  ? null
                  : () => showActionsSheet(context, title: o.invoiceNumber, subtitle: o.customer, actions: actions),
              onStatus: canUpdate ? (s) => _setStatus(o, s) : null,
            );
          },
        );
      }),
    );
  }
}

/// One sales invoice (an order) on the Sales tab: Invoice / order number,
/// Customer, Amount, Paid, Balance and the Collection Status select.
class SalesInvoiceCard extends StatelessWidget {
  const SalesInvoiceCard({super.key, required this.order, this.onTap, this.onStatus});
  final AccountOrder order;
  final VoidCallback? onTap;
  final ValueChanged<String>? onStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order;
    return PanelCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AccountsRowIcon(Icons.receipt_outlined),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.invoiceNumber,
                      style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(o.orderNumber, style: AppFonts.mono(size: 11, color: c.textMuted)),
                  ],
                ),
              ),
              if (onTap == null) const AccountsViewOnly(),
            ],
          ),
          const SizedBox(height: 6),
          MetaLine(Icons.person_outline_rounded, o.customer),
          const SizedBox(height: 10),
          AccountsAmountStrip([
            ('AMOUNT', rupees(o.amount), null),
            ('PAID', o.paid != 0 ? rupees(o.paid) : '₹0', o.paid > 0 ? c.success : c.textSubtle),
            ('BALANCE', rupees(o.balance), o.balance > 0 ? c.action : c.success),
          ]),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Collection Status',
                  style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                ),
              ),
              StatusMenuPill(
                value: o.collectionStatus,
                options: salesStatuses,
                colorOf: salesStatusColor,
                onChanged: onStatus,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// u8 form. Creating returns 'created'; editing returns the chosen
/// Collection Status (every other field is read-only, like the web).
class _SalesInvoiceForm extends StatefulWidget {
  const _SalesInvoiceForm({this.initial});
  final AccountOrder? initial;

  @override
  State<_SalesInvoiceForm> createState() => _SalesInvoiceFormState();
}

class _SalesInvoiceFormState extends State<_SalesInvoiceForm> {
  final _form = GlobalKey<FormState>();
  late final _invoice = TextEditingController(text: widget.initial?.invoiceNumber ?? '');
  late final _order = TextEditingController(text: widget.initial?.orderNumber ?? '');
  late final _customer = TextEditingController(text: widget.initial?.customer ?? '');
  late final _amount = TextEditingController(text: amountText(widget.initial?.amount));
  late String _status = widget.initial?.collectionStatus ?? 'Pending Collection';

  bool get _editing => widget.initial != null;

  @override
  void dispose() {
    for (final c in [_invoice, _order, _customer, _amount]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTextField(
            controller: _invoice,
            label: 'Invoice Number',
            hint: 'Enter invoice number',
            enabled: !_editing,
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _order,
            label: 'Order Number (SO)',
            hint: 'Enter order number',
            enabled: !_editing,
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _customer,
            label: 'Customer Name',
            hint: 'Enter customer name',
            icon: Icons.person_outline_rounded,
            required: true,
            enabled: !_editing,
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _amount,
            label: 'Invoice Amount (₹)',
            hint: 'Enter amount',
            required: true,
            enabled: !_editing,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            validator: _amountValidator,
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Collection Status',
            value: _status,
            items: salesStatuses,
            onChanged: (v) => setState(() => _status = v ?? _status),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: () {
              if (!_editing && !_form.currentState!.validate()) return;
              Navigator.pop(context, _editing ? _status : 'created');
            },
            child: Text(_editing ? 'Save Changes' : 'Create Invoice'),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Expense (q0e) — page state only, starting with the web's six sample rows
// ═══════════════════════════════════════════════════════════════════════════

Future<void> editExpense(BuildContext context, AccountsLocalLedger ledger, [ExpenseEntry? initial]) async {
  final saved = await showPanelSheet<ExpenseEntry>(
    context,
    title: initial == null ? 'Add New Expense' : 'Edit Expense Record',
    builder: (_) => _ExpenseForm(initial: initial),
  );
  if (saved == null || !context.mounted) return;
  ledger.saveExpense(saved);
  showSnack(context, initial == null ? 'New expense recorded successfully!' : 'Expense entry updated successfully!');
}

class _ExpenseTab extends StatefulWidget {
  const _ExpenseTab({super.key, required this.ledger});
  final AccountsLocalLedger ledger;

  @override
  State<_ExpenseTab> createState() => _ExpenseTabState();
}

class _ExpenseTabState extends State<_ExpenseTab> with AutomaticKeepAliveClientMixin implements AccountsTabActions {
  bool _refreshing = false;

  @override
  bool get wantKeepAlive => true;

  /// E in q0e: nothing to fetch, a 400 ms spinner then the toast.
  @override
  Future<void> refresh() async {
    setState(() => _refreshing = true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    setState(() => _refreshing = false);
    showSnack(context, 'Expenses refreshed.');
  }

  @override
  Future<void> export({required bool csv}) => exportAccountsRows<ExpenseEntry>(
    context,
    fileBase: 'RPC_Operating_Expenses',
    csv: csv,
    rows: widget.ledger.expenses,
    success: 'Expenses exported as ${csv ? 'CSV' : 'Excel'}',
    columns: [
      ('Category', (r) => r.category),
      ('Description', (r) => r.description),
      ('Amount (₹)', (r) => jsNum(r.amount)),
      ('Paid Via', (r) => r.paidBy),
      ('Date', (r) => webDate(r.date)),
    ],
  );

  Future<void> _delete(ExpenseEntry r) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Expense Record',
      message: 'Delete expense "${r.description.isEmpty ? r.category : r.description}" (${rupees(r.amount)})?',
      confirmLabel: 'Delete Expense',
      destructive: true,
    );
    if (!yes || !mounted) return;
    widget.ledger.removeExpense(r.id);
    showSnack(context, 'Expense entry deleted successfully.');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final p = staffPermissions(context);
    final canUpdate = p.canUpdate(ModuleKeys.accounts, AccountsKeys.expenses);
    final canDelete = p.canDelete(ModuleKeys.accounts, AccountsKeys.expenses);
    return ListenableBuilder(
      listenable: widget.ledger,
      builder: (context, _) {
        final rows = List.of(widget.ledger.expenses);
        final t = ExpenseTotals(rows);
        return AccountsList<ExpenseEntry>(
          rows: rows,
          loading: _refreshing,
          onRefresh: refresh,
          noun: 'expense',
          emptyIcon: Icons.account_balance_wallet_outlined,
          emptyTitle: 'No expense records found',
          emptyMessage: 'Add your first operating expense to get started.',
          header: _kpis([
            StatItem(
              'Total Expenses',
              rupees(t.total),
              Icons.account_balance_wallet_outlined,
              _kpiPurple,
              caption: 'Total',
            ),
            StatItem('Salaries', rupees(t.salary), Icons.groups_2_outlined, _kpiGreen, caption: 'Payroll'),
            StatItem(
              'Transport & Vehicle',
              rupees(t.transport),
              Icons.local_shipping_outlined,
              _kpiOrange,
              caption: 'Logistics',
            ),
            StatItem('Other Expenses', rupees(t.others), Icons.apps_rounded, _kpiBlue, caption: 'Misc.'),
          ]),
          itemBuilder: (context, r) {
            final color = expenseCategoryColor(r.category);
            final actions = [
              if (canUpdate)
                SheetAction(Icons.edit_outlined, 'Edit Expense', () => editExpense(context, widget.ledger, r)),
              if (canDelete)
                SheetAction(Icons.delete_outline_rounded, 'Delete Expense', () => _delete(r), destructive: true),
            ];
            return PanelCard(
              onTap: actions.isEmpty
                  ? null
                  : () => showActionsSheet(context, title: r.category, subtitle: r.description, actions: actions),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AccountsRowIcon(expenseCategoryIcon(r.category)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Pill(r.category, color: color, dense: true),
                        const SizedBox(height: 4),
                        Text(
                          r.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        MetaLine(Icons.payments_outlined, r.paidBy),
                        const SizedBox(height: 2),
                        MetaLine(Icons.event_outlined, webDate(r.date)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        rupees(r.amount),
                        style: AppFonts.panel(size: 14.5, weight: FontWeight.w800, color: c.textPrimary),
                      ),
                      if (actions.isEmpty) ...[const SizedBox(height: 6), const AccountsViewOnly()],
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm({this.initial});
  final ExpenseEntry? initial;

  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  final _form = GlobalKey<FormState>();
  late String _category = widget.initial?.category ?? 'Office Expenses';
  late String _paidBy = widget.initial?.paidBy ?? 'Bank Transfer';
  late DateTime? _date = widget.initial == null ? DateUtils.dateOnly(DateTime.now()) : widget.initial!.date;
  late final _amount = TextEditingController(text: amountText(widget.initial?.amount));
  late final _description = TextEditingController(text: widget.initial?.description ?? '');

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      ExpenseEntry(
        id: widget.initial?.id ?? AccountsLocalLedger.newId('exp'),
        category: _category,
        description: _description.text.trim(),
        amount: parseAmount(_amount.text) ?? 0,
        paidBy: _paidBy,
        date: _date,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelDropdown<String>(
            label: 'Expense Category',
            value: _category,
            items: expenseCategories,
            onChanged: (v) => setState(() => _category = v ?? _category),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _amount,
            label: 'Amount (₹)',
            hint: 'Enter amount',
            required: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            validator: _amountValidator,
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Payment Method',
            value: _paidBy,
            items: expensePaymentModes,
            onChanged: (v) => setState(() => _paidBy = v ?? _paidBy),
          ),
          const SizedBox(height: 12),
          PanelDateField(label: 'Expense Date', value: _date, onChanged: (d) => setState(() => _date = d)),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _description,
            label: 'Description / Voucher Notes',
            hint: 'Detailed description of what this expense was incurred for...',
            required: true,
            maxLines: 3,
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: _save,
            child: Text(widget.initial == null ? 'Record Expense' : 'Save Changes'),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Payments (e2e) — receivables / payables from orders + manual entries
// ═══════════════════════════════════════════════════════════════════════════

/// Add (or, for manual rows, edit) a ledger entry. Derived rows open the same
/// form read-only in effect: saving them only shows the web's warning.
Future<void> editLedgerEntry(BuildContext context, AccountsLocalLedger ledger, [LedgerEntry? initial]) async {
  final saved = await showPanelSheet<LedgerEntry>(
    context,
    title: initial == null ? 'New Receivable / Payable Entry' : 'Edit Ledger Entry (${initial.party})',
    builder: (_) => _LedgerForm(initial: initial),
  );
  if (saved == null || !context.mounted) return;
  if (initial != null && initial.isDerived) {
    showSnack(context, 'Derived ledger entries cannot be edited directly. Modify the source order instead.');
    return;
  }
  ledger.saveLedger(saved);
  showSnack(
    context,
    initial == null ? 'New ledger entry recorded successfully!' : 'Ledger entry updated successfully!',
  );
}

class _PaymentsTab extends StatefulWidget {
  const _PaymentsTab({super.key, required this.store, required this.ledger});
  final AccountsOrdersStore store;
  final AccountsLocalLedger ledger;

  @override
  State<_PaymentsTab> createState() => _PaymentsTabState();
}

class _PaymentsTabState extends State<_PaymentsTab> with AutomaticKeepAliveClientMixin implements AccountsTabActions {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.store.ensureLoaded();
  }

  /// T = [...manual, ...derived].
  List<LedgerEntry> get _rows => [...widget.ledger.ledger, ...LedgerEntry.fromOrders(widget.store.orders ?? const [])];

  @override
  Future<void> refresh() => _refetchOrders(context, widget.store, 'Ledger refreshed.');

  @override
  Future<void> export({required bool csv}) => exportAccountsRows<LedgerEntry>(
    context,
    fileBase: 'RPC_Receivables_Payables',
    csv: csv,
    rows: _rows,
    success: 'Ledger exported as ${csv ? 'CSV' : 'Excel'}',
    columns: [
      ('Party', (r) => r.party),
      ('Type', (r) => r.type),
      ('Amount (₹)', (r) => jsNum(r.amount)),
      ('Due Date', (r) => webDate(r.dueDate)),
      ('Status', (r) => r.status),
    ],
  );

  Future<void> _delete(LedgerEntry r) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Ledger Entry',
      message: 'Delete ledger entry for "${r.party}" (${rupees(r.amount)})?',
      confirmLabel: 'Delete Entry',
      destructive: true,
    );
    if (!yes || !mounted) return;
    widget.ledger.removeLedger(r.id);
    showSnack(context, 'Ledger entry for "${r.party}" deleted successfully.');
  }

  List<SheetAction> _actions(LedgerEntry r, {required bool canUpdate, required bool canDelete}) => [
    if (canUpdate)
      SheetAction(
        r.isDerived ? Icons.visibility_outlined : Icons.edit_outlined,
        r.isDerived ? 'View Ledger Entry' : 'Edit Entry',
        () => editLedgerEntry(context, widget.ledger, r),
      ),
    if (canDelete)
      r.isDerived
          ? SheetAction(
              Icons.open_in_new_rounded,
              'View Source Order',
              () => showSnack(context, 'This entry is derived from an order. Open the source order to modify it.'),
            )
          : SheetAction(Icons.delete_outline_rounded, 'Delete Entry', () => _delete(r), destructive: true),
  ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final p = staffPermissions(context);
    final canUpdate = p.canUpdate(ModuleKeys.accounts, AccountsKeys.payments);
    final canDelete = p.canDelete(ModuleKeys.accounts, AccountsKeys.payments);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.store, widget.ledger]),
      builder: (context, _) => _ordersGate(widget.store, () {
        final rows = _rows;
        final t = LedgerTotals(rows);
        final net = t.net;
        return AccountsList<LedgerEntry>(
          rows: rows,
          loading: widget.store.orders == null,
          onRefresh: refresh,
          noun: 'entry',
          emptyIcon: Icons.account_balance_outlined,
          emptyTitle: 'No ledger entries found',
          emptyMessage: 'Add a manual entry or complete orders to auto-generate receivables/payables.',
          header: _kpis([
            StatItem('Total Receivable', rupees(t.receivable), Icons.south_west_rounded, _kpiGreen, caption: 'Inflow'),
            StatItem('Total Payable', rupees(t.payable), Icons.north_east_rounded, _kpiOrange, caption: 'Outflow'),
            StatItem(
              'Net Position',
              '${net >= 0 ? '+' : '−'}${rupees(net.abs())}',
              Icons.account_balance_outlined,
              net >= 0 ? _kpiBlue : _kpiRed,
              caption: net >= 0 ? 'Surplus' : 'Deficit',
            ),
            StatItem(
              'Overdue Entries',
              '${t.overdue}',
              Icons.account_balance_wallet_outlined,
              _kpiPurple,
              caption: 'Action Needed',
            ),
          ]),
          itemBuilder: (context, r) {
            final actions = _actions(r, canUpdate: canUpdate, canDelete: canDelete);
            final receivable = r.type == 'Receivable';
            final tone = ledgerTypeColor(r.type);
            return PanelCard(
              onTap: actions.isEmpty
                  ? null
                  : () => showActionsSheet(context, title: r.party, subtitle: r.type, actions: actions),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AccountsRowIcon(receivable ? Icons.south_west_rounded : Icons.north_east_rounded, color: tone),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.party,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                            ),
                            Text(
                              r.isDerived ? 'From Order' : 'Manual Entry',
                              style: AppFonts.panel(size: 11, color: c.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${receivable ? '+' : '−'}${rupees(r.amount)}',
                        style: AppFonts.panel(size: 14.5, weight: FontWeight.w800, color: tone),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Pill(r.type, color: tone, dense: true),
                      const SizedBox(width: 8),
                      Expanded(child: MetaLine(Icons.event_outlined, webDate(r.dueDate))),
                      StatusMenuPill(
                        value: r.status,
                        options: ledgerStatuses,
                        colorOf: ledgerStatusColor,
                        onChanged: canUpdate
                            ? (s) {
                                widget.ledger.setLedgerStatus(r.id, s);
                                showSnack(context, 'Status updated to "$s"');
                              }
                            : null,
                      ),
                    ],
                  ),
                  if (actions.isEmpty) ...[const SizedBox(height: 6), const AccountsViewOnly()],
                ],
              ),
            );
          },
        );
      }),
    );
  }
}

class _LedgerForm extends StatefulWidget {
  const _LedgerForm({this.initial});
  final LedgerEntry? initial;

  @override
  State<_LedgerForm> createState() => _LedgerFormState();
}

class _LedgerFormState extends State<_LedgerForm> {
  final _form = GlobalKey<FormState>();
  late final _party = TextEditingController(text: widget.initial?.party ?? '');
  late final _amount = TextEditingController(text: amountText(widget.initial?.amount));
  late String _type = widget.initial?.type ?? 'Receivable';
  late DateTime? _due = widget.initial == null
      ? DateUtils.dateOnly(DateTime.now().add(const Duration(days: 7)))
      : widget.initial!.dueDate;
  late String _status = widget.initial?.status ?? 'Open';

  @override
  void dispose() {
    _party.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final i = widget.initial;
    Navigator.pop(
      context,
      LedgerEntry(
        id: i?.id ?? AccountsLocalLedger.newId('manual'),
        party: _party.text.trim(),
        type: _type,
        amount: parseAmount(_amount.text) ?? 0,
        dueDate: _due,
        status: _status,
        orderId: i?.orderId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTextField(
            controller: _party,
            label: 'Party Name / Company',
            hint: 'Enter party name',
            icon: Icons.person_outline_rounded,
            required: true,
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Entry Type',
            value: _type,
            items: ledgerTypes,
            onChanged: (v) => setState(() => _type = v ?? _type),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _amount,
            label: 'Amount (₹)',
            hint: 'Enter amount',
            required: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            validator: _amountValidator,
          ),
          const SizedBox(height: 12),
          PanelDateField(label: 'Due Date', value: _due, onChanged: (d) => setState(() => _due = d)),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Status',
            value: _status,
            items: ledgerStatuses,
            onChanged: (v) => setState(() => _status = v ?? _status),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: _save,
            child: Text(widget.initial == null ? 'Record Entry' : 'Save Changes'),
          ),
        ],
      ),
    );
  }
}
