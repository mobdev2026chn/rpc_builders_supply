import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../permissions.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'rfq_form_logic.dart';
import 'rfq_sheets.dart';
import 'rfq_web_logic.dart';

export 'rfq_credit_requests.dart';
export 'rfq_move_to_order.dart';
export 'rfq_sheets.dart';

// Customer RFQ details and actions — the live web's RFQ details modal `R0`
// and the list row menu of `EQe`. Move to Order / Credit Limit live in
// rfq_move_to_order.dart, the sheets (items, invoice, credit review) in
// rfq_sheets.dart and Credit Requests in rfq_credit_requests.dart.

class RfqPerms {
  RfqPerms(BuildContext context, {bool listen = true}) : p = staffPermissions(context, listen: listen);
  final Permissions p;

  /// EQe: super admin, or create on Customer RFQ (or its rfq-list /
  /// rfq-create-edit page).
  bool get create =>
      p.isSuperAdmin ||
      p.canCreate(ModuleKeys.crm, 'customer-rfq') ||
      p.canCreate(ModuleKeys.crm, 'customer-rfq', 'rfq-list') ||
      p.canCreate(ModuleKeys.crm, 'customer-rfq', 'rfq-create-edit');
  bool get update => p.canUpdate(ModuleKeys.crm, 'customer-rfq');
  bool get delete => p.canDelete(ModuleKeys.crm, 'customer-rfq');
  bool get superAdmin => p.isSuperAdmin;

  /// EQe: super admin, or export on Customer RFQ (or its rfq-list page).
  bool get export =>
      p.isSuperAdmin ||
      p.hasPermission(ModuleKeys.crm, submodule: 'customer-rfq', action: 'export') ||
      p.hasPermission(ModuleKeys.crm, submodule: 'customer-rfq', page: 'rfq-list', action: 'export');
}

String rfqSourceLabel(String s) => switch (s) {
  'company' => 'Company',
  'customer' => 'Customer',
  _ => 'Lead',
};

Color rfqSourceColor(BuildContext context, String s) => switch (s) {
  'company' => const Color(0xFF9333EA),
  'customer' => context.panel.info,
  _ => context.panel.action,
};

/// The status badge colour (web `crm-rfq-badge--…`).
Color rfqStatusColor(BuildContext context, String status) => switch (status.toLowerCase()) {
  'accepted' => context.panel.success,
  'declined' || 'rejected' => context.panel.action,
  'partially converted' => const Color(0xFF9333EA),
  _ => context.panel.warning,
};

/// The payment badge colour of the list (computed payment status).
Color rfqPaymentColor(BuildContext context, String payment) {
  final c = context.panel;
  final p = payment.toLowerCase();
  if (p == 'credit insufficient') return c.action;
  if (p == 'credit exceeded' || p == 'credit declined') return c.danger;
  if (p.contains('waiting')) return c.warning;
  if (p.contains('part')) return c.action;
  if (p.contains('paid')) return c.success;
  return c.warning;
}

/// Status pill plus the credit badges of the web's Status column.
class RfqStatusBadges extends StatelessWidget {
  const RfqStatusBadges({super.key, required this.rfq, this.dense = true});
  final RfqRecord rfq;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final status = str(rfq.raw, const ['status'], 'Pending');
    final credit = str(rfq.raw, const ['creditApprovalStatus']);
    final alert = str(rfq.raw, const ['creditAlertStatus']);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        Pill(status, color: rfqStatusColor(context, status), dense: dense),
        if (credit == 'pending') Pill('⏳ Pending Approval', color: c.warning, dense: dense),
        if (credit == 'approved') Pill('✅ Credit Approved', color: c.success, dense: dense),
        if (credit == 'declined') Pill('❌ Credit Declined', color: c.danger, dense: dense),
        if (alert == 'Exceeded') Pill('⚠️ Exceeded', color: c.danger, dense: dense),
        if (alert == 'Alert') Pill('🔔 Alert', color: c.warning, dense: dense),
      ],
    );
  }
}

// ─── Actions shared by the list and the detail page ──────────────────────────

String _number(RfqRecord r) => str(r.raw, const ['rfqNumber']);

