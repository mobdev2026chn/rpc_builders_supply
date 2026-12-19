import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'rfq_web_logic.dart';

// Customer RFQ sheets: "Requested Materials" (the Items button, web `ZZe`),
// the quotation invoice (web invoice view `w2`) and the SuperAdmin credit
// approval review (web `aQe`).

/// GET /customers for the RFQ customer matching (empty without access).
Future<List<Json>> loadRfqCustomers(BuildContext context) async {
  if (!staffPermissions(context, listen: false).hasAccess(ModuleKeys.crm, 'customers')) return const [];
  try {
    return [for (final c in await CrmRecordsRepository.of(context).customers()) c.raw];
  } catch (_) {
    return const [];
  }
}

/// GET /orders for payment / outstanding figures (empty without access).
Future<List<Json>> loadRfqOrders(BuildContext context) async {
  if (!staffPermissions(context, listen: false).hasAccess(ModuleKeys.orders)) return const [];
  try {
    return [for (final o in await CrmRecordsRepository.of(context).orders()) o.raw];
  } catch (_) {
    return const [];
  }
}

/// One RFQ with the web's computed source and credit (GET /rfqs/:id plus
/// the customer list).
Future<RfqRecord> loadRfqWeb(BuildContext context, String id) async {
  final repo = CrmRecordsRepository.of(context);
  final customers = loadRfqCustomers(context);
  final rfq = await repo.rfq(id);
  return RfqRecord(rfqWebRow(rfq.raw, customers: await customers));
}

Widget _tag(String text, Color color) => Pill(text, color: color, dense: true);

// ─── Requested Materials (`ZZe`) ────────────────────────────────────────────

Future<void> showRfqItemsSheet(BuildContext context, RfqRecord rfq) => showPanelSheet<void>(
  context,
  title: 'Requested Materials',
  builder: (ctx) => _ItemsSheet(rfq: rfq),
);

