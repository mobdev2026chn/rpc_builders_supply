import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../widgets/common.dart';
import '../orders/order_widgets.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'payment_calc.dart';

// The live panel's "Order Details" modal (`t3`), opened by "Product Details"
// on Payment Details (and from the order list, dispatch and tracking pages).

/// Status tag of the modal (`m$e`), keyed by the raw lower-cased status.
(String, Tone) orderModalStatus(Json raw) {
  final s = jsStr(raw, const ['status']).toLowerCase().trim();
  final key = s.isEmpty ? 'pending' : s;
  return switch (key) {
    'pending' => ('Pending', Tone.amber),
    'confirmed' => ('Confirmed', Tone.blue),
    'move to dispatch' || 'moved to dispatch' || 'despatch the order' => ('Move to Dispatch', Tone.purple),
    'dispatched' => ('Dispatched', Tone.blue),
    'out for delivery' || 'delivery' => ('Out for Delivery', Tone.indigo),
    'delivered' => ('Delivered', Tone.emerald),
    'cancelled' => ('Cancelled', Tone.rose),
    _ => (jsStr(raw, const ['status']).isEmpty ? 'Pending' : jsStr(raw, const ['status']), Tone.slate),
  };
}

/// Payment tag of the modal: waiting (with the amount waiting), else the raw
/// payment status.
(String, Tone) orderModalPayment(Order o) {
  if (o.awaitingApproval) {
    final waiting = asJsonList(o.raw['pendingPayments'])
        .where((r) => r['status'] == 'pending' && (jsStr(r, const ['action']).isEmpty ? 'add' : jsStr(r, const ['action'])) == 'add')
        .fold<num>(0, (s, r) => s + jsNum(r['amount']));
    return (waiting > 0 ? 'WAITING FOR APPROVAL (${inrLocale(waiting)})' : 'WAITING FOR APPROVAL', Tone.orange);
  }
  return switch ('${o.raw['paymentStatus'] ?? 'pending'}'.toLowerCase()) {
    'paid' => ('PAID IN FULL', Tone.emerald),
    'partial' => ('PARTIAL PAYMENT', Tone.amber),
    _ => ('PAYMENT PENDING', Tone.rose),
  };
}

/// Stage of the six-step route journey, -1 when cancelled.
int orderModalStage(Json raw) {
  final s = jsStr(raw, const ['status']).toLowerCase().trim();
  return switch (s.isEmpty ? 'pending' : s) {
    'cancelled' => -1,
    'pending' => 0,
    'confirmed' => 1,
    'move to dispatch' || 'moved to dispatch' || 'despatch the order' => 2,
    'dispatched' => 3,
    'out for delivery' || 'delivery' => 4,
    'delivered' => 5,
    _ => 0,
  };
}

const orderModalStages = [
  'Order Registered',
  'Inventory Confirmed',
  'Staged at Bay',
  'Departed Hub',
  'Out for Delivery',
  'Handover Complete',
];

num _round2(num v) => (v * 100).round() / 100;

/// `parseFloat(quantity) || 1`.
num _qty(dynamic v) {
  final m = RegExp(r'^\s*[-+]?(\d+\.?\d*|\.\d+)').firstMatch('${v ?? ''}');
  final n = m == null ? 0 : (num.tryParse(m.group(0)!.trim()) ?? 0);
  return n == 0 ? 1 : n;
}

/// One product line of "Ordered Products & Material Breakdown".
class OrderModalItem {
  OrderModalItem(this.raw, this.orderTotal);
  final Json raw;
  final num orderTotal;

  num get qty => _qty(raw['quantity']);

  /// `price > 0 ? price : negotiatedPrice || vendorPrice || targetPrice || 0`.
  num get unitPrice {
    final p = jsNum(raw['price']);
    return p > 0 ? p : jsNum(jsOr(raw, const ['negotiatedPrice', 'vendorPrice', 'targetPrice']));
  }

  num get gstPercent => raw['gstPercent'] != null ? jsNum(raw['gstPercent']) : 18;
  num get base => _round2(qty * unitPrice);