/// PATCH /rfqs/:id/status → Declined.
Future<bool> rfqDecline(BuildContext context, RfqRecord rfq) async {
  final ok = await confirmAction(
    context,
    title: 'Decline this RFQ?',
    message: 'Decline this quotation request? It will move to the Declined tab and can be restored later.',
    confirmLabel: 'Decline',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return crmRun(
    context,
    () => CrmRecordsRepository.of(context).updateRfqStatus(rfq.id, 'Declined'),
    success: 'RFQ ${_number(rfq)} has been declined.',
  );
}

/// PATCH /rfqs/:id/status → Pending.
Future<bool> rfqRestore(BuildContext context, RfqRecord rfq) async {
  final ok = await confirmAction(
    context,
    title: 'Restore this RFQ to Pending?',
    message: 'Restore RFQ #${_number(rfq)} to Pending so it can be accepted or reviewed?',
    confirmLabel: 'Yes, Restore',
  );
  if (!ok || !context.mounted) return false;
  return crmRun(
    context,
    () => CrmRecordsRepository.of(context).updateRfqStatus(rfq.id, 'Pending'),
    success: 'RFQ ${_number(rfq)} restored to Pending!',
  );
}

/// DELETE /rfqs/:id ([fromDetail]: the details modal's wording).
Future<bool> rfqDelete(BuildContext context, RfqRecord rfq, {bool fromDetail = false}) async {
  final name = _number(rfq).isEmpty ? 'this record' : _number(rfq);
  final ok = await confirmAction(
    context,
    title: fromDetail ? 'Delete this RFQ record?' : 'Delete RFQ record?',
    message: fromDetail ? 'Delete $name permanently?' : 'Permanently delete $name?',
    confirmLabel: fromDetail ? 'Yes, Delete' : 'Delete',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return crmRun(
    context,
    () => CrmRecordsRepository.of(context).deleteRfq(rfq.id),
    success: 'RFQ ${_number(rfq).isEmpty ? 'record' : _number(rfq)} deleted successfully.',
  );
}

/// Opens Move to Order on its Payment tab or ([tab] 'credit') its Credit
/// Limit tab; true when something changed.
Future<bool> rfqOpenMoveToOrder(BuildContext context, RfqRecord rfq, {String tab = 'payment'}) async {
  final res = await context.push<bool>(
    '/staff/rfqs/${rfq.id}/move-to-order${tab == 'credit' ? '?tab=credit' : ''}',
    extra: rfq,
  );
  return res == true;
}

/// Opens Edit RFQ (`CustomerRFQ.jsx` `Edit RFQ`); true when saved.
Future<bool> rfqOpenEdit(BuildContext context, RfqRecord rfq) async {
  final res = await context.push<bool>('/staff/rfqs/${rfq.id}/edit', extra: rfq);
  return res == true;
}

/// The row menu of the web list (`CustomerRFQ.jsx`): View Details; while not
/// moved to order and with update — Edit RFQ; while pending and with update —
/// Review Credit Limit Request (super admin, request waiting), Move to Order,
/// Decline RFQ; Credit Limit (update); Restore to Pending (declined, update);
/// View / Generate Quotation Invoice; divider + Delete RFQ.
Widget rfqActionsMenu(
  BuildContext context,
  RfqRecord r, {
  List<Json>? customers,
  List<OrderRecord>? orders,
  required VoidCallback onOpen,
  required Future<void> Function(bool changed) after,
}) {
  final perms = RfqPerms(context);
  final status = str(r.raw, const ['status'], 'Pending').toLowerCase();
  final pending = status == 'pending';
  final declined = status == 'declined' || status == 'rejected';
  final movedToOrder = rfqIsMovedToOrder(r.raw);
  final waiting = r.raw['creditApprovalStatus'] == 'pending';
  const blue = Color(0xFF2563EB);
  const sky = Color(0xFF0284C7);
  const green = Color(0xFF16A34A);
  const orange = Color(0xFFEA580C);
  return crmMenu(
    context,
    boxed: true,
    [
      CrmMenuItem(
        'View Details',
        Icons.visibility_outlined,
        onOpen,
        iconColor: blue,
        color: context.panel.textPrimary,
        bold: true,
      ),
      if (!movedToOrder && perms.update)
        CrmMenuItem(
          'Edit RFQ',
          Icons.edit_outlined,
          () async => after(await rfqOpenEdit(context, r)),
          color: sky,
          bold: true,
        ),
      if (pending && perms.update) ...[
        if (waiting && perms.superAdmin)
          CrmMenuItem(
            'Review Credit Limit Request',
            Icons.verified_user_outlined,
            () async {
              final ok = await showRfqReviewCreditSheet(
                context,
                r,
                customers: customers,
                orders: orders == null ? null : [for (final o in orders) o.raw],
              );
              await after(ok == true);
            },
            color: green,
            bold: true,
          ),
        CrmMenuItem(
          waiting ? 'Move to Order (credit request waiting)' : 'Move to Order',
          Icons.check_circle_outline_rounded,
          () async => after(await rfqOpenMoveToOrder(context, r)),
          color: green,
          bold: true,
        ),
        CrmMenuItem(
          'Decline RFQ',
          Icons.cancel_outlined,
          () async => after(await rfqDecline(context, r)),
          color: orange,
          bold: true,
        ),
      ],
      if (perms.update)
        CrmMenuItem(
          'Credit Limit',
          Icons.verified_user_outlined,
          () async => after(await rfqOpenMoveToOrder(context, r, tab: 'credit')),
          color: sky,
          bold: true,
        ),
      if (declined && perms.update)
        CrmMenuItem(
          'Restore to Pending',
          Icons.refresh_rounded,
          () async => after(await rfqRestore(context, r)),
          color: sky,
          bold: true,
        ),
      if (r.invoiceNumber.isNotEmpty || perms.update)
        CrmMenuItem(
          r.invoiceNumber.isNotEmpty ? 'View Quotation Invoice' : 'Generate Quotation Invoice',
          Icons.description_outlined,
          () => showRfqInvoice(context, r, onGenerated: () => after(true)),
          color: blue,
          bold: true,
        ),
      if (perms.delete)
        CrmMenuItem(
          'Delete RFQ',
          Icons.delete_outline_rounded,
          () async => after(await rfqDelete(context, r)),
          destructive: true,
          bold: true,
          dividerBefore: true,
        ),
    ],
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// RFQ details (`R0`)
// ═══════════════════════════════════════════════════════════════════════════

class RfqDetailScreen extends StatefulWidget {
  const RfqDetailScreen({super.key, required this.rfqId, this.initial});
  final String rfqId;
  final RfqRecord? initial;

  @override
  State<RfqDetailScreen> createState() => _RfqDetailScreenState();
}

class _RfqDetailScreenState extends State<RfqDetailScreen> {
  final _key = GlobalKey<AsyncBuilderState<RfqRecord>>();
  final Set<int> _selected = {};
  bool _changed = false;
  bool _busy = false;

  Future<void> _after(bool ok) async {
    if (!ok) return;
    _changed = true;
    _selected.clear();
    await _key.currentState?.reload();
  }

  void _close() => Navigator.of(context).pop(_changed);

  /// POST /rfqs/:id/convert-items; a customer / company order then opens its
  /// payment, as the web opens the order payment modal.
  Future<bool> _convert(RfqRecord r, List<int> indices) async {
    final items = asJsonList(r.raw['items']);
    setState(() => _busy = true);
    Json res = const {};
    final done = await crmRun(context, () async {
      res = await CrmRecordsRepository.of(context).convertRfqItems(
        r.id,
        itemIds: [
          for (final i in indices)
            if (i < items.length && str(items[i], const ['_id', 'id']).isNotEmpty) str(items[i], const ['_id', 'id']),
        ],
        itemIndices: indices,
        deliveryAddress: str(r.raw, const ['deliveryAddress', 'location']),
      );
    });
    if (!mounted) return false;
    setState(() => _busy = false);
    if (!done) return false;
    final order = asJson(res['order']);
    showSnack(
      context,
      'Sales Order #${str(order, const ['orderNumber', 'soNumber'], 'NEW-ORDER')} created for '
      '${indices.length} product(s)!',
    );
    await _after(true);
    final orderId = idOf(order);
    if (mounted &&
        orderId.isNotEmpty &&
        r.isCustomerOrCompany &&
        staffPermissions(context, listen: false).hasAccess(ModuleKeys.payments)) {
      await context.push<bool>('/staff/payments/order/$orderId');
      await _after(true);
    }
    return true;
  }

  Future<void> _convertSelected(RfqRecord r) async {
    final ok = await confirmAction(
      context,
      title: 'Create Order for Selected Products?',
      message: 'Generate a Sales Order with ${_selected.length} selected product(s)?',
      confirmLabel: 'Create Order',
    );
    if (ok && mounted) await _convert(r, _selected.toList()..sort());
  }

  Future<void> _convertOne(RfqRecord r, int index, String name) async {
    final ok = await confirmAction(
      context,
      title: 'Create Order for "$name"?',
      message: 'A Sales Order is generated for this product.',
      confirmLabel: 'Create Order',
    );
    if (ok && mounted) await _convert(r, [index]);
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'customer-rfq',
      title: 'RFQ',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: AsyncBuilder<RfqRecord>(
          key: _key,
          load: () => loadRfqWeb(context, widget.rfqId),
          frame: (child) => Scaffold(
            appBar: AppBar(
              title: LiveTitle(Text(widget.initial?.number ?? 'RFQ Details')),
              flexibleSpace: const AppBarSkyline(),
            ),
            body: child,
          ),
          builder: (context, r, reload) => _body(context, r, reload),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, RfqRecord r, Future<void> Function() reload) {
    final c = context.panel;
    final perms = RfqPerms(context);
    final t = r.raw;
    final status = str(t, const ['status'], 'Pending');
    final pending = status.toLowerCase() == 'pending';
    final declined = status.toLowerCase() == 'declined' || status.toLowerCase() == 'rejected';
    final movedToOrder = rfqIsMovedToOrder(t);
    final isCustomer = r.isCustomerOrCompany;
    final items = asJsonList(t['items']);
    final ordered = items.where(rfqItemOrdered).length;
    final open = [
      for (var i = 0; i < items.length; i++)
        if (!rfqItemOrdered(items[i])) i,
    ];
    _selected.removeWhere((i) => !open.contains(i));
    final allSelected = open.isNotEmpty && open.every(_selected.contains);
    final selectedTotal = _selected.fold<num>(0, (s, i) {
      final e = items[i];
      return s + numOr(e, const ['price']) * (numOrNull(e, const ['quantity']) ?? 1);
    });
    final invoice = r.invoiceNumber;
    final orders = [
      for (final o in asJsonList(t['orderIds']).isNotEmpty ? t['orderIds'] as List : [t['orderId']])
        if ('${o ?? ''}'.isNotEmpty) '$o',
    ];
    final vendors = rfqLineVendors(t);
    final company = t['sourceType'] == 'company' || str(t, const ['companyName']).isNotEmpty;
    final phone = str(t, const ['phone']);
    final email = str(t, const ['email']);
    final idChip = r.computedSource == 'customer' ? str(t, const ['customerId']) : str(t, const ['leadId']);
    final muted = AppFonts.panel(size: 12, color: c.textMuted);

    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(str(t, const ['rfqNumber'], 'RFQ Details'))),
flexibleSpace: const AppBarSkyline(),
        actions: [
          Center(child: Pill(status, color: rfqStatusColor(context, status), dense: true)),
          crmMenu(context, [
            if (!movedToOrder && perms.update)
              CrmMenuItem(
                'Edit RFQ',
                Icons.edit_outlined,
                () async => _after(await rfqOpenEdit(context, r)),
                color: const Color(0xFF0284C7),
                bold: true,
              ),
            if (perms.update && pending && r.raw['creditApprovalStatus'] == 'pending' && perms.superAdmin)
              CrmMenuItem(
                'Review Credit Limit Request',
                Icons.verified_user_outlined,
                () async {
                  final ok = await showRfqReviewCreditSheet(context, r);
                  if (ok == true) _after(true);
                },
                color: const Color(0xFF16A34A),
                bold: true,
              ),
            if (perms.update && pending)
              CrmMenuItem(
                'Decline RFQ',
                Icons.cancel_outlined,
                () async {
                  if (await rfqDecline(context, r) && context.mounted) Navigator.of(context).pop(true);
                },
                color: const Color(0xFFEA580C),
                bold: true,
              ),
            if (perms.update)
              CrmMenuItem(
                'Credit Limit',
                Icons.verified_user_outlined,
                () async => _after(await rfqOpenMoveToOrder(context, r, tab: 'credit')),
                color: const Color(0xFF0284C7),
                bold: true,
              ),
            if (perms.update && declined)
              CrmMenuItem(
                'Restore RFQ',
                Icons.refresh_rounded,
                () async {
                  if (await rfqRestore(context, r) && context.mounted) Navigator.of(context).pop(true);
                },
                color: const Color(0xFF0284C7),
                bold: true,
              ),
            if (invoice.isNotEmpty || perms.update)
              CrmMenuItem(
                invoice.isNotEmpty ? 'View Quotation Invoice' : 'Generate Quotation Invoice',
                Icons.description_outlined,
                () => showRfqInvoice(context, r, onGenerated: () => _after(true)),
                color: const Color(0xFF2563EB),
                bold: true,
              ),
            if (perms.delete)
              CrmMenuItem(
                'Delete RFQ',
                Icons.delete_outline_rounded,
                () async {
                  if (await rfqDelete(context, r, fromDetail: true) && context.mounted) {
                    Navigator.of(context).pop(true);
                  }
                },
                destructive: true,
                bold: true,
                dividerBefore: true,
              ),
          ]),
        ],
      ),
      bottomNavigationBar: perms.update && pending
          ? SubmitBar(
              label: 'Move to Order',
              icon: Icons.check_circle_outline_rounded,
              loading: _busy,
              onPressed: () async => _after(await rfqOpenMoveToOrder(context, r)),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            PanelCard(
              child: Column(
                children: [
                  _Field(
                    'RFQ Source',
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Pill(
                          r.computedSource == 'customer' ? 'Customer RFQ' : 'Lead RFQ',
                          color: r.computedSource == 'customer' ? c.info : c.action,
                          dense: true,
                        ),
                        if (idChip.isNotEmpty) Pill('ID: $idChip', color: c.textMuted, dense: true),
                      ],
                    ),
                  ),
                  _Field(
                    'Type',
                    text: t['quotationType'] == 'bulk' ? 'Bulk Quotation' : 'Single Quotation',
                  ),
                  _Field(
                    'Payment Mode',
                    child: Builder(
                      builder: (context) {
                        final mode = str(t, const ['paymentMode'], 'Pending');
                        return Pill(
                          mode,
                          color: switch (mode) {
                            'Paid' => c.success,
                            'Partial' => c.action,
                            _ => c.textMuted,
                          },
                          dense: true,
                        );
                      },
                    ),
                  ),
                  _Field(
                    company ? 'Company / Client' : 'Customer',
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: str(t, const ['companyName', 'customerName']),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (str(t, const ['companyId']).isNotEmpty)
                            TextSpan(
                              text: '  (${str(t, const ['companyId'])})',
                              style: AppFonts.mono(size: 11.5, color: const Color(0xFF9333EA)),
                            ),
                        ],
                      ),
                      style: AppFonts.panel(size: 13.5, color: c.textPrimary),
                    ),
                  ),
                  _Field('Phone', text: phone, onTap: phone.isEmpty ? null : () => callNumber(phone)),
                  _Field('Email', text: email.isEmpty ? '—' : email),
                  _Field('Location', text: str(t, const ['location'], 'Tamil Nadu')),
                  _Field('Delivery Address', text: str(t, const ['deliveryAddress'], '—')),
                  if (orders.isNotEmpty)
                    _Field(
                      'Generated Orders',
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [for (final o in orders) Pill(o, color: c.action, dense: true)],
                      ),
                    ),
                  if (str(t, const ['assignedVendorName', 'vendorName']).isNotEmpty || vendors.isNotEmpty)
                    _Field('Vendor Assignment', child: _VendorAssignment(rfq: t, vendors: vendors)),
                  if (str(t, const ['notes']).isNotEmpty) _Field('Notes', text: str(t, const ['notes']), last: true),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  'Products (${items.length})',
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(width: 8),
                if (ordered > 0) ...[Pill('$ordered Ordered', color: c.success, dense: true), const SizedBox(width: 4)],
                if (open.isNotEmpty) Pill('${open.length} Pending', color: c.action, dense: true),
                const Spacer(),
                if (open.isNotEmpty && isCustomer)
                  InkWell(
                    onTap: () => setState(() {
                      _selected.clear();
                      if (!allSelected) _selected.addAll(open);
                    }),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: allSelected ? true : (_selected.isEmpty ? false : null),
                          tristate: true,
                          visualDensity: VisualDensity.compact,
                          onChanged: (v) => setState(() {
                            _selected.clear();
                            if (v == true) _selected.addAll(open);
                          }),
                        ),
                        Text('Select All Pending', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_selected.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                decoration: BoxDecoration(
                  color: c.action.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: c.action.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_selected.length} Product(s) Selected',
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.action),
                          ),
                          Text('Total: ${rfqRupees(selectedTotal)}', style: AppFonts.panel(size: 11.5, color: c.action)),
                        ],
                      ),
                    ),
                    if (perms.update)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEA580C)),
                        onPressed: _busy ? null : () => _convertSelected(r),
                        icon: const Icon(Icons.shopping_cart_checkout_rounded, size: 18),
                        label: Text('Create Order (${_selected.length})'),
                      ),
                  ],
                ),
              ),
            for (var i = 0; i < items.length; i++) ...[
              _RfqItemCard(
                item: items[i],
                rfq: t,
                selectable: isCustomer && !rfqItemOrdered(items[i]),
                selected: _selected.contains(i),
                onSelect: (on) => setState(() => on ? _selected.add(i) : _selected.remove(i)),
                onCreateOrder: perms.update && isCustomer && !_busy
                    ? () => _convertOne(r, i, str(items[i], const ['name']))
                    : null,
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
            RfqTotalBar(rfq: t),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: invoice.isNotEmpty ? const Color(0xFF2563EB).withValues(alpha: 0.08) : c.bgMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: invoice.isNotEmpty ? const Color(0xFF2563EB).withValues(alpha: 0.25) : c.borderCard,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: invoice.isNotEmpty ? const Color(0xFF2563EB) : const Color(0xFF94A3B8),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.receipt_long_outlined, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          invoice.isNotEmpty ? 'Quotation Invoice: $invoice' : 'Quotation Invoice',
                          style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Text(
                          invoice.isNotEmpty
                              ? 'Generated on ${str(r.invoice, const ['invoiceDate'], 'recent date')}'
                              : 'Official quotation invoice with GST breakdown, bank details & company seal.',
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  invoice.isNotEmpty
                      ? FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                          onPressed: () => showRfqInvoice(context, r, onGenerated: () => _after(true)),
                          child: const Text('View Invoice'),
                        )
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF2563EB)),
                          onPressed: () => showRfqInvoice(context, r, onGenerated: () => _after(true)),
                          child: const Text('Generate Invoice'),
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

