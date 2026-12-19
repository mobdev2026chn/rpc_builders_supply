import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../payments/payment_calc.dart' show inrLocale;
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_logic.dart' show firstTruthy, jsNumber, jsString, jsTruthy, orStr;
import 'dispatch_order_details.dart' show showOrderDetails;
import 'order_widgets.dart';
import 'orders_repository.dart';

// Order detail page of the live web panel (component T6, route
// erp/orders/detail/:id): a read-only view of one order with the journey
// stepper, the money summary, customer / dispatch cards, vendor quotations,
// the product breakdown and the payment logs.

/// `w6`: `₹${Number(e || 0).toLocaleString('en-IN')}`.
String _inr(dynamic v) {
  final n = jsNumber(v);
  return inrLocale(n.isNaN ? 0 : n);
}

String _day(dynamic v, {bool time = false}) {
  final d = DateTime.tryParse(jsString(v));
  if (d == null) return '—';
  final local = jsString(v).length <= 10 ? d : d.toLocal();
  return DateFormat(time ? 'dd MMM yyyy, hh:mm a' : 'dd MMM yyyy').format(local);
}

double _num(dynamic v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

/// The figures and fallbacks the web page derives from the order.
class OrderDetailView {
  OrderDetailView(this.raw);
  final Json raw;

  Json get _dd => asJson(raw['dispatchDetails']);

  /// Header id: `orderNumber || id || _id`.
  String titleId(String routeId) => orStr(raw, const ['orderNumber', 'id', '_id']).ifEmpty(routeId.ifEmpty('—'));
  String get soNumber => orStr(raw, const ['soNumber']);

  /// `t0e(status)`.
  String get statusKey => jsTruthy(raw['status']) ? jsString(raw['status']).toLowerCase().trim() : 'pending';

  /// `e0e[status]` → (label, tone); unknown statuses keep their text.
  (String, Tone) get statusTag => switch (statusKey) {
    'pending' => ('Pending', Tone.amber),
    'confirmed' => ('Confirmed', Tone.blue),
    'move to dispatch' || 'moved to dispatch' || 'despatch the order' => ('Move to Dispatch', Tone.purple),
    'dispatched' => ('Dispatched', Tone.blue),
    'out for delivery' || 'delivery' => ('Out for Delivery', Tone.indigo),
    'delivered' => ('Delivered', Tone.emerald),
    'cancelled' => ('Cancelled', Tone.rose),
    _ => (jsTruthy(raw['status']) ? jsString(raw['status']) : 'Pending', Tone.slate),
  };

  List<Json> get _pendingRequests =>
      asJsonList(raw['pendingPayments']).where((r) => r['status'] == 'pending').toList();

  /// Payment tag: waiting (`v2` / `b2`), paid, partial or pending.
  (String, Tone) get paymentTag {
    final v = jsString(firstTruthy(raw, const ['paymentStatus']) ?? 'pending').toLowerCase();
    if (v == 'waiting' || _pendingRequests.isNotEmpty) {
      final amount = _pendingRequests
          .where((r) => (jsTruthy(r['action']) ? jsString(r['action']) : 'add') == 'add')
          .fold<double>(0, (s, r) => s + _num(r['amount']));
      return (amount > 0 ? 'WAITING FOR APPROVAL (${_inr(amount)})' : 'WAITING FOR APPROVAL', Tone.orange);
    }
    if (v == 'paid') return ('PAID IN FULL', Tone.emerald);
    if (v == 'partial') return ('PARTIAL PAYMENT', Tone.amber);
    return ('PAYMENT PENDING', Tone.rose);
  }

  double get total => _num(firstTruthy(raw, const ['totalAmount', 'sellingPrice']));
  double get paid =>
      raw['paidAmount'] != null ? _num(raw['paidAmount']) : _num(firstTruthy(raw, const ['advanceAmount', 'receivedAmount']));
  double get balance => raw['balanceAmount'] != null ? _num(raw['balanceAmount']) : math.max(0, total - paid);
  double get credit => _num(raw['creditAmount']);
  double get creditSettled => _num(raw['creditSettledAmount']);
  double get creditOut => math.max(0, credit - creditSettled);

  String get phone => orStr(raw, const ['customerPhone', 'phone', 'mobile']);
  String get email => orStr(raw, const ['customerEmail', 'email']);
  String get customer => orStr(raw, const ['customer', 'customerName']).ifEmpty('Customer');
  String get site => orStr(raw, const ['deliveryLocation', 'location', 'address']).ifEmpty('—');
  String get registered => jsTruthy(raw['orderDate'])
      ? _day(raw['orderDate'])
      : (jsTruthy(raw['createdAt']) ? _day(raw['createdAt']) : '—');
  String get expectedDelivery => orStr(raw, const ['expectedDelivery']);
  String get paymentMode => orStr(raw, const ['paymentMode']).ifEmpty('Online Payment');

  String get vendor => orStr(raw, const ['deliveryVendor', 'vendorName', 'dispatchDetails.vendorName']);
  String get vehicle => orStr(raw, const ['vehicle', 'vehicleNumber', 'dispatchDetails.vehicleNumber']);
  String get km => orStr(raw, const ['km', 'dispatchDetails.km']);
  double get deliveryCharge => raw['deliveryCharge'] != null
      ? _num(raw['deliveryCharge'])
      : _num(firstTruthy(raw, const ['dispatchDetails.deliveryCharge', 'dispatchDetails.charges']));
  String get person => orStr(raw, const [
    'deliveryPersonName',
    'dispatchDetails.deliveryPersonName',
    'deliveryBoy',
    'dispatchDetails.deliveryBoy',
    'collectedBy',
    'dispatchDetails.collectedBy',
  ]);
  String get personPhone =>
      orStr(raw, const ['deliveryPersonPhone', 'dispatchDetails.deliveryPersonPhone', 'deliveryBoyPhone']);
  String get collector => person.ifEmpty(orStr(raw, const ['collectedBy', 'dispatchDetails.collectedBy']));
  String get dispatchNote => orStr(raw, const ['dispatchDetails.comments', 'comments']);
  String get proof => orStr(raw, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']);
  dynamic get proofUploadedAt =>
      firstTruthy(raw, const ['deliveryProofUploadedAt', 'dispatchDetails.deliveryProofUploadedAt']);

  /// Ordered Products & Material Breakdown rows (`ae`).
  List<Json> get products {
    final items = asJsonList(raw['items']);
    if (items.isNotEmpty) return items;
    final products = asJsonList(raw['products']);
    if (products.isNotEmpty) return products;
    final names = _dd['noOfProducts'] is List ? _dd['noOfProducts'] as List : const [];
    if (names.isNotEmpty) {
      return [
        for (var i = 0; i < names.length; i++) {'name': names[i], 'quantity': 1, 'unit': 'Load', 'price': i == 0 ? total : 0},
      ];
    }
    return [
      {
        'name': orStr(raw, const ['product']).ifEmpty('Building Material Item'),
        'specs': orStr(raw, const ['specs']),
        'quantity': firstTruthy(raw, const ['quantity']) ?? '1 Load',
        'unit': orStr(raw, const ['unit']).ifEmpty('units'),
        'price': total,
      },
    ];
  }

  /// Related Payment Logs rows (`oe`).
  List<Json> get paymentLogs {
    final payments = asJsonList(raw['payments']);
    if (payments.isNotEmpty) return payments;
    if (paid <= 0) return const [];
    return [
      {
        'sno': 1,
        'date': firstTruthy(raw, const ['orderDate', 'createdAt']) ?? DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'paymentMode': paymentMode,
        'amount': paid,
        'paymentStatus': balance == 0 ? 'paid' : 'partial',
        'recordedBy': 'Accounts Staff',
        'collectedBy': collector.ifEmpty('Staff'),
      },
    ];
  }

  /// Vendor Quotation & Rate Negotiations rows (`se`).
  List<Json> get quotations {
    final top = asJsonList(raw['vendorQuotations']);
    return top.isNotEmpty ? top : asJsonList(_dd['vendorQuotations']);
  }

  /// Journey stage (`ce`): -1 when cancelled.
  int get stage => switch (statusKey) {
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

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Order Details page (`/staff/orders/:id`).
class StaffOrderDetailScreen extends StatefulWidget {
  const StaffOrderDetailScreen({super.key, required this.orderId});
  final String orderId;

  @override
  State<StaffOrderDetailScreen> createState() => _StaffOrderDetailScreenState();
}

class _StaffOrderDetailScreenState extends State<StaffOrderDetailScreen> {
  Json? _order;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// GET /orders/:id, else the order from GET /orders matched by id or number.
  Future<void> _load() async {
    final repo = OrdersRepository.of(context);
    Json? found;
    try {
      final o = await repo.order(widget.orderId);
      if (o.raw.isNotEmpty) found = o.raw;
    } catch (_) {}
    if (found == null) {
      try {
        final id = widget.orderId.toLowerCase().trim();
        final all = await repo.orders();
        found = all
            .map((o) => o.raw)
            .where(
              (e) => const ['_id', 'id', 'orderNumber', 'soNumber'].any((k) => jsString(e[k]).toLowerCase() == id),
            )
            .firstOrNull;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _order = found;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.orders,
      submodule: 'orders-list',
      title: 'Order Details',
      child: Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Order Details')), flexibleSpace: const AppBarSkyline()),
        body: _loading
            ? const LoadingView()
            : _order == null
            ? _NotFound(id: widget.orderId)
            : RefreshIndicator(
                onRefresh: _load,
                child: _DetailBody(view: OrderDetailView(_order!), routeId: widget.orderId),
              ),
      ),
    );
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound({required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      MessageView(
        icon: Icons.search_off_rounded,
        title: 'Order Not Found',
        message: 'Unable to locate details for order reference: "$id". Please verify the ID.',
        actionLabel: 'Back to Orders',
        onAction: () => context.go('/staff/orders'),
      ),
      OutlinedButton(
        onPressed: () => context.push('/staff/orders/tracking'),
        child: const Text('Go to Order Tracking'),
      ),
    ],
  );
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({required this.view, required this.routeId});
  final OrderDetailView view;
  final String routeId;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = view;
    final raw = v.raw;
    final id = v.titleId(routeId);
    final (statusLabel, statusTone) = v.statusTag;
    final (payLabel, payTone) = v.paymentTag;
    final muted = AppFonts.panel(size: 12.5, color: c.textMuted);
    final products = v.products;
    final logs = v.paymentLogs;
    final quotes = v.quotations;
    Widget stat(String label, Widget value, [Widget? extra]) => PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
          const SizedBox(height: 6),
          value,
          ?extra,
        ],
      ),
    );
    TextStyle money(Color color) => AppFonts.panel(size: 17, weight: FontWeight.w700, color: color);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(id, style: AppFonts.mono(size: 15, weight: FontWeight.w700, color: c.textPrimary)),
                  ),
                  IconButton(
                    tooltip: 'Copy Order ID',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.copy_rounded, size: 18, color: c.textSubtle),
                    onPressed: id == '—'
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: id));
                            if (context.mounted) showSnack(context, 'Copied Order ID: $id');
                          },
                  ),
                  if (v.soNumber.isNotEmpty) Pill('SO: ${v.soNumber}', color: c.action, dense: true),
                ],
              ),
              Text.rich(
                TextSpan(
                  style: muted,
                  children: [
                    const TextSpan(text: 'Customer: '),
                    TextSpan(
                      text: v.customer,
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    TextSpan(text: ' • Registered: ${v.registered}'),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: StatusBadge(label: statusLabel, tone: statusTone, dense: true),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: StatusBadge(label: payLabel, tone: payTone, dense: true),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => showOrderDetails(context, raw),
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: const Text('Order Details'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/staff/orders/tracking'),
                    icon: const Icon(Icons.explore_outlined, size: 18),
                    label: const Text('Live Tracking'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/staff/orders/dispatch'),
                    icon: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: const Text('Dispatch View'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (v.statusKey == 'cancelled')
          NoticeBanner(
            color: c.danger,
            icon: Icons.cancel_outlined,
            title: 'Order Cancelled',
            message: [
              jsTruthy(raw['cancelReason']) ? 'Reason: ${jsString(raw['cancelReason'])}' : 'This order has been cancelled.',
              if (jsTruthy(raw['cancelledBy'])) ' (By: ${jsString(raw['cancelledBy'])})',
              if (jsTruthy(raw['cancelledAt'])) ' on ${_day(raw['cancelledAt'], time: true)}',
            ].join(),
          )
        else
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Dispatch Manager & Order Tracking Journey Leg (Stage ${v.stage + 1} of 6)',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: StatusBadge(label: statusLabel, tone: statusTone, dense: true),
                  ),
                ),
                const SizedBox(height: 12),
                StageTracker(status: v.statusKey, index: v.stage),
              ],
            ),
          ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.7,
          children: [
            stat('Total Order Value', Text(_inr(v.total), style: money(c.textPrimary))),
            stat('Paid Amount', Text(_inr(v.paid), style: money(const Color(0xFF16A34A)))),
            stat(
              'Balance Due',
              Text(_inr(v.balance), style: money(v.balance > 0 ? const Color(0xFFEA580C) : const Color(0xFF16A34A))),
              v.credit > 0
                  ? Text(
                      v.creditOut > 0
                          ? 'Incl. ${_inr(v.creditOut)} on credit${v.creditSettled > 0 ? ' (${_inr(v.creditSettled)} settled)' : ''}'
                          : 'Credit ${_inr(v.credit)} settled',
                      style: AppFonts.panel(
                        size: 11,
                        color: v.creditOut > 0 ? const Color(0xFFB45309) : const Color(0xFF16A34A),
                      ),
                    )
                  : null,
            ),
            stat(
              'Payment Mode',
              Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: StatusBadge(label: v.paymentMode.toUpperCase(), tone: Tone.blue, dense: true),
                ),
              ),
            ),
          ],
        ),
        const PanelSectionTitle('Customer & Destination Site'),
        PanelCard(
          child: Column(
            children: [
              _Line('Customer Name:', v.customer, bold: true),
              _Line(
                'Phone Number:',
                v.phone.isEmpty ? '—' : v.phone,
                color: v.phone.isEmpty ? null : const Color(0xFF16A34A),
                onTap: v.phone.isEmpty ? null : () => callPhone(v.phone),
              ),
              if (v.email.isNotEmpty) _Line('Email:', v.email),
              _Line('Site Location:', v.site),
              _Line('Order Date:', v.registered),
              if (v.expectedDelivery.isNotEmpty)
                _Line('Expected Delivery:', v.expectedDelivery, color: const Color(0xFFEA580C), bold: true),
            ],
          ),
        ),
        const PanelSectionTitle('Dispatch Manager & Fleet Telemetry'),
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('Assigned Vendor:', style: muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: v.vendor.isEmpty
                          ? Text('Pending Dispatch Assignment', style: muted.copyWith(fontStyle: FontStyle.italic))
                          : Pill(v.vendor, color: c.action, dense: true),
                    ),
                  ),
                ],
              ),
              _Line('Vehicle Number:', v.vehicle.ifEmpty('—'), bold: true),
              if (v.km.isNotEmpty) _Line('Distance / Transit KM:', v.km, color: const Color(0xFF0284C7)),
              if (v.deliveryCharge > 0)
                _Line('Negotiated Delivery Charge:', _inr(v.deliveryCharge), color: const Color(0xFF16A34A), bold: true),
              if (v.person.isNotEmpty) _Line('Delivery Person:', v.person, bold: true),
              if (v.personPhone.isNotEmpty)
                _Line(
                  'Delivery Person Phone:',
                  v.personPhone,
                  color: const Color(0xFF16A34A),
                  onTap: () => callPhone(v.personPhone),
                ),
              if (v.dispatchNote.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.bgMuted,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.border),
                  ),
                  child: Text('Dispatch Note: ${v.dispatchNote}', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                ),
              const Divider(height: 22),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Proof of Delivery (POD):',
                      style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                    ),
                  ),
                  StatusBadge(
                    label: v.proof.isEmpty ? 'Pending Upload' : 'Uploaded',
                    tone: v.proof.isEmpty ? Tone.slate : Tone.emerald,
                    dense: true,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (v.proof.isEmpty)
                Text(
                  'No delivery proof image uploaded yet for this order.',
                  style: AppFonts.panel(size: 12, color: c.textSubtle).copyWith(fontStyle: FontStyle.italic),
                )
              else
                Row(
                  children: [
                    ProofThumb(url: v.proof, size: 68),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Delivery Proof Verified',
                            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          Text('Click image thumbnail to preview full screen', style: AppFonts.panel(size: 11, color: c.textMuted)),
                          if (v.proofUploadedAt != null)
                            Text(
                              'Uploaded: ${_day(v.proofUploadedAt, time: true)}',
                              style: AppFonts.panel(size: 11, color: c.textSubtle),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (quotes.isNotEmpty) ...[
          PanelSectionTitle('Vendor Quotation & Rate Negotiations (${quotes.length})'),
          PanelCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < quotes.length; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Text('${i + 1}', style: muted),
                    title: Row(
                      children: [
                        Flexible(child: Text(jsString(quotes[i]['vendorName']))),
                        if (quotes[i]['isSelected'] == true) ...[
                          const SizedBox(width: 6),
                          Pill('ASSIGNED', color: c.action, dense: true),
                        ],
                      ],
                    ),
                    subtitle: Text(orStr(quotes[i], const ['phone']).ifEmpty('—')),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _inr(quotes[i]['amount']),
                          style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: const Color(0xFF16A34A)),
                        ),
                        StatusBadge(
                          label: quotes[i]['isSelected'] == true ? 'Assigned' : 'Quoted',
                          tone: quotes[i]['isSelected'] == true ? Tone.emerald : Tone.slate,
                          dense: true,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        PanelSectionTitle('Ordered Products & Material Breakdown (${products.length})'),
        PanelCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < products.length; i++) _ProductRow(index: i, item: products[i], order: v),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total Order Value:',
                        style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    Text(
                      _inr(v.total),
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: const Color(0xFFEA580C)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        PanelSectionTitle('Related Payment Logs (${logs.length})'),
        PanelCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: logs.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No payment transaction logs recorded for this order yet.',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12.5, color: c.textSubtle),
                  ),
                )
              : Column(children: [for (var i = 0; i < logs.length; i++) _PaymentLogRow(index: i, payment: logs[i])]),
        ),
      ],
    );
  }
}