  num get gstAmount {
    final g = jsNum(raw['gstAmount']);
    return g > 0 ? g : _round2(base * gstPercent / 100);
  }

  num get computedTotal {
    final t = jsNum(raw['itemTotal']);
    return t > 0 ? t : _round2(base + gstAmount);
  }

  /// The "GST Rate & Tax" column (on the unrounded base).
  num get shownGst {
    final g = jsNum(raw['gstAmount']);
    return g > 0 ? g : _round2(qty * unitPrice * gstPercent / 100);
  }

  /// The Item Total column (falls back to the order total when unpriced).
  num get shownTotal {
    final t = jsNum(raw['itemTotal']) > 0 ? jsNum(raw['itemTotal']) : _round2(qty * unitPrice + shownGst);
    if (t > 0) return t;
    return unitPrice > 0 ? _round2(qty * unitPrice + shownGst) : orderTotal;
  }

  String get gstLabel => gstPercent % 1 == 0 ? '${gstPercent.toInt()}' : '$gstPercent';

  String get name {
    final n = jsStr(raw, const ['name', 'productName']);
    return n.isEmpty ? '—' : n;
  }

  String get specs => jsStr(raw, const ['specs']);

  String get quantityLabel {
    final q = jsTruthy(raw['quantity']) ? '${raw['quantity']}' : '1';
    final unit = jsStr(raw, const ['unit']);
    return unit.isNotEmpty && !q.contains(unit) ? '$q $unit' : '$q ';
  }
}

/// Figures of the modal (`m` / `v` / `y` in `t3`).
class OrderModalFigures {
  OrderModalFigures(Order o) {
    final raw = o.raw;
    final lines = _source(raw);
    var hasRates = false;
    num sub = 0, gst = 0, tot = 0;
    for (final l in lines) {
      final item = OrderModalItem(l, 0);
      if (item.unitPrice > 0) hasRates = true;
      sub += item.base;
      gst += item.gstAmount;
      tot += item.computedTotal;
    }
    subtotal = hasRates ? _round2(sub) : jsNum(jsOr(raw, const ['subtotal', 'sellingPrice']));
    totalGst = hasRates ? _round2(gst) : jsNum(raw['totalGst']);
    total = hasRates ? _round2(tot) : jsNum(jsOr(raw, const ['totalAmount', 'sellingPrice']));
    paid = raw['paidAmount'] != null
        ? jsNum(raw['paidAmount'])
        : jsNum(jsOr(raw, const ['advanceAmount', 'receivedAmount']));
    balance = raw['balanceAmount'] != null ? jsNum(raw['balanceAmount']) : math.max(0, total - paid);
  }

  static List<Json> _source(Json raw) {
    final items = asJsonList(raw['items']);
    if (items.isNotEmpty) return items;
    return asJsonList(raw['products']);
  }

  late final num subtotal;
  late final num totalGst;
  late final num total;
  late final num paid;
  late final num balance;
}

/// Product lines shown: items, products, dispatch product names or one line
/// built from the order summary.
List<OrderModalItem> orderModalItems(Order o, num total) {
  final raw = o.raw;
  final items = asJsonList(raw['items']);
  if (items.isNotEmpty) return [for (final i in items) OrderModalItem(i, total)];
  final products = asJsonList(raw['products']);
  if (products.isNotEmpty) return [for (final p in products) OrderModalItem(p, total)];
  final names = pick(raw, 'dispatchDetails.noOfProducts');
  if (names is List && names.isNotEmpty) {
    return [
      for (var i = 0; i < names.length; i++)
        OrderModalItem({'name': '${names[i]}', 'quantity': 1, 'unit': 'Load', 'price': i == 0 ? total : 0}, total),
    ];
  }
  return [
    OrderModalItem({
      'name': jsStr(raw, const ['product']).isEmpty ? 'Construction & Building Material Item' : jsStr(raw, const ['product']),
      'specs': jsStr(raw, const ['specs']),
      'quantity': jsTruthy(raw['quantity']) ? raw['quantity'] : '1 Load',
      'unit': jsStr(raw, const ['unit']).isEmpty ? 'units' : jsStr(raw, const ['unit']),
      'price': total,
    }, total),
  ];
}