/// One label / value row of the details block.
class _Field extends StatelessWidget {
  const _Field(this.label, {this.text, this.child, this.onTap, this.last = false});
  final String label;
  final String? text;
  final Widget? child;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textMuted)),
          const SizedBox(height: 3),
          child ??
              InkWell(
                onTap: onTap,
                child: Text(
                  text ?? '',
                  style: AppFonts.panel(
                    size: 13.5,
                    color: onTap == null ? c.textPrimary : c.primary,
                    weight: onTap == null ? FontWeight.w400 : FontWeight.w600,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// "Vendor Assignment": the multi-vendor split or the single vendor with its
/// type, delivery rate, phone, stock point and negotiation terms.
class _VendorAssignment extends StatelessWidget {
  const _VendorAssignment({required this.rfq, required this.vendors});
  final Json rfq;
  final List<String> vendors;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final t = rfq;
    final text = AppFonts.panel(size: 12, color: c.textMuted);
    final rate = numOr(t, const ['negotiatedPrice']);
    final phone = str(t, const ['vendorPhone']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (vendors.length > 1) ...[
          Pill(
            '🚚 Multi-Vendor Fulfillment (${vendors.length} Suppliers: ${vendors.join(', ')})',
            color: const Color(0xFF1D4ED8),
            dense: true,
          ),
          const SizedBox(height: 4),
          Text('Each product line below is allocated to its specific vendor.', style: text),
        ] else
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Pill(
                '🚚 ${vendors.isNotEmpty ? vendors.first : str(t, const ['assignedVendorName', 'vendorName'])}',
                color: const Color(0xFF1D4ED8),
                dense: true,
              ),
              if (str(t, const ['vendorType']).isNotEmpty)
                Pill(str(t, const ['vendorType']), color: c.textMuted, dense: true),
              if (rate > 0) Pill('Delivery Rate: ${rfqRupees(rate)}', color: c.success, dense: true),
            ],
          ),
        if (phone.isNotEmpty) ...[
          const SizedBox(height: 4),
          InkWell(
            onTap: () => callNumber(phone),
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Phone: '),
                  TextSpan(
                    text: phone,
                    style: TextStyle(color: c.primary, fontWeight: FontWeight.w600),
                  ),
                  if (str(t, const ['vendorEmail']).isNotEmpty)
                    TextSpan(text: ' · Email: ${str(t, const ['vendorEmail'])}'),
                ],
              ),
              style: text,
            ),
          ),
        ],
        if (str(t, const ['vendorAddress']).isNotEmpty)
          Text('Stock Point / Location: ${str(t, const ['vendorAddress'])}', style: text),
        if (str(t, const ['vendorNotes']).isNotEmpty)
          Text(
            'Negotiation Terms: ${str(t, const ['vendorNotes'])}',
            style: text.copyWith(fontStyle: FontStyle.italic, color: c.textSecondary),
          ),
      ],
    );
  }
}

