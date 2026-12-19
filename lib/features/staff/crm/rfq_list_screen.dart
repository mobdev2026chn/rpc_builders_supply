import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'rfq_credit_tabs.dart';
import 'rfq_detail_screen.dart';
import 'rfq_web_logic.dart';

// Customer RFQ list — the live web page `EQe`: status tabs (All / Pending /
// Accepted / Declined / Quotation Invoices / Credit / Settle Credit), KPI
// cards, search + source + date filters, 10 rows a page, newest first.

class RfqListScreen extends StatefulWidget {
  const RfqListScreen({super.key});

  @override
  State<RfqListScreen> createState() => _RfqListScreenState();
}

class _RfqListScreenState extends State<RfqListScreen> {
  final _list = GlobalKey<RecordListState<RfqRecord>>();
  List<OrderRecord>? _orders;
  List<Json> _customers = const [];
  int _pendingCredit = 0;
  int _alerts = 0;

  // GET /rfqs/credit-transactions, behind the Credit and Settle Credit tabs.
  Json? _credit;
  Object? _creditError;
  final _creditFilters = CreditLedgerFilters();

  @override
  void initState() {
    super.initState();
    _loadCredit();
  }

  @override
  void dispose() {
    _creditFilters.dispose();
    super.dispose();
  }