class _ItemsSheet extends StatelessWidget {
  const _ItemsSheet({required this.rfq});
  final RfqRecord rfq;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final t = rfq.raw;
    final items = asJsonList(t['items']);
    final ordered = items.where(rfqItemOrdered).length;
    final pending = items.length - ordered;
    final vendors = rfqLineVendors(t);
    final status = str(t, const ['status'], 'Pending');
    final freight = numOr(t, const ['negotiatedPrice']);
    final info = AppFonts.panel(size: 12.5, color: c.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${str(t, const ['rfqNumber'])}  •  ${str(t, const ['customerName'])}',
                style: AppFonts.panel(size: 12.5, color: c.textMuted),
              ),
            ),
            _tag(status, status == 'Accepted' ? c.success : (status == 'Pending' ? c.warning : c.action)),
          ],
        ),
        const SizedBox(height: 10),
        PanelCard(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Text(str(t, const ['customerName']), style: info.copyWith(fontWeight: FontWeight.w700)),
              if (str(t, const ['phone']).isNotEmpty)
                InkWell(onTap: () => callNumber(str(t, const ['phone'])), child: Text(str(t, const ['phone']), style: info)),
              if (str(t, const ['email']).isNotEmpty) Text(str(t, const ['email']), style: info),
              if (str(t, const ['location']).isNotEmpty) Text(str(t, const ['location']), style: info),
              if (vendors.length > 1)
                Text(
                  '🚚 Multi-Vendor (${vendors.length} Suppliers: ${vendors.join(', ')})',
                  style: info.copyWith(color: c.info, fontWeight: FontWeight.w600),
                )
              else if (vendors.length == 1 || str(t, const ['vendorName', 'assignedVendorName']).isNotEmpty)
                Text(
                  '🚚 Vendor: ${vendors.isNotEmpty ? vendors.first : str(t, const ['assignedVendorName', 'vendorName'])}'
                  '${freight > 0 ? ' (Delivery: ${rfqRupees(freight)})' : ''}',
                  style: info.copyWith(color: c.info),
                ),
              Text(str(t, const ['paymentMode'], 'Pending'), style: info),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Products Requested (${items.length})',
              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
            ),
            if (ordered > 0) _tag('$ordered Ordered', c.success),
            if (pending > 0) _tag('$pending Pending', c.action),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          const TabMessage(icon: Icons.inventory_2_outlined, title: 'No products specified in this RFQ')
        else
          for (var i = 0; i < items.length; i++) ...[_material(context, items[i], i), const SizedBox(height: 8)],
        RfqTotalBar(rfq: t),
      ],
    );
  }

  Widget _material(BuildContext context, Json e, int index) {
    final c = context.panel;
    final isOrdered = rfqItemOrdered(e);
    final a = rfqItemAmounts(e);
    final specs = e['specs'];
    final specText = specs is String
        ? specs
        : (specs is Map && specs.isNotEmpty
              ? specs.entries.map((x) => '${x.key}: ${x.value}').join('  •  ')
              : str(e, const ['specsSummary', 'variantLabel']));
    final vendor = rfqItemVendor(e, rfq.raw, rfqVendorFirst: true);
    final vendorPhone = str(e, const ['vendorPhone', 'vendor.phone']);
    final unit = str(e, const ['unit'], 'units');
    final meta = AppFonts.panel(size: 11.5, color: c.textMuted);
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: isOrdered ? c.success.withValues(alpha: 0.15) : c.bgMuted,
            child: isOrdered
                ? Icon(Icons.check_rounded, size: 15, color: c.success)
                : Text('${index + 1}', style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textSecondary)),
          ),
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
                      str(e, const ['name', 'productName'], 'Material ${index + 1}'),
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    _tag('${e['quantity'] ?? ''} $unit', c.textMuted),
                    if (a.gstPercent > 0) _tag('GST ${Fmt.number(a.gstPercent)}%', c.textMuted),
                    if (isOrdered)
                      _tag('Ordered${str(e, const ['orderId']).isEmpty ? '' : ': ${str(e, const ['orderId'])}'}', c.success),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 10,
                  runSpacing: 2,
                  children: [
                    if (vendor.isNotEmpty)
                      Text(
                        '🚚 Vendor: $vendor${vendorPhone.isNotEmpty ? ' ($vendorPhone)' : ''}'
                        '${str(e, const ['vendorType']).isNotEmpty ? ' • ${str(e, const ['vendorType'])}' : ''}',
                        style: meta.copyWith(color: c.info, fontWeight: FontWeight.w600),
                      ),
                    if (str(e, const ['category']).isNotEmpty) Text(str(e, const ['category']), style: meta),
                    if (str(e, const ['brand']).isNotEmpty) Text('Brand: ${str(e, const ['brand'])}', style: meta),
                    if (a.gst > 0) Text('GST: +${rfqRupees(a.gst)}', style: meta.copyWith(color: c.info)),
                    if (str(e, const ['deliveryDate']).isNotEmpty)
                      Text('Delivery by ${str(e, const ['deliveryDate'])}', style: meta),
                    if (numOr(e, const ['negotiatedPrice']) > 0)
                      Text(
                        'Negotiated: ${rfqRupees(e['negotiatedPrice'])} / ${str(e, const ['unit'], 'unit')}',
                        style: meta.copyWith(color: c.success, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
                if (specText.isNotEmpty) Text(specText, style: meta),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                a.total > 0 ? rfqRupees(a.total) : '—',
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w800, color: c.textPrimary),
              ),
              if (numOr(e, const ['price']) > 0)
                Text(
                  'Base: ${rfqRupees(a.base)}\n(${rfqRupees(e['price'])}/${str(e, const ['unit'], 'unit')})',
                  textAlign: TextAlign.end,
                  style: AppFonts.panel(size: 10.5, color: c.textSubtle),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Total Quotation (Incl. GST)" with the taxable / GST / delivery split.
class RfqTotalBar extends StatelessWidget {
  const RfqTotalBar({super.key, required this.rfq});
  final Json rfq;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final gst = numOr(rfq, const ['totalGst']);
    final freight = numOr(rfq, const ['negotiatedPrice']);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderCard),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total Quotation (Incl. GST):',
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(
                  'Taxable Subtotal: ${rfqRupees(rfq['subtotal'])}'
                  '${gst > 0 ? ' + GST: ${rfqRupees(gst)}' : ''}'
                  '${freight > 0 ? ' + Delivery: ${rfqRupees(freight)}' : ''}',
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            rfqRupees(rfqWebTotal(rfq)),
            style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.action),
          ),
        ],
      ),
    );
  }
}

// ─── Quotation invoice ─────────────────────────────────────────────────────