/// One product line of the details (checkbox while it can be ordered,
/// Ordered tag or Create Order button, line amounts, vendor and rate).
class _RfqItemCard extends StatelessWidget {
  const _RfqItemCard({
    required this.item,
    required this.rfq,
    required this.selectable,
    required this.selected,
    required this.onSelect,
    this.onCreateOrder,
  });
  final Json item;
  final Json rfq;
  final bool selectable;
  final bool selected;
  final ValueChanged<bool> onSelect;
  final VoidCallback? onCreateOrder;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = item;
    final ordered = rfqItemOrdered(e);
    final a = rfqItemAmounts(e);
    final unit = str(e, const ['unit']);
    final cart = numOrNull(e, const ['cartNumber']) ?? (numOrNull(e, const ['cartIndex']) ?? -2) + 1;
    final vendor = rfqItemVendor(e, rfq);
    final vendorPhone = str(e, const ['vendorPhone', 'vendor.phone']);
    final rate = numOr(e, const ['negotiatedPrice']);
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
      decoration: BoxDecoration(
        color: selected
            ? c.action.withValues(alpha: 0.07)
            : ordered
            ? c.bgMuted
            : c.bgCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: selected ? c.action.withValues(alpha: 0.4) : c.borderCard),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selectable)
            Checkbox(value: selected, onChanged: (v) => onSelect(v ?? false))
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
              child: Icon(
                ordered ? Icons.check_circle_rounded : Icons.inventory_2_outlined,
                size: 18,
                color: ordered ? c.success : c.textSubtle,
              ),
            ),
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
                      str(e, const ['name']),
                      style: AppFonts.panel(
                        size: 14,
                        weight: FontWeight.w700,
                        color: ordered ? c.textSecondary : c.textPrimary,
                      ),
                    ),
                    if (cart > 0) Pill('Cart #${cart.toInt()}', color: c.action, dense: true),
                    Pill(
                      '${str(e, const ['quantity'])} ${unit.isEmpty ? 'units' : unit}',
                      color: c.textMuted,
                      dense: true,
                    ),
                  ],
                ),
                if (vendor.isNotEmpty || rate > 0) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (vendor.isNotEmpty)
                        Pill(
                          '🚚 Vendor: $vendor${vendorPhone.isNotEmpty ? ' ($vendorPhone)' : ''}'
                          '${str(e, const ['vendorType']).isNotEmpty ? ' • ${str(e, const ['vendorType'])}' : ''}',
                          color: const Color(0xFF1D4ED8),
                          dense: true,
                        ),
                      if (rate > 0)
                        Pill('Rate: ${rfqRupees(rate)}/${unit.isEmpty ? 'unit' : unit}', color: c.success, dense: true),
                    ],
                  ),
                ],
                if (str(e, const ['variantLabel']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Variant: ${str(e, const ['variantLabel'])}',
                      style: AppFonts.panel(size: 12, color: c.textSecondary),
                    ),
                  ),
                if (str(e, const ['specsSummary']).isNotEmpty)
                  Text(str(e, const ['specsSummary']), style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                rfqRupees(a.total),
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
              ),
              Text(
                'Base: ${rfqRupees(a.base)} (${rfqRupees(e['price'])}/${unit.isEmpty ? 'unit' : unit})',
                style: AppFonts.panel(size: 11, color: c.textSubtle),
              ),
              if (a.gstPercent > 0)
                Text(
                  'GST ${_pct(a.gstPercent)}% (+${rfqRupees(a.gst)})',
                  style: AppFonts.panel(size: 10.5, color: const Color(0xFF2563EB)),
                ),
              const SizedBox(height: 6),
              if (ordered)
                Pill('✓ Ordered', color: c.success, dense: true)
              else if (onCreateOrder != null)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: AppFonts.panel(size: 11.5, weight: FontWeight.w600),
                  ),
                  onPressed: onCreateOrder,
                  child: const Text('Create Order'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _pct(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
}
