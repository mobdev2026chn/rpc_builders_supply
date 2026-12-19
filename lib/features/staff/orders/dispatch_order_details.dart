import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_logic.dart';
import 'order_widgets.dart';

// "Order Details" view opened from the Dispatch Manager and Order Tracking
// rows (web component t3: status journey, amount cards, customer & site,
// dispatch fleet, vendor quotations, product breakdown and payment logs).
// It reads the order JSON the list already holds, so it works for every role
// that can open those pages.

/// `parseFloat(v)`: the leading number of a string ("100 Bags" → 100), NaN otherwise.
double jsParseFloat(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is! String) return double.nan;
  final m = RegExp(r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)').firstMatch(v);
  return m == null ? double.nan : double.parse(m.group(1)!);
}

double _round2(double v) => (v * 100).round() / 100;

double _num(dynamic v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

/// One product row of the breakdown table (quantity × base rate + GST).
class DetailLine {
  DetailLine(this.raw);
  final Json raw;

  double get quantity {
    final q = jsParseFloat(raw['quantity']);
    return q.isNaN || q == 0 ? 1 : q;
  }

  /// `price > 0 ? price : negotiatedPrice || vendorPrice || targetPrice || 0`.
  double get rate {
    final p = _num(raw['price']);
    if (p > 0) return p;
    for (final k in const ['negotiatedPrice', 'vendorPrice', 'targetPrice']) {
      final v = _num(raw[k]);
      if (v != 0) return v;
    }
    return 0;
  }

  double get gstPercent => raw['gstPercent'] != null ? _num(raw['gstPercent']) : 18;
  double get base => quantity * rate;

  double get gstAmount {
    final g = raw['gstAmount'];
    if (g != null && _num(g) > 0) return _num(g);
    return _round2(base * gstPercent / 100);
  }

  /// Item total column (falls back to the order total when the row has no rate).
  double itemTotal(double orderTotal) {
    final t = raw['itemTotal'];
    final s = t != null && _num(t) > 0 ? _num(t) : _round2(base + gstAmount);
    if (s > 0) return s;
    return rate > 0 ? _round2(base + gstAmount) : orderTotal;
  }

  String get name => str(raw, const ['name', 'productName']);
  String get specs => str(raw, const ['specs']);

  String get quantityLabel {
    final q = raw['quantity'];
    final text = jsTruthy(q) ? jsString(q) : '1';
    final unit = jsString(raw['unit']);
    return unit.isNotEmpty && !jsString(q).contains(unit) ? '$text $unit' : '$text ';
  }
}

/// Money and payment figures of the details view.
class OrderDetailsMath {
  OrderDetailsMath(this.a) {
    final rows = _rateRows;
    var sub = 0.0, gst = 0.0, tot = 0.0;
    var rates = false;
    for (final r in rows) {
      final line = DetailLine(r);
      if (line.rate > 0) rates = true;
      final base = _round2(line.quantity * line.rate);
      final g = r['gstAmount'] != null && _num(r['gstAmount']) > 0
          ? _num(r['gstAmount'])
          : _round2(base * line.gstPercent / 100);
      final t = r['itemTotal'] != null && _num(r['itemTotal']) > 0 ? _num(r['itemTotal']) : _round2(base + g);
      sub += base;
      gst += g;
      tot += t;
    }
    hasItemRates = rates;
    subtotal = rates ? _round2(sub) : _num(firstTruthy(a, const ['subtotal', 'sellingPrice']));
    totalGst = rates ? _round2(gst) : _num(a['totalGst']);
    total = rates ? _round2(tot) : _num(firstTruthy(a, const ['totalAmount', 'sellingPrice']));
    paid = a['paidAmount'] != null
        ? _num(a['paidAmount'])
        : _num(firstTruthy(a, const ['advanceAmount', 'receivedAmount']));
    balance = a['balanceAmount'] != null ? _num(a['balanceAmount']) : (total - paid).clamp(0, double.infinity);
  }

  final Json a;
  late final bool hasItemRates;
  late final double subtotal;
  late final double totalGst;
  late final double total;
  late final double paid;
  late final double balance;

  List<Json> get _rateRows {
    final items = asJsonList(a['items']);
    if (items.isNotEmpty) return items;
    return asJsonList(a['products']);
  }

  Json get _dd => asJson(a['dispatchDetails']);

  /// Rows of "Ordered Products & Material Breakdown".
  List<DetailLine> get lines {
    final rows = _rateRows;
    if (rows.isNotEmpty) return rows.map(DetailLine.new).toList();
    final listed = _dd['noOfProducts'];
    if (listed is List && listed.isNotEmpty) {
      return [
        for (var i = 0; i < listed.length; i++)
          DetailLine({'name': jsString(listed[i]), 'quantity': 1, 'unit': 'Load', 'price': i == 0 ? total : 0}),
      ];
    }
    return [
      DetailLine({
        'name': orStr(a, const ['product']).isEmpty ? 'Construction & Building Material Item' : orStr(a, const ['product']),
        'specs': orStr(a, const ['specs']),
        'quantity': firstTruthy(a, const ['quantity']) ?? '1 Load',
        'unit': orStr(a, const ['unit']).isEmpty ? 'units' : orStr(a, const ['unit']),
        'price': total,
      }),
    ];
  }

  String get personName => orStr(a, const [
    'deliveryPersonName',
    'dispatchDetails.deliveryPersonName',
    'deliveryBoy',
    'dispatchDetails.deliveryBoy',
    'collectedBy',
    'dispatchDetails.collectedBy',
  ]);

  /// "Related Payment Logs": the order's payments, or one synthetic row for a
  /// paid amount recorded without installments.
  List<Json> get paymentLogs {
    final list = asJsonList(a['payments']);
    if (list.isNotEmpty) return list;
    if (paid <= 0) return const [];
    final collector = personName.isNotEmpty
        ? personName
        : orStr(a, const ['collectedBy', 'dispatchDetails.collectedBy']);
    return [
      {
        'sno': 1,
        'date': firstTruthy(a, const ['orderDate', 'createdAt']) ?? ymd(DateTime.now()),
        'paymentMode': orStr(a, const ['paymentMode']).isEmpty ? 'Online Payment' : orStr(a, const ['paymentMode']),
        'amount': cleanNum(paid),
        'paymentStatus': balance == 0 ? 'paid' : 'partial',
        'recordedBy': 'Accounts Staff',
        'collectedBy': collector.isEmpty ? 'Staff' : collector,
      },
    ];
  }

  List<Json> get quotations {
    final top = asJsonList(a['vendorQuotations']);
    return top.isNotEmpty ? top : asJsonList(_dd['vendorQuotations']);
  }

  /// Stage index on the six-step journey (-1 when cancelled).
  int get stage {
    final s = statusKey;
    if (s == 'cancelled') return -1;
    return switch (s) {
      'pending' => 0,
      'confirmed' => 1,
      'move to dispatch' || 'moved to dispatch' || 'despatch the order' => 2,
      'dispatched' => 3,
      'out for delivery' || 'delivery' => 4,
      'delivered' => 5,
      _ => 0,
    };
  }

  String get statusKey {
    final s = a['status'];
    return jsTruthy(s) ? jsString(s).toLowerCase().trim() : 'pending';
  }

  /// Status tag (web m$e map, else the raw status).
  (String, Tone) get statusTag => switch (statusKey) {
    'pending' => ('Pending', Tone.amber),
    'confirmed' => ('Confirmed', Tone.blue),
    'move to dispatch' || 'moved to dispatch' || 'despatch the order' => ('Move to Dispatch', Tone.purple),
    'dispatched' => ('Dispatched', Tone.blue),
    'out for delivery' || 'delivery' => ('Out for Delivery', Tone.indigo),
    'delivered' => ('Delivered', Tone.emerald),
    'cancelled' => ('Cancelled', Tone.rose),
    _ => (jsTruthy(a['status']) ? jsString(a['status']) : 'Pending', Tone.slate),
  };

  /// Payment tag (waiting → approval amount; else paid / partial / pending).
  (String, Tone) get paymentTag {
    final open = asJsonList(a['pendingPayments']).where((p) => p['status'] == 'pending').toList();
    final waiting = jsString(a['paymentStatus']).toLowerCase() == 'waiting' || open.isNotEmpty;
    if (waiting) {
      final amt = open
          .where((p) => (jsTruthy(p['action']) ? jsString(p['action']) : 'add') == 'add')
          .fold<double>(0, (s, p) => s + _num(p['amount']));
      return (amt > 0 ? 'WAITING FOR APPROVAL (${Fmt.inr(cleanNum(amt))})' : 'WAITING FOR APPROVAL', Tone.orange);
    }
    final d = (jsTruthy(a['paymentStatus']) ? jsString(a['paymentStatus']) : 'pending').toLowerCase();
    if (d == 'paid') return ('PAID IN FULL', Tone.emerald);
    if (d == 'partial') return ('PARTIAL PAYMENT', Tone.amber);
    return ('PAYMENT PENDING', Tone.rose);
  }
}

const _journey = [
  ('Order Registered', 'Central Dispatch Hub'),
  ('Inventory Confirmed', 'Picking & Allocation'),
  ('Staged at Bay', 'Loaded into Vehicle'),
  ('Departed Hub', 'In Transit En Route'),
  ('Out for Delivery', 'Final Destination Leg'),
  ('Handover Complete', 'Signed by Customer'),
];

String _money(num v) => Fmt.inr(cleanNum(v));

String _webDate(dynamic v, {bool withTime = false}) {
  if (!jsTruthy(v)) return '—';
  final d = v is String ? DateTime.tryParse(v)?.toLocal() : null;
  if (d == null) return jsString(v);
  return withTime ? Fmt.dateTime(d) : Fmt.date(d);
}

/// Opens the order details for [order] (raw order JSON, or a dispatch record
/// merged with its order via [orderForDetails]).
Future<void> showOrderDetails(BuildContext context, Json order) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => OrderDetailsView(order: order)));