  Future<void> _loadCredit() async {
    try {
      final data = await CrmRecordsRepository.of(
        context,
      ).creditTransactions(customerId: _creditFilters.customerId, search: _creditFilters.searchParam);
      if (mounted) {
        setState(() {
          _credit = data;
          _creditError = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_credit == null) {
        setState(() => _creditError = e);
      } else {
        showCrmError(context, e);
      }
    }
  }

  /// GET /rfqs, with /orders (payment column) and /customers (customer
  /// matching and available credit) as the web loads them.
  Future<List<RfqRecord>> _load() async {
    final repo = CrmRecordsRepository.of(context);
    final perms = staffPermissions(context, listen: false);
    final rfqs = repo.rfqs();
    final orders = perms.hasAccess(ModuleKeys.orders)
        ? repo.orders().then<List<OrderRecord>?>((v) => v, onError: (_) => null)
        : Future<List<OrderRecord>?>.value();
    final customers = perms.hasAccess(ModuleKeys.crm, 'customers')
        ? repo.customers().then((v) => [for (final c in v) c.raw], onError: (_) => const <Json>[])
        : Future.value(const <Json>[]);
    final list = await rfqs;
    _orders = await orders;
    _customers = await customers;
    final rows = rfqWebRows(
      [for (final r in list) r.raw],
      orders: [for (final o in _orders ?? const <OrderRecord>[]) o.raw],
      customers: _customers,
    );
    if (mounted) {
      setState(() {
        _pendingCredit = rows.where((r) => r.raw['creditApprovalStatus'] == 'pending').length;
        _alerts = rows.where((r) => rfqCreditAlert(r.raw)).length;
      });
    }
    return rows;
  }

  Future<void> _reload() async {
    await Future.wait([_loadCredit(), ?_list.currentState?.reload()]);
  }

  Future<void> _open(RfqRecord r) async {
    final changed = await context.push<bool>('/staff/rfqs/${r.id}', extra: r);
    if (changed == true) _reload();
  }

  Future<void> _openCreditRequests() async {
    await context.push('/staff/rfqs/credit-requests');
    _reload();
  }

  /// The web's export rows (it only reports "Exported N records"; here the
  /// .xlsx is saved).
  Future<void> _export() async {
    final rows = _list.currentState?.visible ?? const <RfqRecord>[];
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    await crmExport(
      context,
      fileBase: 'Customer_RFQs',
      sheetName: 'Customer RFQs',
      noun: 'RFQs',
      headers: const [
        'RFQ Number',
        'RFQ Source',
        'Customer/Lead ID',
        'Quotation Type',
        'Customer Name',
        'Phone',
        'Email',
        'Location',
        'Items',
        'Total Value (₹)',
        'Payment Status',
        'Status',
        'Submitted',
      ],
      rows: [
        for (final r in rows)
          [
            str(r.raw, const ['rfqNumber']),
            // The web labels company RFQs "Lead RFQ" in its export too.
            r.computedSource == 'customer' ? 'Customer RFQ' : 'Lead RFQ',
            str(r.raw, const ['customerId', 'leadId'], '—'),
            r.raw['quotationType'] == 'bulk' ? 'Bulk Quotation' : 'Single Quotation',
            str(r.raw, const ['customerName']),
            str(r.raw, const ['phone']),
            str(r.raw, const ['email']),
            str(r.raw, const ['location']),
            [
              for (final i in asJsonList(r.raw['items']))
                '${i['name']} (${i['quantity']} ${str(i, const ['unit'], 'units')})',
            ].join('; '),
            rfqRupees(r.raw['subtotal']).substring(1),
            r.computedPaymentStatus,
            str(r.raw, const ['status'], 'Pending'),
            r.createdAt == null ? '' : DateFormat('dd-MMM-yyyy HH:mm').format(r.createdAt!.toLocal()),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = RfqPerms(context);
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'customer-rfq',
      title: 'Customer RFQ',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Customer RFQ')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            if (perms.superAdmin)
              IconButton(
                tooltip: 'Credit Requests',
                onPressed: _openCreditRequests,
                icon: Badge(
                  isLabelVisible: _pendingCredit > 0,
                  label: Text('$_pendingCredit'),
                  backgroundColor: c.action,
                  child: const Icon(Icons.credit_score_outlined),
                ),
              ),
            IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        floatingActionButton: perms.create
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () async {
                  await context.push<bool>('/staff/rfqs/new');
                  _reload();
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Create RFQ'),
              )
            : null,
        body: Column(
          children: [
            CrmActionBar([
              if (perms.superAdmin || perms.delete)
                CrmAction(
                  'Deleted History',
                  Icons.history_rounded,
                  () => showDeletedHistory(
                    context,
                    entityType: 'rfq',
                    title: 'Deleted RFQs History',
                    onRestored: _reload,
                  ),
                ),
              if (perms.export) CrmAction('Export', Icons.download_rounded, _export),
              if (perms.superAdmin)
                CrmAction(
                  _pendingCredit > 0 ? 'Credit Requests ($_pendingCredit)' : 'Credit Requests',
                  Icons.verified_user_outlined,
                  _openCreditRequests,
                  color: _pendingCredit > 0 ? c.action : null,
                ),
            ]),
            Expanded(
              child: RecordList<RfqRecord>(
                key: _list,
                load: _load,
                noun: 'RFQ',
                pageSize: 10,
                searchHint: 'Search by customer, phone, RFQ number, location...',
                emptyIcon: Icons.description_outlined,
                emptyTitle: 'No RFQ submissions found',
                searchText: (r) => [
                  for (final k in const [
                    'customerName',
                    'phone',
                    'rfqNumber',
                    'location',
                    'customerId',
                    'leadId',
                    'vendorName',
                    'assignedVendorName',
                  ])
                    str(r.raw, [k]),
                ].join('\n'),
                dateOf: (r) => r.rfqDate,
                chipCounts: true,
                allChipCount: (all) => all.length,
                filters: [
                  RecordFilter(
                    options: const ['Pending', 'Accepted', 'Declined', 'Quotation Invoices'],
                    test: (r, f) => rfqInTab(r.raw, switch (f) {
                      'Pending' => 'PENDING',
                      'Accepted' => 'ACCEPTED',
                      'Declined' => 'DECLINED',
                      _ => 'INVOICE',
                    }),
                  ),
                  RecordFilter(
                    label: 'Source',
                    allLabel: 'All Sources',
                    options: const ['customer', 'lead', 'company'],
                    labelOf: (s) {
                      final all = _list.currentState?.items ?? const <RfqRecord>[];
                      return '${rfqSourceLabel(s)} (${all.where((r) => r.computedSource == s).length})';
                    },
                    test: (r, f) => r.computedSource == f,
                  ),
                ],
                columns: [
                  RecordColumn('RFQ Ref', (r) => str(r.raw, const ['rfqNumber']), width: 120),
                  RecordColumn('Customer / Company', (r) => str(r.raw, const ['customerName']), width: 160),
                  RecordColumn(
                    'Available Credit',
                    (r) => r.listAvailableCredit == null ? '—' : rfqRupees(r.listAvailableCredit),
                    width: 120,
                    numeric: true,
                  ),
                  RecordColumn('Location', (r) => str(r.raw, const ['location'], 'Tamil Nadu'), width: 110),
                  RecordColumn('Items', (r) => r.items.isEmpty ? '—' : '${r.items.length}', width: 70),
                  RecordColumn('Vendor', (r) {
                    final v = rfqVendorLabel(r.raw);
                    return v.isEmpty ? '—' : '🚚 $v';
                  }, width: 130),
                  RecordColumn('Total', (r) => rfqRupees(r.webTotal), width: 110, numeric: true),
                  RecordColumn('Payment', (r) => r.computedPaymentStatus, width: 120),
                  RecordColumn('Status', (r) => str(r.raw, const ['status'], 'Pending'), width: 110),
                ],
                onRowTap: _open,
                header: (context, all, visible) => _RfqKpis(rows: _list.currentState?.baseVisible ?? all),
                itemBuilder: (context, r, reload) => _RfqCard(
                  rfq: r,
                  customers: _customers,
                  orders: _orders,
                  onOpen: () => _open(r),
                  onChanged: _reload,
                ),
                tabs: [
                  RecordTab(
                    id: 'credit',
                    label: creditTabLabel(_credit, alerts: _alerts),
                    builder: (context, header) => RfqCreditLedger(
                      data: _credit,
                      error: _creditError,
                      filters: _creditFilters,
                      header: header,
                      onRefresh: _reload,
                      onQuery: _loadCredit,
                      orders: _orders,
                    ),
                  ),
                  RecordTab(
                    id: 'settle',
                    label: settleTabLabel(_credit),
                    builder: (context, header) =>
                        RfqSettleCredit(data: _credit, error: _creditError, header: header, onRefresh: _reload),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// KPI cards over the rows left by search, source and date (EQe `nn`).
class _RfqKpis extends StatelessWidget {
  const _RfqKpis({required this.rows});
  final List<RfqRecord> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = RfqWebStats([for (final r in rows) r.raw]);
    return KpiGrid(
      tiles: [
        CrmKpi(
          label: 'Total RFQs',
          value: Fmt.number(s.total),
          caption: '${s.customerCount} Customer • ${s.leadCount} Lead',
          icon: Icons.description_outlined,
          color: c.primary,
        ),
        CrmKpi(
          label: 'Pending',
          value: Fmt.number(s.pending),
          caption: 'Needs action',
          icon: Icons.schedule_rounded,
          color: c.warning,
        ),
        CrmKpi(
          label: 'Accepted',
          value: Fmt.number(s.accepted),
          caption: 'Converted',
          icon: Icons.check_circle_outline_rounded,
          color: c.success,
        ),
        CrmKpi(
          label: 'Declined',
          value: Fmt.number(s.rejected),
          caption: 'Restorable',
          icon: Icons.cancel_outlined,
          color: c.action,
        ),
        CrmKpi(
          label: 'Total Value',
          value: rfqRupees(s.totalValue),
          icon: Icons.currency_rupee_rounded,
          color: const Color(0xFF9333EA),
        ),
      ],
    );
  }
}

/// One RFQ (the web's mobile card, with the table's Available Credit and
/// GST line).
class _RfqCard extends StatelessWidget {
  const _RfqCard({
    required this.rfq,
    required this.customers,
    required this.orders,
    required this.onOpen,
    required this.onChanged,
  });
  final RfqRecord rfq;
  final List<Json> customers;
  final List<OrderRecord>? orders;
  final VoidCallback onOpen;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = rfq;
    final raw = r.raw;
    final vendor = rfqVendorLabel(raw);
    final gst = num.tryParse('${raw['totalGst'] ?? ''}') ?? 0;
    final payment = r.computedPaymentStatus;
    final credit = r.listAvailableCredit;
    final phone = str(raw, const ['phone']);
    final email = str(raw, const ['email']);
    final address = str(raw, const ['deliveryAddress']);
    final invoice = r.invoiceNumber;
    final status = str(raw, const ['status'], 'Pending');
    final alert = rfqCreditBadge(raw);
    final approval = str(raw, const ['creditApprovalStatus']);
    final orderId = str(raw, const ['orderId']);
    Future<void> after(bool ok) async {
      if (ok) await onChanged();
    }

    return PanelCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                      str(raw, const ['rfqNumber'], 'RFQ'),
                      style: AppFonts.mono(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    Pill(rfqSourceLabel(r.computedSource), color: rfqSourceColor(context, r.computedSource), dense: true),
                    Pill(raw['quotationType'] == 'bulk' ? 'Bulk' : 'Single', color: c.textMuted, dense: true),
                    if (invoice.isNotEmpty)
                      InkWell(
                        onTap: () => showRfqInvoice(context, r, onGenerated: onChanged),
                        child: Pill(invoice, color: c.info, dense: true),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  str(raw, const ['customerName'], 'Unnamed customer'),
                  style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                if (phone.isNotEmpty || email.isNotEmpty)
                  Text(
                    [phone, email].where((s) => s.isNotEmpty).join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12, color: c.textMuted),
                  ),
                Text(
                  [str(raw, const ['location'], 'Tamil Nadu'), if (address.isNotEmpty) address].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textSubtle),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    InkWell(
                      onTap: r.items.isEmpty ? null : () => showRfqItemsSheet(context, r),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.visibility_outlined, size: 14, color: r.items.isEmpty ? c.textSubtle : c.info),
                            const SizedBox(width: 4),
                            Text(
                              '${r.items.length} items',
                              style: AppFonts.panel(
                                size: 12,
                                weight: FontWeight.w600,
                                color: r.items.isEmpty ? c.textMuted : c.info,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (vendor.isNotEmpty)
                      Flexible(
                        child: Text(
                          '🚚 $vendor',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rfqRupees(r.webTotal),
                            style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: c.success),
                          ),
                          if (gst > 0)
                            Text('+ GST ${rfqRupees(gst)}', style: AppFonts.panel(size: 11, color: c.textSubtle)),
                          if ((num.tryParse('${raw['negotiatedPrice'] ?? ''}') ?? 0) > 0 &&
                              vendor.isNotEmpty &&
                              !RegExp(r'^\d+ Vendors$').hasMatch(vendor))
                            Text(
                              'Freight: ${rfqRupees(raw['negotiatedPrice'])}',
                              style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: c.success),
                            ),
                        ],
                      ),
                    ),
                    if (credit != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('Available Credit', style: AppFonts.panel(size: 10.5, color: c.textSubtle)),
                          Text(
                            rfqRupees(credit),
                            style: AppFonts.panel(
                              size: 12.5,
                              weight: FontWeight.w700,
                              color: credit > 0 ? c.success : c.danger,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(status, color: rfqStatusColor(context, status), dense: true),
                    Pill(payment, color: rfqPaymentColor(context, payment), dense: true),
                    if (approval == 'pending') Pill('⏳ Credit Pending', color: c.warning, dense: true),
                    if (approval == 'approved') Pill('✅ Credit Approved', color: c.success, dense: true),
                    if (approval == 'declined') Pill('❌ Credit Declined', color: c.danger, dense: true),
                    if (alert == 'Exceeded') Pill('Credit exceeded', color: c.danger, dense: true),
                    if (alert == 'Alert') Pill('Credit alert', color: c.action, dense: true),
                  ],
                ),
                if (orderId.isNotEmpty && status.toLowerCase() != 'pending')
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 30),
                        foregroundColor: c.success,
                      ),
                      onPressed: staffPermissions(context).hasAccess(ModuleKeys.orders)
                          ? () => context.push('/staff/orders')
                          : null,
                      child: Text('$orderId →'),
                    ),
                  ),
                if (r.createdAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Submitted ${Fmt.date(r.createdAt)}',
                      style: AppFonts.panel(size: 11, color: c.textSubtle),
                    ),
                  ),
              ],
            ),
          ),
          rfqActionsMenu(context, r, customers: customers, orders: orders, onOpen: onOpen, after: after),
        ],
      ),
    );
  }
}