/// Payment logs shown: the order's payments, else one synthetic line for the
/// paid amount.
List<Json> orderModalPayments(Order o, OrderModalFigures f, String collector) {
  final payments = asJsonList(o.raw['payments']);
  if (payments.isNotEmpty) return payments;
  if (f.paid <= 0) return const [];
  return [
    {
      'sno': 1,
      'date': jsStr(o.raw, const ['orderDate', 'createdAt']).isEmpty
          ? DateFormat('yyyy-MM-dd').format(DateTime.now())
          : jsStr(o.raw, const ['orderDate', 'createdAt']),
      'paymentMode': jsStr(o.raw, const ['paymentMode']).isEmpty ? 'Online Payment' : jsStr(o.raw, const ['paymentMode']),
      'amount': f.paid,
      'paymentStatus': f.balance == 0 ? 'paid' : 'partial',
      'recordedBy': 'Accounts Staff',
      'collectedBy': collector.isEmpty ? 'Staff' : collector,
    },
  ];
}

/// Opens the order details sheet for [order].
Future<void> showOrderDetailsSheet(BuildContext context, Order order) {
  final ref = jsStr(order.raw, const ['orderNumber', 'id', '_id']);
  return showPanelSheet<void>(
    context,
    title: 'Order Details — ${ref.isEmpty ? '—' : ref}',
    builder: (_) => OrderDetailsView(order: order),
  );
}