class OrderDetailsView extends StatelessWidget {
  const OrderDetailsView({super.key, required this.order});
  final Json order;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = order;
    final m = OrderDetailsMath(a);
    final id = jsString(firstTruthy(a, const ['orderNumber', 'id', '_id']) ?? '—');
    final so = orStr(a, const ['soNumber']);
    final rfq = orStr(a, const ['rfqNumber']);
    final customer = orStr(a, const ['customer', 'customerName']);
    final (statusLabel, statusTone) = m.statusTag;
    final (payLabel, payTone) = m.paymentTag;
    final cancelled = m.statusKey == 'cancelled';
    final stage = m.stage;

    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text('Order Details — $id', overflow: TextOverflow.ellipsis)),
flexibleSpace: const AppBarSkyline(),
        actions: [
          IconButton(
            tooltip: 'Copy Order ID',
            icon: const Icon(Icons.copy_rounded),
            onPressed: id == '—'
                ? null
                : () {
                    Clipboard.setData(ClipboardData(text: id));
                    showSnack(context, 'Copied Order ID: $id');
                  },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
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
            style: AppFonts.panel(size: 13.5, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (so.isNotEmpty) Pill('SO: $so', color: c.action, dense: true),
              if (rfq.isNotEmpty) Pill('RFQ: $rfq', color: const Color(0xFF7C3AED), dense: true),
              StatusBadge(label: statusLabel, tone: statusTone, dense: true),
              StatusBadge(label: payLabel, tone: payTone, dense: true),
            ],
          ),
          const SizedBox(height: 12),
          if (cancelled)
            NoticeBanner(
              color: c.danger,
              icon: Icons.cancel_outlined,
              title: 'Order Cancelled',
              message: [
                jsTruthy(a['cancelReason']) ? 'Reason: ${jsString(a['cancelReason'])}' : 'This order was cancelled.',
                if (jsTruthy(a['cancelledBy'])) ' (By: ${jsString(a['cancelledBy'])})',
                if (jsTruthy(a['cancelledAt'])) ' on ${_webDate(a['cancelledAt'], withTime: true)}',
              ].join(),
            )
          else
            _journeyCard(c, stage, statusLabel),
          const SizedBox(height: 12),
          _amounts(c, m, a),
          const SizedBox(height: 12),
          _customerCard(context, c, a, customer),
          const SizedBox(height: 12),
          _fleetCard(context, c, a, m),
          if (m.quotations.isNotEmpty) ...[const SizedBox(height: 12), _quotesCard(c, m.quotations)],
          const SizedBox(height: 12),
          _productsCard(c, m),
          const SizedBox(height: 12),
          _paymentsCard(c, m),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close Order Details'),
          ),
        ),
      ),
    );
  }

  Widget _title(PanelColors c, IconData icon, String text, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Icon(icon, size: 17, color: c.action),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _journeyCard(PanelColors c, int stage, String statusLabel) => PanelCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.route_outlined, size: 16, color: c.action),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Dispatch & Delivery Route Journey (Stage ${stage + 1} of 6)',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            Text(statusLabel, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.action)),
          ],
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < _journey.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < stage ? c.success : (i == stage ? c.action : c.bgMuted),
                  ),
                  child: Text(
                    i < stage ? '✓' : '${i + 1}',
                    style: AppFonts.panel(
                      size: 11,
                      weight: FontWeight.w700,
                      color: i <= stage ? Colors.white : c.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _journey[i].$1,
                    style: AppFonts.panel(
                      size: 12.5,
                      weight: i == stage ? FontWeight.w700 : FontWeight.w500,
                      color: i <= stage ? c.textPrimary : c.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _amounts(PanelColors c, OrderDetailsMath m, Json a) {
    final cards = <(String, String)>[
      if (m.subtotal > 0 && m.totalGst > 0) ...[('Base Subtotal', _money(m.subtotal)), ('Total GST', _money(m.totalGst))],
      ('Total Order Value', _money(m.total)),
      ('Paid Amount', _money(m.paid)),
      ('Balance Due', _money(m.balance)),
    ];
    final mode = orStr(a, const ['paymentMode']);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (label, value) in cards) _MiniCard(label: label, child: Text(value, style: _value(c))),
        _MiniCard(
          label: 'Payment Mode',
          child: Pill(mode.isEmpty ? 'Online Payment' : mode, color: c.info, dense: true),
        ),
      ],
    );
  }

  TextStyle _value(PanelColors c) => AppFonts.panel(size: 15, weight: FontWeight.w800, color: c.textPrimary);

  Widget _customerCard(BuildContext context, PanelColors c, Json a, String customer) {
    final phone = orStr(a, const ['customerPhone', 'phone', 'mobile']);
    final email = orStr(a, const ['customerEmail', 'email']);
    final site = orStr(a, const ['deliveryLocation', 'location', 'address']);
    final coords = asJson(firstTruthy(a, const ['dispatchDetails.coordinates', 'coordinates']));
    final hasGps = jsTruthy(coords['lat']) && jsTruthy(coords['lon']);
    final orderDate = firstTruthy(a, const ['orderDate', 'createdAt']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(c, Icons.person_outline_rounded, 'Customer & Delivery Site'),
          InfoRow('Customer Name', customer.isEmpty ? 'Customer' : customer),
          InfoRow('Phone Number', phone.isEmpty ? '—' : phone, onTap: phone.isEmpty ? null : () => callPhone(phone)),
          if (email.isNotEmpty) InfoRow('Email', email),
          InfoRow('Site Address', site.isEmpty ? '—' : site),
          if (hasGps)
            InfoRow(
              'GPS Telemetry',
              '${_jsFixed(coords['lat'], 4)}, ${_jsFixed(coords['lon'], 4)}  · OSM',
              onTap: () => launchUrl(
                Uri.parse(
                  'https://www.openstreetmap.org/?mlat=${jsString(coords['lat'])}&mlon=${jsString(coords['lon'])}'
                  '#map=16/${jsString(coords['lat'])}/${jsString(coords['lon'])}',
                ),
                mode: LaunchMode.externalApplication,
              ),
            ),
          InfoRow('Order Date', _webDate(orderDate)),
          if (jsTruthy(a['expectedDelivery'])) InfoRow('Expected Delivery', jsString(a['expectedDelivery'])),
        ],
      ),
    );
  }

  Widget _fleetCard(BuildContext context, PanelColors c, Json a, OrderDetailsMath m) {
    final vendor = orStr(a, const ['deliveryVendor', 'vendorName', 'dispatchDetails.vendorName']);
    final vehicle = orStr(a, const ['vehicle', 'vehicleNumber', 'dispatchDetails.vehicleNumber']);
    final km = orStr(a, const ['km', 'dispatchDetails.km']);
    final charge = a['deliveryCharge'] != null
        ? _num(a['deliveryCharge'])
        : _num(firstTruthy(a, const ['dispatchDetails.deliveryCharge', 'dispatchDetails.charges']));
    final personPhone = orStr(a, const [
      'deliveryPersonPhone',
      'dispatchDetails.deliveryPersonPhone',
      'deliveryBoyPhone',
    ]);
    final note = orStr(a, const ['dispatchDetails.comments', 'comments']);
    final origin = orStr(a, const ['dispatchDetails.fromAddress', 'fromAddress']);
    final proof = orStr(a, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']);
    final proofAt = firstTruthy(a, const ['deliveryProofUploadedAt', 'dispatchDetails.deliveryProofUploadedAt']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(c, Icons.local_shipping_outlined, 'Dispatch Fleet & Telemetry'),
          InfoRow('Carrier Fleet / Vendor', vendor.isEmpty ? 'Pending Dispatch Assignment' : vendor),
          if (origin.isNotEmpty) InfoRow('Origin / Plant', origin),
          InfoRow('Vehicle Number', vehicle.isEmpty ? '—' : vehicle),
          if (km.isNotEmpty) InfoRow('Distance / Transit KM', km),
          if (charge > 0) InfoRow('Negotiated Delivery Charge', _money(charge)),
          if (m.personName.isNotEmpty) InfoRow('Delivery Person', m.personName),
          if (personPhone.isNotEmpty)
            InfoRow('Delivery Person Phone', personPhone, onTap: () => callPhone(personPhone)),
          if (note.isNotEmpty) InfoRow('Dispatch Note', note),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Proof of Delivery (POD):',
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
                ),
              ),
              proof.isNotEmpty
                  ? const StatusBadge(label: 'Uploaded', tone: Tone.emerald, dense: true)
                  : const StatusBadge(label: 'Pending Upload', tone: Tone.slate, dense: true),
            ],
          ),
          const SizedBox(height: 6),
          if (proof.isNotEmpty)
            Row(
              children: [
                ProofThumb(url: proof, size: 60),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Delivery Proof Verified',
                        style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.success),
                      ),
                      Text(
                        'Click image to view in full screen',
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                      if (proofAt != null)
                        Text(
                          _webDate(proofAt, withTime: true),
                          style: AppFonts.panel(size: 11.5, color: c.textMuted),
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
        ],
      ),
    );
  }

  Widget _quotesCard(PanelColors c, List<Json> quotes) => PanelCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(c, Icons.handshake_outlined, 'Vendor Quotation & Rate Negotiations (${quotes.length})'),
        for (var i = 0; i < quotes.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Text('${i + 1}', style: AppFonts.panel(size: 12, color: c.textMuted)),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            jsString(quotes[i]['vendorName']),
                            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          if (quotes[i]['isSelected'] == true) Pill('ASSIGNED', color: c.action, dense: true),
                        ],
                      ),
                      Text(
                        jsTruthy(quotes[i]['phone']) ? jsString(quotes[i]['phone']) : '—',
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(_money(_num(quotes[i]['amount'])), style: _value(c).copyWith(fontSize: 13.5)),
                    quotes[i]['isSelected'] == true
                        ? const StatusBadge(label: 'Assigned', tone: Tone.emerald, dense: true)
                        : const StatusBadge(label: 'Quoted', tone: Tone.slate, dense: true),
                  ],
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _productsCard(PanelColors c, OrderDetailsMath m) {
    final lines = m.lines;
    final fallbackName = orStr(m.a, const ['product']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(
            c,
            Icons.inventory_2_outlined,
            'Ordered Products & Material Breakdown',
            trailing: Text('Total Items: ${lines.length}', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          ),
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) Divider(height: 14, color: c.border),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  child: Text('${i + 1}', style: AppFonts.panel(size: 12, color: c.textMuted)),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lines[i].name.isNotEmpty ? lines[i].name : (fallbackName.isEmpty ? '—' : fallbackName),
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      if (lines[i].specs.isNotEmpty)
                        Text(lines[i].specs, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Pill(lines[i].quantityLabel.trim(), color: c.action, dense: true),
                          Text(
                            'Unit ${_money(lines[i].rate)}',
                            style: AppFonts.panel(size: 12, color: c.textSecondary),
                          ),
                          Text(
                            'GST ${_money(lines[i].gstAmount)} (${cleanNum(lines[i].gstPercent)}% GST)',
                            style: AppFonts.panel(size: 12, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Text(
                  _money(lines[i].itemTotal(m.total)),
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w800, color: c.textPrimary),
                ),
              ],
            ),
          ],
          Divider(height: 18, color: c.border),
          if (m.subtotal > 0 && m.totalGst > 0) ...[
            MoneyLine('Taxable Base Subtotal:', m.subtotal),
            MoneyLine('Total GST:', m.totalGst),
          ],
          MoneyLine('Total Order Value:', m.total, bold: true),
        ],
      ),
    );
  }

  Widget _paymentsCard(PanelColors c, OrderDetailsMath m) {
    final logs = m.paymentLogs;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(c, Icons.receipt_long_outlined, 'Related Payment Logs (${logs.length})'),
          if (logs.isEmpty)
            Text(
              'No payment transactions recorded for this order yet.',
              style: AppFonts.panel(size: 12.5, color: c.textMuted),
            ),
          for (var i = 0; i < logs.length; i++) ...[
            if (i > 0) Divider(height: 14, color: c.border),
            _paymentRow(c, logs[i], i, m.total),
          ],
        ],
      ),
    );
  }

  Widget _paymentRow(PanelColors c, Json p, int index, double total) {
    final status = (jsTruthy(p['paymentStatus']) ? jsString(p['paymentStatus']) : 'partial').toLowerCase();
    final tone = status == 'paid' ? Tone.emerald : (status == 'partial' ? Tone.amber : Tone.slate);
    final paidSoFar = p.containsKey('paidAmount') ? _num(p['paidAmount']) : _num(p['amount']);
    final balance = p.containsKey('balanceAmount')
        ? _num(p['balanceAmount'])
        : (total - _num(firstTruthy(p, const ['paidAmount', 'amount']))).clamp(0, double.infinity);
    final time = orStr(p, const ['time', 'paymentTime']);
    final collected = orStr(p, const ['collectedBy']);
    final recorded = orStr(p, const ['recordedBy']);
    final mode = orStr(p, const ['paymentMode']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '#${jsTruthy(p['sno']) ? jsString(p['sno']) : index + 1}',
              style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textMuted),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                [_webDate(firstTruthy(p, const ['date', 'paymentDate'])), if (time.isNotEmpty) time].join(' · '),
                style: AppFonts.panel(size: 12.5, color: c.textSecondary),
              ),
            ),
            Pill(mode.isEmpty ? 'Online' : mode, color: c.info, dense: true),
            const SizedBox(width: 6),
            StatusBadge(label: status, tone: tone, dense: true),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(child: MiniStat(label: 'Amount', value: _money(_num(p['amount'])))),
            Expanded(child: MiniStat(label: 'Paid So Far', value: _money(paidSoFar))),
            Expanded(child: MiniStat(label: 'Balance', value: _money(balance))),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '${recorded.isEmpty ? 'Staff' : recorded}${collected.isNotEmpty ? ' (Collected: $collected)' : ''}',
          style: AppFonts.panel(size: 11.5, color: c.textMuted),
        ),
      ],
    );
  }
}

String _jsFixed(dynamic v, int digits) {
  final n = jsNumber(v);
  return n.isNaN ? 'NaN' : n.toStringAsFixed(digits);
}

class _MiniCard extends StatelessWidget {
  const _MiniCard({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return SizedBox(
      width: (MediaQuery.sizeOf(context).width - 36) / 2,
      child: PanelCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            const SizedBox(height: 4),
            child,
          ],
        ),
      ),
    );
  }
}

/// Call icon used next to phone numbers in the dispatch lists.
class PhoneLink extends StatelessWidget {
  const PhoneLink(this.phone, {super.key, this.color});
  final String phone;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: () => callPhone(phone),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(RpcIcons.call, size: 13, color: color ?? c.success),
          const SizedBox(width: 3),
          Text(phone, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: color ?? c.primary)),
        ],
      ),
    );
  }
}