/// Generates the quotation invoice when the RFQ has none (POST
/// /rfqs/:id/invoice/generate), then shows it — the web's "Generate / View
/// Quotation Invoice".
Future<void> showRfqInvoice(BuildContext context, RfqRecord rfq, {VoidCallback? onGenerated}) async {
  var invoice = rfq.invoice;
  if (str(invoice, const ['invoiceNumber']).isEmpty) {
    final done = await crmRun(
      context,
      () async => invoice = await CrmRecordsRepository.of(context).generateRfqInvoice(rfq.id),
      success: 'Quotation invoice generated successfully.',
    );
    if (!done || !context.mounted) return;
    onGenerated?.call();
  }
  final inv = invoice;
  await showPanelSheet<void>(
    context,
    title: '${str(inv, const ['invoiceNumber'], 'Quotation Invoice')}${rfq.number.isEmpty ? '' : ' — ${rfq.number}'}',
    builder: (ctx) => RfqInvoiceView(invoice: inv, rfq: rfq.raw),
  );
}

/// A date the invoice stores either as ISO or as display text.
String _dateText(Object? v) {
  final s = v == null ? '' : '$v';
  if (s.isEmpty) return '—';
  final d = DateTime.tryParse(s);
  return d == null ? s : Fmt.date(d.toLocal());
}

/// The invoice document's data: header, Bill To, lines, tax split, total,
/// amount in words and terms.
class RfqInvoiceView extends StatelessWidget {
  const RfqInvoiceView({super.key, required this.invoice, required this.rfq});
  final Json invoice;
  final Json rfq;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = invoice;
    final settings = asJson(e['settingsSnapshot']);
    final title = str(e, const ['invoiceTitle'], str(settings, const ['invoiceTitle'], 'INVOICE'));
    final quotation = title.toLowerCase().contains('quotation') || e['isQuotation'] == true;
    final customer = e['customer'] is Map
        ? asJson(e['customer'])
        : {
            ...rfq,
            'name': str(rfq, const ['customerName', 'name']),
            'address': str(rfq, const ['deliveryAddress', 'address', 'location']),
            'gstin': str(rfq, const ['gstNumber', 'gstin']),
          };
    final address = str(customer, const ['address', 'location']).isNotEmpty
        ? str(customer, const ['address', 'location'])
        : [
            str(customer, const ['district']),
            str(customer, const ['state']),
            str(customer, const ['pincode']),
          ].where((s) => s.isNotEmpty).join(', ');
    final email = str(customer, const ['email']);
    final lines = asJsonList(e['items']);
    final total = e['totalAmount'] == null ? numOr(rfq, const ['totalAmount']) : numOr(e, const ['totalAmount']);
    final paid = e['paidAmount'] == null ? numOr(rfq, const ['paidAmount']) : numOr(e, const ['paidAmount']);
    final balance = total - paid > 0 ? total - paid : 0;
    final subtotal = numOr(e, const ['subtotal']) != 0 ? numOr(e, const ['subtotal']) : (total / 1.18 * 100).round() / 100;
    final tax = numOr(e, const ['taxAmount']) != 0
        ? numOr(e, const ['taxAmount'])
        : ((total - subtotal) * 100).round() / 100;
    final cgst = numOr(e, const ['cgstAmount']) != 0 ? numOr(e, const ['cgstAmount']) : (tax / 2 * 100).round() / 100;
    final sgst = numOr(e, const ['sgstAmount']) != 0
        ? numOr(e, const ['sgstAmount'])
        : ((tax - cgst) * 100).round() / 100;
    final freight = numOr(e, const ['freightAmount']);
    final terms = str(settings, const ['termsAndConditions'], str(e, const ['termsAndConditions']))
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final small = AppFonts.panel(size: 12, color: c.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: AppFonts.panel(size: 16, weight: FontWeight.w800, color: c.textPrimary)),
        const SizedBox(height: 6),
        InfoRow('Invoice No.', str(e, const ['invoiceNumber'])),
        InfoRow('Date', _dateText(e['invoiceDate'] ?? e['generatedAt'])),
        InfoRow('Due Date', _dateText(e['dueDate'])),
        const PanelSectionTitle('Bill To:'),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                str(customer, const ['name', 'customerName']),
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
              ),
              if (str(customer, const ['company']).isNotEmpty) Text(str(customer, const ['company']), style: small),
              Text(str(customer, const ['mobile', 'phone']), style: small),
              if (address.isNotEmpty) Text(address, style: small),
              if (email.isNotEmpty && email != '-') Text(email, style: small),
              if (str(customer, const ['gst', 'gstin']).isNotEmpty)
                Text('GSTIN: ${str(customer, const ['gst', 'gstin'])}', style: small),
            ],
          ),
        ),
        const PanelSectionTitle('Items'),
        for (final it in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        str(it, const ['name']),
                        style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      if (str(it, const ['specs']).isNotEmpty) Text(str(it, const ['specs']), style: small),
                      if (str(it, const ['orderNumber']).isNotEmpty)
                        Text('Order Ref: ${str(it, const ['orderNumber'])}', style: small.copyWith(color: c.info)),
                      Text(
                        '${it['quantity'] ?? 1}${str(it, const ['unit']).isEmpty ? '' : ' ${str(it, const ['unit'])}'}'
                        ' × ${rfqRupees(numOr(it, const ['unitPrice']) > 0 ? it['unitPrice'] : 0)}',
                        style: small,
                      ),
                    ],
                  ),
                ),
                Text(
                  rfqRupees(
                    numOr(it, const ['amount']) != 0
                        ? it['amount']
                        : numOr(it, const ['unitPrice']) * (numOr(it, const ['quantity']) == 0 ? 1 : numOr(it, const ['quantity'])),
                  ),
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ],
            ),
          ),
        Divider(color: c.borderSubtle),
        if (cgst > 0 || sgst > 0) ...[
          AmountRow('Taxable Amount', rfqRupees(subtotal)),
          if (cgst > 0) AmountRow('CGST (9%)', rfqRupees(cgst)),
          if (sgst > 0) AmountRow('SGST (9%)', rfqRupees(sgst)),
        ],
        if (freight > 0) AmountRow('Freight / Delivery', rfqRupees(freight)),
        AmountRow('Grand Total', rfqRupees(total), bold: true),
        if (!quotation && (paid > 0 || balance > 0)) ...[
          if (paid > 0) AmountRow('Amount Paid', rfqRupees(paid), color: c.success),
          AmountRow('Balance Due', rfqRupees(balance), color: balance > 0 ? c.danger : c.success),
        ],
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Amount in Words: ', style: TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: rfqAmountInWords(total)),
            ],
          ),
          style: AppFonts.panel(size: 12.5, color: c.textSecondary),
        ),
        if (terms.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'Terms & Conditions:',
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textSecondary),
          ),
          for (final t in terms) Text(t, style: AppFonts.panel(size: 12, color: c.textMuted, height: 1.4)),
        ],
      ],
    );
  }
}