/// Label ··· value line of the detail cards.
class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.color, this.bold = false, this.onTap});
  final String label;
  final String value;
  final Color? color;
  final bool bold;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: AppFonts.panel(
                  size: 12.5,
                  weight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: color ?? c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.index, required this.item, required this.order});
  final int index;
  final Json item;
  final OrderDetailView order;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = item['quantity'];
    final unit = jsString(item['unit']);
    final qtyText = '${jsTruthy(q) ? jsString(q) : '1'} ${unit.isNotEmpty && !jsString(q).contains(unit) ? unit : ''}'.trim();
    final qtyNum = double.tryParse(RegExp(r'^\s*[-+]?\d*\.?\d+').stringMatch(jsString(q)) ?? '') ?? 0;
    final price = _num(item['price']);
    final subtotal = price > 0 ? (qtyNum == 0 ? 1 : qtyNum) * price : order.total;
    final name = orStr(item, const ['name', 'productName']).ifEmpty(orStr(order.raw, const ['product']).ifEmpty('—'));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 24, child: Text('${index + 1}', style: AppFonts.panel(size: 12, color: c.textMuted))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
                if (jsTruthy(item['specs']))
                  Text(jsString(item['specs']), style: AppFonts.panel(size: 12, color: c.textMuted)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Pill(qtyText, color: c.action, dense: true),
                    Text('× ${_inr(price)}', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                  ],
                ),
              ],
            ),
          ),
          Text(_inr(subtotal), style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
        ],
      ),
    );
  }
}