/// Body of the order details sheet.
class OrderDetailsView extends StatelessWidget {
  const OrderDetailsView({super.key, required this.order});
  final Order order;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order;
    final a = o.raw;
    final f = OrderModalFigures(o);
    final (statusLabel, statusTone) = orderModalStatus(a);
    final (payLabel, payTone) = orderModalPayment(o);
    final stage = orderModalStage(a);
    final so = jsStr(a, const ['soNumber']);
    final rfq = jsStr(a, const ['rfqNumber']);
    final ref = jsStr(a, const ['orderNumber', 'id', '_id']);
    final customer = jsStr(a, const ['customer', 'customerName']);
    final phone = jsStr(a, const ['customerPhone', 'phone', 'mobile']);
    final email = jsStr(a, const ['customerEmail', 'email']);
    final site = jsStr(a, const ['deliveryLocation', 'location', 'address']);
    final vendor = jsStr(a, const ['deliveryVendor', 'vendorName', 'dispatchDetails.vendorName']);
    final vehicle = jsStr(a, const ['vehicle', 'vehicleNumber', 'dispatchDetails.vehicleNumber']);
    final km = jsStr(a, const ['km', 'dispatchDetails.km']);
    final charge = a['deliveryCharge'] != null
        ? jsNum(a['deliveryCharge'])
        : jsNum(jsOr(a, const ['dispatchDetails.deliveryCharge', 'dispatchDetails.charges']));
    final person = jsStr(a, const [
      'deliveryPersonName',
      'dispatchDetails.deliveryPersonName',
      'deliveryBoy',
      'dispatchDetails.deliveryBoy',
      'collectedBy',
      'dispatchDetails.collectedBy',
    ]);
    final personPhone = jsStr(a, const ['deliveryPersonPhone', 'dispatchDetails.deliveryPersonPhone', 'deliveryBoyPhone']);
    final collector = person.isNotEmpty ? person : jsStr(a, const ['collectedBy', 'dispatchDetails.collectedBy']);
    final note = jsStr(a, const ['dispatchDetails.comments', 'comments']);
    final coords = asJson(jsOr(a, const ['dispatchDetails.coordinates', 'coordinates']));
    final lat = coords['lat'], lon = coords['lon'];
    final from = jsStr(a, const ['dispatchDetails.fromAddress', 'fromAddress']);
    final proof = jsStr(a, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']);
    final proofAt = dateOrNull(a, const ['deliveryProofUploadedAt', 'dispatchDetails.deliveryProofUploadedAt']);
    final orderDate = dateOrNull(a, const ['orderDate']) ?? dateOrNull(a, const ['createdAt']);
    final quotes = asJsonList(a['vendorQuotations']).isNotEmpty
        ? asJsonList(a['vendorQuotations'])
        : asJsonList(pick(a, 'dispatchDetails.vendorQuotations'));
    final items = orderModalItems(o, f.total);
    final logs = orderModalPayments(o, f, collector);
    final showGst = f.subtotal > 0 && f.totalGst > 0;

    Widget section(String title, IconData icon, List<Widget> children, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FormSection(title: title, icon: icon, trailing: trailing, spacing: 6, children: children),
    );

    Widget kv(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(label, style: AppFonts.panel(size: 12, color: c.textMuted)),
          ),
          Expanded(child: value),
        ],
      ),
    );

    Text value(String v, {bool strong = false, Color? color}) => Text(
      v,
      style: AppFonts.panel(
        size: 12.5,
        weight: strong ? FontWeight.w700 : FontWeight.w500,
        color: color ?? c.textPrimary,
      ),
    );

    Widget tel(String p) => InkWell(onTap: () => callPhone(p), child: value(p, color: c.success));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (so.isNotEmpty) StatusBadge(label: 'SO: $so', tone: Tone.orange, dense: true),
            if (rfq.isNotEmpty) StatusBadge(label: 'RFQ: $rfq', tone: Tone.purple, dense: true),
            StatusBadge(label: statusLabel, tone: statusTone, dense: true),
            StatusBadge(label: payLabel, tone: payTone, dense: true),
            if (ref.isNotEmpty)
              IconButton(
                tooltip: 'Copy Order ID',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: ref));
                  showSnack(context, 'Copied Order ID: $ref');
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            text: 'Customer: ',
            children: [
              TextSpan(
                text: customer.isEmpty ? 'Customer' : customer,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          style: AppFonts.panel(size: 13, color: c.textSecondary),
        ),
        const SizedBox(height: 12),
        if (stage < 0)
          NoticeBanner(
            color: c.danger,
            icon: Icons.cancel_outlined,
            title: 'Order Cancelled',
            message: [
              jsStr(a, const ['cancelReason']).isNotEmpty
                  ? 'Reason: ${jsStr(a, const ['cancelReason'])}'
                  : 'This order was cancelled.',
              if (jsStr(a, const ['cancelledBy']).isNotEmpty) ' (By: ${jsStr(a, const ['cancelledBy'])})',
              if (dateOrNull(a, const ['cancelledAt']) != null)
                ' on ${DateFormat('dd MMM yyyy, hh:mm a').format(dateOrNull(a, const ['cancelledAt'])!)}',
            ].join(),
          )
        else
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Dispatch & Delivery Route Journey (Stage ${stage + 1} of 6)',
                        style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    Text(statusLabel, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.action)),
                  ],
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < orderModalStages.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 10,
                          backgroundColor: i <= stage ? c.action : c.border,
                          child: Text(
                            i < stage ? '✓' : '${i + 1}',
                            style: AppFonts.panel(
                              size: 10,
                              weight: FontWeight.w700,
                              color: i <= stage ? Colors.white : c.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          orderModalStages[i],
                          style: AppFonts.panel(
                            size: 12,
                            weight: i == stage ? FontWeight.w700 : FontWeight.w500,
                            color: i <= stage ? c.textPrimary : c.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (showGst) ...[
              _Kpi('Base Subtotal', inrLocale(f.subtotal)),
              _Kpi('Total GST', inrLocale(f.totalGst)),
            ],
            _Kpi('Total Order Value', inrLocale(f.total)),
            _Kpi('Paid Amount', inrLocale(f.paid)),
            _Kpi('Balance Due', inrLocale(f.balance)),
            _Kpi(
              'Payment Mode',
              jsStr(a, const ['paymentMode']).isEmpty ? 'Online Payment' : jsStr(a, const ['paymentMode']),
            ),
          ],
        ),
        section('Customer & Delivery Site', Icons.person_outline_rounded, [
          kv('Customer Name:', value(customer.isEmpty ? 'Customer' : customer, strong: true)),
          kv('Phone Number:', phone.isEmpty ? value('—') : tel(phone)),
          if (email.isNotEmpty) kv('Email:', value(email)),
          kv('Site Address:', value(site.isEmpty ? '—' : site)),
          if (jsTruthy(lat) && jsTruthy(lon))
            kv(
              'GPS Telemetry:',
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(
                    label: '${jsNum(lat).toStringAsFixed(4)}, ${jsNum(lon).toStringAsFixed(4)}',
                    tone: Tone.cyan,
                    dense: true,
                  ),
                  InkWell(
                    onTap: () => openFileUrl(
                      context,
                      'https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=16/$lat/$lon',
                    ),
                    child: value(' OSM', color: c.info),
                  ),
                ],
              ),
            ),
          kv('Order Date:', value(orderDate == null ? '—' : DateFormat('dd MMM yyyy').format(orderDate))),
          if (jsStr(a, const ['expectedDelivery']).isNotEmpty)
            kv('Expected Delivery:', value(jsStr(a, const ['expectedDelivery']))),
        ]),
        section('Dispatch Fleet & Telemetry', Icons.local_shipping_outlined, [
          kv(
            'Carrier Fleet / Vendor:',
            vendor.isEmpty
                ? value('Pending Dispatch Assignment', color: c.textMuted)
                : Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: StatusBadge(label: vendor, tone: Tone.orange, dense: true),
                    ),
                  ),
          ),
          if (from.isNotEmpty) kv('Origin / Plant:', value(from)),
          kv('Vehicle Number:', value(vehicle.isEmpty ? '—' : vehicle, strong: true)),
          if (km.isNotEmpty) kv('Distance / Transit KM:', value(km)),
          if (charge > 0) kv('Negotiated Delivery Charge:', value(inrLocale(charge), strong: true)),
          if (person.isNotEmpty) kv('Delivery Person:', value(person, strong: true)),
          if (personPhone.isNotEmpty) kv('Delivery Person Phone:', tel(personPhone)),
          if (note.isNotEmpty) kv('Dispatch Note:', value(note)),
          kv(
            'Proof of Delivery (POD):',
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: StatusBadge(
                  label: proof.isNotEmpty ? 'Uploaded' : 'Pending Upload',
                  tone: proof.isNotEmpty ? Tone.emerald : Tone.slate,
                  dense: true,
                ),
              ),
            ),
          ),
          if (proof.isNotEmpty)
            Row(
              children: [
                ProofThumb(url: proof, size: 60),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      value('Delivery Proof Verified', strong: true, color: c.success),
                      Text(
                        'Tap image to view in full screen',
                        style: AppFonts.panel(size: 11, color: c.textMuted),
                      ),
                      if (proofAt != null)
                        Text(
                          DateFormat('dd MMM yyyy, hh:mm a').format(proofAt),
                          style: AppFonts.panel(size: 11, color: c.textMuted),
                        ),
                    ],
                  ),
                ),
              ],
            )
          else
            Text(
              'No delivery proof image uploaded yet for this order.',
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
        ]),
        if (quotes.isNotEmpty)
          section('Vendor Quotation & Rate Negotiations (${quotes.length})', Icons.storefront_outlined, [
            for (var i = 0; i < quotes.length; i++) _quoteRow(context, i, quotes[i]),
          ]),
        section(
          'Ordered Products & Material Breakdown',
          Icons.inventory_2_outlined,
          [
            for (var i = 0; i < items.length; i++) _itemRow(context, i, items[i], a),
            const Divider(height: 14),
            if (showGst) ...[
              _sumRow(context, 'Taxable Base Subtotal:', inrLocale(f.subtotal)),
              _sumRow(context, 'Total GST:', inrLocale(f.totalGst)),
            ],
            _sumRow(context, 'Total Order Value:', inrLocale(f.total), strong: true),
          ],
          trailing: Text('Total Items: ${items.length}', style: AppFonts.panel(size: 12, color: c.textMuted)),
        ),
        section('Related Payment Logs (${logs.length})', Icons.currency_rupee_rounded, [
          if (logs.isEmpty)
            Text(
              'No payment transactions recorded for this order yet.',
              style: AppFonts.panel(size: 12.5, color: c.textMuted),
            )
          else
            for (var i = 0; i < logs.length; i++) _logRow(context, i, logs[i], f.total),
        ]),
        const SizedBox(height: 14),
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close Order Details')),
      ],
    );
  }

  Widget _quoteRow(BuildContext context, int i, Json q) {
    final c = context.panel;
    final selected = q['isSelected'] == true;
    final phone = jsStr(q, const ['phone']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text('${i + 1}', style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    Text(
                      jsStr(q, const ['vendorName']),
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (selected) const StatusBadge(label: 'ASSIGNED', tone: Tone.orange, dense: true),
                  ],
                ),
                Text(phone.isEmpty ? '—' : phone, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                inrLocale(jsNum(q['amount'])),
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
              StatusBadge(
                label: selected ? 'Assigned' : 'Quoted',
                tone: selected ? Tone.emerald : Tone.slate,
                icon: selected ? Icons.check_circle_outline_rounded : null,
                dense: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _itemRow(BuildContext context, int i, OrderModalItem item, Json order) {
    final c = context.panel;
    final name = item.name == '—' && jsStr(order, const ['product']).isNotEmpty
        ? jsStr(order, const ['product'])
        : item.name;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${i + 1}', style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary)),
                if (item.specs.isNotEmpty)
                  Text(item.specs, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(label: item.quantityLabel.trim(), tone: Tone.orange, dense: true),
                    Text(
                      '${inrLocale(item.unitPrice)} base',
                      style: AppFonts.panel(size: 11.5, color: c.textSecondary),
                    ),
                    Text(
                      'GST ${inrLocale(item.shownGst)} (${item.gstLabel}% GST)',
                      style: AppFonts.panel(size: 11.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Text(
            inrLocale(item.shownTotal),
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _sumRow(BuildContext context, String label, String v, {bool strong = false}) {
    final c = context.panel;
    return Row(
      children: [
        Expanded(
          child: Text(label, textAlign: TextAlign.right, style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
        ),
        const SizedBox(width: 12),
        Text(
          v,
          style: AppFonts.panel(size: 13, weight: strong ? FontWeight.w800 : FontWeight.w600, color: c.textPrimary),
        ),
      ],
    );
  }

  Widget _logRow(BuildContext context, int i, Json p, num total) {
    final c = context.panel;
    final date = dateOrNull(p, const ['date']) ?? dateOrNull(p, const ['paymentDate']);
    final time = jsStr(p, const ['time', 'paymentTime']);
    final amount = jsNum(p['amount']);
    final soFar = p.containsKey('paidAmount') ? jsNum(p['paidAmount']) : amount;
    final balance = p.containsKey('balanceAmount')
        ? jsNum(p['balanceAmount'])
        : math.max(0, total - jsNum(jsOr(p, const ['paidAmount', 'amount'])));
    final status = (jsStr(p, const ['paymentStatus']).isEmpty ? 'partial' : jsStr(p, const ['paymentStatus']))
        .toLowerCase();
    final recorded = jsStr(p, const ['recordedBy']).isEmpty ? 'Staff' : jsStr(p, const ['recordedBy']);
    final collected = jsStr(p, const ['collectedBy']);
    final mode = jsStr(p, const ['paymentMode']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${jsTruthy(p['sno']) ? p['sno'] : i + 1}',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
              const SizedBox(width: 10),
              Text(
                inrLocale(amount),
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w800, color: c.textPrimary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: StatusBadge(label: mode.isEmpty ? 'Online' : mode, tone: Tone.blue, dense: true),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusBadge(
                label: status,
                tone: switch (status) {
                  'paid' => Tone.emerald,
                  'partial' => Tone.amber,
                  _ => Tone.slate,
                },
                dense: true,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 18, top: 2),
            child: Text(
              [
                date == null ? '—' : DateFormat('dd MMM yyyy').format(date),
                if (time.isNotEmpty) time,
                'Paid So Far ${inrLocale(soFar)}',
                'Balance ${inrLocale(balance)}',
                '$recorded${collected.isNotEmpty ? ' (Collected: $collected)' : ''}',
              ].join(' · '),
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      width: 150,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppFonts.panel(size: 14.5, weight: FontWeight.w800, color: c.textPrimary)),
          ),
        ],
      ),
    );
  }
}