// ─── SuperAdmin credit approval (`aQe`) ────────────────────────────────────

/// "Review Credit Limit Request" (super admin): approve or decline with the
/// granted limit, credit period and remarks. [customers] / [orders] are the
/// page's lists (loaded here when not given) for the customer, available
/// credit and total outstanding.
Future<bool?> showRfqReviewCreditSheet(
  BuildContext context,
  RfqRecord rfq, {
  List<Json>? customers,
  List<Json>? orders,
}) => showPanelSheet<bool>(
  context,
  title: 'SuperAdmin Credit Approval Required',
  builder: (_) => _ReviewCreditForm(rfq: rfq, customers: customers, orders: orders),
);

class _ReviewCreditForm extends StatefulWidget {
  const _ReviewCreditForm({required this.rfq, this.customers, this.orders});
  final RfqRecord rfq;
  final List<Json>? customers;
  final List<Json>? orders;

  @override
  State<_ReviewCreditForm> createState() => _ReviewCreditFormState();
}

class _ReviewCreditFormState extends State<_ReviewCreditForm> {
  Json get _raw => widget.rfq.raw;
  Json get _req => widget.rfq.creditRequest;
  late final num _value = rfqValue(_raw);
  late final _granted = TextEditingController(
    text: Fmt.number(numOr(_req, const ['requestedCreditLimit']) > 0 ? numOr(_req, const ['requestedCreditLimit']) : _value),
  );
  late final _days = TextEditingController(
    text: '${(numOr(_req, const ['requestedCreditDays']) > 0 ? numOr(_req, const ['requestedCreditDays']) : 30).round()}',
  );
  final _remarks = TextEditingController();
  bool _saving = false;
  Json? _customer;
  num _available = 0;
  num _outstanding = 0;

  @override
  void initState() {
    super.initState();
    _compute(widget.customers ?? const [], widget.orders ?? const []);
    if (widget.customers == null || widget.orders == null) _load();
  }