class _PaymentLogRow extends StatelessWidget {
  const _PaymentLogRow({required this.index, required this.payment});
  final int index;
  final Json payment;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = payment;
    final date = firstTruthy(p, const ['date', 'paymentDate']);
    final time = orStr(p, const ['time', 'paymentTime']);
    final status = (jsTruthy(p['paymentStatus']) ? jsString(p['paymentStatus']) : 'partial').toLowerCase();
    final by = '${orStr(p, const ['recordedBy']).ifEmpty('Staff')}'
        '${jsTruthy(p['collectedBy']) ? ' (Collected: ${jsString(p['collectedBy'])})' : ''}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            child: Text(
              jsTruthy(p['sno']) ? jsString(p['sno']) : '${index + 1}',
              style: AppFonts.panel(size: 12, color: c.textMuted),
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
                      _inr(p['amount']),
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: const Color(0xFF16A34A)),
                    ),
                    StatusBadge(
                      label: orStr(p, const ['paymentMode']).ifEmpty('Online').toUpperCase(),
                      tone: Tone.blue,
                      dense: true,
                    ),
                    StatusBadge(
                      label: status,
                      tone: status == 'paid' ? Tone.emerald : (status == 'partial' ? Tone.amber : Tone.slate),
                      dense: true,
                    ),
                  ],
                ),
                Text(
                  [date == null ? '—' : _day(date), if (time.isNotEmpty) time].join(' • '),
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
                Text(by, style: AppFonts.panel(size: 11.5, color: c.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
