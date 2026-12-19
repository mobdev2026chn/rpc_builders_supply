import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';

/// One editable line of the web's "Create Quotation — Order X" modal.
class OrderQuoteLine {
  OrderQuoteLine({
    required this.key,
    required this.productId,
    required this.name,
    required this.qty,
    required this.unit,
    required this.rate,
    this.specs = '',
    this.selected = true,
  });

  final String key;
  final String productId;
  final String name;
  num qty;
  final String unit;
  num rate;
  final String specs;
  bool selected;

  num get amount => qty * rate;
}

num _n(Object? v) => v is num ? v : (num.tryParse('${v ?? ''}') ?? 0);
num _or(num v, num fallback) => v == 0 ? fallback : v;

/// The order's products, like the web's `Mr(order)`: order items, else order
/// products, else the source RFQ's items, else the single order product.
List<OrderQuoteLine> orderQuoteLines(OrderRecord order, List<RfqRecord> rfqs) {
  final o = order.raw;
  List<Json> raw;
  final items = asJsonList(o['items']);
  final products = asJsonList(o['products']);
  if (items.isNotEmpty) {
    raw = [
      for (final (i, e) in items.indexed)
        {
          'key': str(e, const ['productId', '_id', 'id'], '$i'),
          'name': str(e, const ['name', 'productName'], 'Product Item'),
          'qty': _or(_n(e['quantity'] ?? e['qty']), 1),
          'unit': str(e, const ['unit'], 'Units'),
          'rate': _or(_or(_n(e['price']), _n(e['rate'])), _n(e['sellingPrice'])),
          'specs': str(e, const ['specs']),
        },
    ];
  } else if (products.isNotEmpty) {
    raw = [
      for (final (i, e) in products.indexed)
        {
          'key': str(e, const ['_id', 'id'], '$i'),
          'name': str(e, const ['name', 'productName', 'title'], 'Product Item'),
          'qty': _or(_n(e['quantity'] ?? e['qty']), 1),
          'unit': str(e, const ['unit'], 'Units'),
          'rate': _or(_or(_or(_n(e['sellingPrice']), _n(e['price'])), _n(e['rate'])), _n(o['sellingPrice'])),
          'specs': str(e, const ['specs']),
        },
    ];
  } else {
    raw = const [];
    final rfqNumber = str(o, const ['rfqNumber']);
    final rfqId = idOf(o['rfqId']);
    if (rfqNumber.isNotEmpty || rfqId.isNotEmpty) {
      final rfq = rfqs.where((r) {
        final rid = str(r.raw, const ['id']);
        return (rfqNumber.isNotEmpty && (r.number == rfqNumber || rid == rfqNumber)) ||
            (rfqId.isNotEmpty && (r.id == rfqId || rid == rfqId));
      }).firstOrNull;
      final rfqItems = rfq == null ? const <Json>[] : asJsonList(rfq.raw['items']);
      raw = [
        for (final (i, e) in rfqItems.indexed)
          {
            'key': str(e, const ['productId', '_id', 'id'], '$i'),
            'name': str(e, const ['name', 'productName'], 'Quoted Item'),
            'qty': _or(_n(e['quantity'] ?? e['qty']), 1),
            'unit': str(e, const ['unit'], 'Units'),
            'rate': _or(_n(e['price']), _n(e['rate'])),
            'specs': str(e, const ['specs']),
          },
      ];
    }
    if (raw.isEmpty) {
      final qty = _or(num.tryParse(str(o, const ['quantity'], '1').replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0, 1);
      final rate = _or(_n(o['sellingPrice']), _n(o['totalAmount']) / qty);
      raw = [
        {
          'key': 'main',
          'name': str(o, const ['product'], 'Construction Material'),
          'qty': qty,
          'unit': 'Units',
          'rate': rate,
        },
      ];
    }
  }
  return [
    for (final (i, e) in raw.indexed)
      OrderQuoteLine(
        key: str(e, const ['key'], '$i'),
        productId: str(e, const ['key'], 'prod-$i'),
        name: str(e, const ['name'], 'Material Item'),
        qty: _or(_n(e['qty']), 1),
        unit: str(e, const ['unit'], 'Units'),
        rate: _n(e['rate']),
        specs: str(e, const ['specs']),
      ),
  ];
}

/// The web's default "Delivery / Site Address" for the quotation.
String orderQuoteAddress(CustomerRecord customer, OrderRecord order) {
  final delivery = str(order.raw, const ['deliveryLocation']);
  if (delivery.isNotEmpty && delivery != '—') return delivery;
  return str(customer.raw, const ['address', 'location', 'siteAddress'], 'Site Address');
}

/// POST /rfqs body the web sends from the order's "Invoice" action.
Json orderQuotationPayload({
  required CustomerRecord customer,
  required OrderRecord order,
  required List<OrderQuoteLine> lines,
  required String quotationType,
  required String address,
  required String notes,
}) {
  final selected = lines.where((l) => l.selected).toList();
  final c = customer.raw;
  final o = order.raw;
  final orderRef = str(o, const ['orderNumber', 'soNumber', '_id', 'id']);
  final userId = idOf(c['userId']).isNotEmpty ? idOf(c['userId']) : idOf(o['userId']);
  return {
    'customerName': str(c, const ['name', 'customerName'], str(o, const ['customer'], 'Customer')),
    'phone': str(c, const ['mobile', 'phone'], str(o, const ['customerPhone'], '9999999999')),
    'email': str(c, const ['email'], str(o, const ['customerEmail'])),
    'deliveryAddress': address.isNotEmpty ? address : str(c, const ['address', 'location'], 'Site Address'),
    'location': address.isNotEmpty ? address : str(c, const ['location', 'city'], 'Tamil Nadu'),
    'quotationType': quotationType.isNotEmpty ? quotationType : (selected.length > 1 ? 'bulk' : 'single'),
    'items': [
      for (final l in selected)
        {
          'productId': l.productId.isNotEmpty ? l.productId : l.key,
          'name': l.name,
          'quantity': l.qty == 0 ? 1 : l.qty,
          'unit': l.unit.isEmpty ? 'Units' : l.unit,
          'price': l.rate,
          'specs': l.specs,
        },
    ],
    'subtotal': selected.fold<num>(0, (s, l) => s + l.amount),
    'notes': notes.isNotEmpty ? notes : 'Generated for Order $orderRef',
    'paymentMode': 'Pending',
    'paymentStatus': 'Pending',
    'customerId': str(c, const ['customerId', '_id', 'id']),
    if (userId.isNotEmpty) 'userId': userId,
  };
}

/// Opens the web's "Create Quotation — Order X" entry for [order]; calls
/// [onCreated] after the quotation RFQ is saved.
Future<void> showOrderQuotationSheet(
  BuildContext context, {
  required CustomerRecord customer,
  required OrderRecord order,
  List<RfqRecord> rfqs = const [],
  VoidCallback? onCreated,
}) async {
  final created = await showPanelSheet<bool>(
    context,
    title: 'Create Quotation — Order ${str(order.raw, const ['orderNumber', 'soNumber', '_id', 'id'])}',
    builder: (_) => OrderQuotationForm(customer: customer, order: order, rfqs: rfqs),
  );
  if (created == true) onCreated?.call();
}

class OrderQuotationForm extends StatefulWidget {
  const OrderQuotationForm({super.key, required this.customer, required this.order, this.rfqs = const []});
  final CustomerRecord customer;
  final OrderRecord order;
  final List<RfqRecord> rfqs;

  @override
  State<OrderQuotationForm> createState() => _OrderQuotationFormState();
}

class _OrderQuotationFormState extends State<OrderQuotationForm> {
  late final List<OrderQuoteLine> _lines = orderQuoteLines(widget.order, widget.rfqs);
  late String _type = _lines.length > 1 ? 'bulk' : 'single';
  late final _address = TextEditingController(text: orderQuoteAddress(widget.customer, widget.order));
  late final _notes = TextEditingController(
    text: str(
      widget.order.raw,
      const ['notes'],
      'Quotation generated for Order ${str(widget.order.raw, const ['orderNumber', '_id', 'id'])}',
    ),
  );
  bool _saving = false;

  String _orderRef() => str(widget.order.raw, const ['orderNumber', 'soNumber', '_id', 'id']);

  num get _subtotal => _lines.where((l) => l.selected).fold<num>(0, (s, l) => s + l.amount);
  int get _selectedCount => _lines.where((l) => l.selected).length;

  @override
  void dispose() {
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_selectedCount == 0) {
      showSnack(context, 'Please select at least one product to include in the quotation.');
      return;
    }
    setState(() => _saving = true);
    try {
      final body = orderQuotationPayload(
        customer: widget.customer,
        order: widget.order,
        lines: _lines,
        quotationType: _type,
        address: _address.text.trim(),
        notes: _notes.text.trim(),
      );
      final res = await CrmRecordsRepository.of(context).createRfq(body);
      if (!mounted) return;
      final number = str(
        asJson(res['rfq']),
        const ['rfqNumber'],
        str(res, const ['rfqNumber'], str(asJson(res['data']), const ['rfqNumber'], 'RFQ')),
      );
      showSnack(
        context,
        'Quotation $number created successfully for Order ${_orderRef()}! Visible in Customer RFQs tab.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final text = crmErrorText(e);
      showSnack(context, text.isEmpty ? 'Failed to create quotation entry.' : text);
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cust = widget.customer;
    final o = widget.order.raw;
    Widget info(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          Text(
            value,
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Select products from this order, customize quantities & rates, and generate a quotation entry.',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            info('Customer', cust.name),
            info('Mobile / Contact', str(cust.raw, const ['mobile', 'phone'], str(o, const ['customerPhone'], '—'))),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            info('Order Reference', _orderRef().isEmpty ? '—' : _orderRef()),
            info('Date', Fmt.date(DateTime.now())),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Products in Current Order (${_lines.length})',
          style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: () => setState(() {
                for (final l in _lines) {
                  l.selected = true;
                }
              }),
              child: const Text('Select All'),
            ),
            Text('•', style: AppFonts.panel(size: 12, color: c.textMuted)),
            TextButton(
              onPressed: () => setState(() {
                for (final l in _lines) {
                  l.selected = false;
                }
              }),
              child: const Text('Deselect All'),
            ),
          ],
        ),
        for (final (i, l) in _lines.indexed) _lineCard(i, l),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: c.actionSoft, borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Selected Products', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                    Text(
                      '$_selectedCount of ${_lines.length} items',
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Quotation Subtotal', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  Text(
                    Fmt.inr(_subtotal),
                    style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: c.action),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Quotation Type',
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in const [('single', 'Single Quotation'), ('bulk', 'Bulk Quotation')])
              ChoiceChip(
                label: Text(label),
                selected: _type == value,
                onSelected: (_) => setState(() => _type = value),
              ),
          ],
        ),
        const SizedBox(height: 12),
        PanelTextField(controller: _address, label: 'Delivery / Site Address', hint: 'e.g. Site Address, City'),
        const SizedBox(height: 10),
        PanelTextField(
          controller: _notes,
          label: 'Quotation Notes / Terms',
          hint: 'Add terms, payment milestones, or validities...',
          maxLines: 2,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c.action),
          onPressed: _saving || _selectedCount == 0 ? null : _submit,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.request_quote_outlined, size: 18),
          label: Text('Create Quotation Entry (${Fmt.inr(_subtotal)})'),
        ),
      ],
    );
  }

  Widget _lineCard(int i, OrderQuoteLine l) {
    final c = context.panel;
    final amount = l.amount;
    return Container(
      key: ValueKey('quote-line-${l.key}-$i'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(4, 6, 10, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: l.selected ? c.action : c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Checkbox(value: l.selected, onChanged: (v) => setState(() => l.selected = v ?? false)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.name,
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (l.specs.isNotEmpty) Text(l.specs, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  ],
                ),
              ),
              Text(
                l.selected && amount > 0 ? Fmt.inr(amount) : '—',
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Row(
              children: [
                Expanded(
                  child: _NumField(
                    label: 'Qty (${l.unit})',
                    value: l.qty,
                    enabled: l.selected,
                    onChanged: (v) => setState(() => l.qty = v == null || v == 0 ? 1 : (v < .01 ? .01 : v)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _NumField(
                    label: 'Rate (₹)',
                    value: l.rate,
                    enabled: l.selected,
                    onChanged: (v) => setState(() => l.rate = (v ?? 0) < 0 ? 0 : (v ?? 0)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NumField extends StatefulWidget {
  const _NumField({required this.label, required this.value, required this.enabled, required this.onChanged});
  final String label;
  final num value;
  final bool enabled;
  final ValueChanged<num?> onChanged;

  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final _ctrl = TextEditingController(text: _fmt(widget.value));

  static String _fmt(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _ctrl,
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      decoration: InputDecoration(labelText: widget.label, isDense: true),
      onChanged: (v) => widget.onChanged(num.tryParse(v)),
    );
  }
}