  Future<void> _load() async {
    final customers = widget.customers ?? await loadRfqCustomers(context);
    if (!mounted) return;
    final orders = widget.orders ?? await loadRfqOrders(context);
    if (mounted) setState(() => _compute(customers, orders));
  }

  void _compute(List<Json> customers, List<Json> orders) {
    _customer = rfqMatchCustomer(_raw, customers);
    _available = rfqReviewAvailableCredit(_customer, _raw);
    _outstanding = rfqCustomerOutstanding(_customer, _raw, orders);
  }

  @override
  void dispose() {
    _granted.dispose();
    _days.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _resolve(bool accept) async {
    final granted = num.tryParse(_granted.text.replaceAll(',', '').trim()) ?? 0;
    final days = int.tryParse(_days.text.trim()) ?? 0;
    if (days < 1 || days > 365) {
      showSnack(context, 'Enter a credit period of 1–365 days');
      return;
    }
    setState(() => _saving = true);
    final ok = await crmRun(
      context,
      () => CrmRecordsRepository.of(context).resolveCreditApproval(
        widget.rfq.id,
        accept: accept,
        creditGranted: granted < 0 ? 0 : granted,
        creditDays: days,
        remarks: _remarks.text,
      ),
      success: 'RFQ credit request ${accept ? 'approved' : 'declined'} successfully!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  Widget _tile(String label, String value, Color color, String sub, {Widget? badge}) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: c.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: color),
          ),
          ?badge,
          if (sub.isNotEmpty) Text(sub, style: AppFonts.panel(size: 10.5, color: c.textMuted)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final name = str(_customer ?? const {}, const ['name'], str(_raw, const ['customerName'], 'Customer'));
    final id = str(_customer ?? const {}, const ['customerId'], str(_raw, const ['customerId'], '—'));
    final owes = _outstanding > 0;
    final requested = numOr(_req, const ['requestedCreditLimit']);
    final requestedDays = numOr(_req, const ['requestedCreditDays']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Customer has ₹0 available credit. Order conversion requires SuperAdmin authorization.',
          style: AppFonts.panel(size: 12, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: (owes ? c.danger : c.action).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: (owes ? c.danger : c.action).withValues(alpha: 0.25)),
          ),
          child: Text(
            owes
                ? 'Credit Overdue Balance: Customer owes an outstanding balance of ${rfqRupees(_outstanding)} from past '
                      'orders and has ₹0 available credit. Direct credit order conversion is prohibited without explicit '
                      'SuperAdmin approval.'
                : 'Zero Available Credit: Customer currently has ₹0 available credit (with ₹0 outstanding balance). '
                      'SuperAdmin approval is required to authorize credit limit or approve placing this order on credit.',
            style: AppFonts.panel(size: 12.5, height: 1.45, color: c.textPrimary),
          ),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.1,
          children: [
            _tile('CUSTOMER', name, c.textPrimary, id),
            _tile(
              'AVAILABLE CREDIT',
              rfqRupees(_available),
              c.danger,
              '',
              badge: Padding(padding: const EdgeInsets.only(top: 2), child: _tag('No Available Credit', c.danger)),
            ),
            _tile(
              'TOTAL OUTSTANDING',
              rfqRupees(_outstanding),
              owes ? c.action : c.success,
              owes ? 'Pending payments' : 'Fully settled',
            ),
            _tile('RFQ ORDER VALUE', rfqRupees(_value), c.success, 'RFQ #${str(_raw, const ['rfqNumber'])}'),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'SuperAdmin Authorization Controls:',
          style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 8),
        PanelTextField(
          controller: _granted,
          label: 'Approve Credit Limit (₹)${requested > 0 ? ' — requested ${rfqRupees(requested)}' : ''}',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 10),
        PanelTextField(
          controller: _days,
          label: 'Credit Period (days)${requestedDays > 0 ? ' — requested ${Fmt.number(requestedDays)}' : ''}',
          keyboardType: TextInputType.number,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Used credit must be settled within this period, or ordering is blocked.',
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
        ),
        const SizedBox(height: 10),
        PanelTextField(controller: _remarks, label: 'Approval Remarks', hint: 'e.g. Authorized by SuperAdmin'),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: c.danger, minimumSize: const Size.fromHeight(46)),
                onPressed: _saving ? null : () => _resolve(false),
                child: const Text('Decline Credit'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.success, minimumSize: const Size.fromHeight(46)),
                onPressed: _saving ? null : () => _resolve(true),
                child: const Text('Approve Credit Limit'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
