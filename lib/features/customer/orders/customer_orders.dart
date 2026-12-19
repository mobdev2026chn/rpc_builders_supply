import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../widgets/common.dart';

/// Logic of the website's My Orders page (`/my-orders`, component `Rbe` in the
/// live bundle), ported literally so the app shows the same numbers, labels
/// and actions. Pure functions; the screens only lay them out.

/// One `sT` entry: badge label, card description and colour.
class OrderStatusConfig {
  const OrderStatusConfig(this.label, this.desc, this.tone, this.kind);

  final String label;
  final String desc;
  final Tone tone;

  /// Icon family: `pending` (clock), `done` (check), `truck`, `cancelled`.
  final String kind;
}

const _pendingConfig = OrderStatusConfig(
  'Pending Confirmation',
  'Order placed, awaiting RPC team verification',
  Tone.amber,
  'pending',
);
const _confirmedConfig =
    OrderStatusConfig('Confirmed', 'Order confirmed by Admin. Allocation in progress', Tone.blue, 'done');
const _dispatchConfig = OrderStatusConfig(
  'Moved to Dispatch',
  'Material packed and transferred to Dispatch Manager dock',
  Tone.purple,
  'truck',
);
const _dispatchedConfig =
    OrderStatusConfig('Dispatched', 'Dispatched by carrier and in transit to delivery site', Tone.cyan, 'truck');
const _outConfig = OrderStatusConfig(
  'Out for Delivery',
  'Carrier vehicle is out on delivery route to your site',
  Tone.indigo,
  'truck',
);
const _deliveredConfig = OrderStatusConfig('Delivered', 'Delivered to site successfully', Tone.emerald, 'done');
const _cancelledConfig = OrderStatusConfig('Cancelled', 'Order was cancelled', Tone.rose, 'cancelled');

/// `sT` — looked up by the exact status string (`sT[status || 'pending'] ||
/// sT.pending`), so values the map doesn't list (e.g. "moved to dispatch",
/// "Despatch the Order") show the Pending badge, as on the website.
const Map<String, OrderStatusConfig> orderStatusConfigs = {
  'pending': _pendingConfig,
  'Pending': _pendingConfig,
  'confirmed': _confirmedConfig,
  'Confirmed': _confirmedConfig,
  'move to dispatch': _dispatchConfig,
  'Moved to Dispatch': _dispatchConfig,
  'dispatched': _dispatchedConfig,
  'Dispatched': _dispatchedConfig,
  'out for delivery': _outConfig,
  'Out for Delivery': _outConfig,
  'delivery': _deliveredConfig,
  'Delivery': _deliveredConfig,
  'delivered': _deliveredConfig,
  'Delivered': _deliveredConfig,
  'cancelled': _cancelledConfig,
  'Cancelled': _cancelledConfig,
};

OrderStatusConfig orderStatusConfig(String rawStatus) =>
    orderStatusConfigs[rawStatus.isEmpty ? 'pending' : rawStatus] ?? _pendingConfig;

/// `cT` — the six "Order Progress" stages.
const orderProgressLabels = ['Pending', 'Confirmed', 'To Dispatch', 'Dispatched', 'Out for Delivery', 'Delivered'];
const _progressKeys = ['pending', 'confirmed', 'move to dispatch', 'dispatched', 'out for delivery', 'delivered'];

/// `lT` — stage index of a status (-1 when unknown).
int orderProgressIndex(String rawStatus) {
  final s = (rawStatus.isEmpty ? 'pending' : rawStatus).toLowerCase().trim();
  if (s == 'moved to dispatch' || s == 'despatch the order') return 2;
  if (s == 'delivery') return 5;
  return _progressKeys.indexOf(s);
}

/// "Stage 3 of 6: To Dispatch".
String orderStageText(String rawStatus) {
  final i = orderProgressIndex(rawStatus);
  final stage = i + 1 < 1 ? 1 : i + 1;
  final label = i >= 0 ? orderProgressLabels[i] : orderStatusConfig(rawStatus).label;
  return 'Stage $stage of 6: $label';
}

/// Step state on the progress track: done (green tick), current (orange ring)
/// or upcoming.
enum OrderStepState { done, current, upcoming }

OrderStepState orderStepState(int step, String rawStatus) {
  final r = orderProgressIndex(rawStatus);
  if (step < r || (r == 5 && step == 5)) return OrderStepState.done;
  if (step == r && r != 5) return OrderStepState.current;
  return OrderStepState.upcoming;
}

/// Width of the orange progress fill, 0–1.
double orderProgressFraction(String rawStatus) {
  final i = orderProgressIndex(rawStatus);
  final v = (i < 0 ? 0 : i) / (orderProgressLabels.length - 1);
  return v > 1 ? 1 : v;
}

String _lower(String raw) => raw.toLowerCase().trim();

/// Past Orders tab: delivery / delivered / cancelled; everything else is a
/// Current Order.
bool isPastOrderStatus(String rawStatus) =>
    const ['delivery', 'delivered', 'cancelled'].contains(rawStatus.toLowerCase());

bool isPendingStatus(String rawStatus) => _lower(rawStatus) == 'pending';
bool isConfirmedStatus(String rawStatus) => _lower(rawStatus) == 'confirmed';
bool isCancelledStatus(String rawStatus) => _lower(rawStatus) == 'cancelled';
bool isDeliveredStatus(String rawStatus) => const ['delivery', 'delivered'].contains(_lower(rawStatus));

/// `oT` — payment mode label.
String webPaymentMode(String? mode, [String? type]) {
  final n = (mode ?? '').trim().toLowerCase();
  final r = (type ?? '').trim().toLowerCase();
  if (n.contains('credit') || r.contains('credit')) return 'Credit';
  if (n == 'cash') return 'Cash';
  if (n == 'card') return 'Card';
  if (n == 'upi') return 'UPI';
  if (n == 'cheque' || n == 'check') return 'Cheque';
  if (n == 'bank transfer') return 'Bank Transfer';
  if (n.isEmpty || const ['online', 'online payment', 'gpay'].contains(n)) return 'Online Payment';
  return n.replaceAllMapped(RegExp(r'\b\w'), (m) => m[0]!.toUpperCase());
}

// ── JavaScript number semantics ─────────────────────────────────────────────

/// `Number(v)` with NaN read as 0.
num _number(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  final s = v.toString().trim();
  if (s.isEmpty) return 0;
  return num.tryParse(s) ?? 0;
}

/// `parseFloat(v)` (null for NaN).
num? _parseFloat(dynamic v) {
  if (v is num) return v;
  if (v == null) return null;
  final m = RegExp(r'^\s*[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?').firstMatch(v.toString());
  return m == null ? null : num.tryParse(m[0]!.trim());
}

/// JS truthiness for `a || b` chains.
bool _truthy(dynamic v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// `Math.round(v * 100) / 100`.
num _round2(num v) => (v * 100 + 0.5).floor() / 100;

/// An order with the amounts My Orders computes on the device.
class CustomerOrderView {
  CustomerOrderView(this.order) {
    final raw = order.raw;
    num sub = 0, gst = 0, sum = 0;
    var priced = false;
    for (final it in asJsonList(raw['items'])) {
      final pq = _parseFloat(it['quantity']);
      final qty = (pq == null || pq == 0) ? 1 : pq;
      final p = _number(it['price']);
      num price = p > 0 ? p : 0;
      if (price <= 0) {
        for (final k in const ['negotiatedPrice', 'vendorPrice', 'targetPrice']) {
          final v = _number(it[k]);
          if (v != 0) {
            price = v;
            break;
          }
        }
      }
      if (price > 0) priced = true;
      final gstPct = it['gstPercent'] != null ? _number(it['gstPercent']) : 18;
      final base = _round2(qty * price);
      final ga = it['gstAmount'];
      final gstAmt = (ga != null && _number(ga) > 0) ? _number(ga) : _round2(base * gstPct / 100);
      final itl = it['itemTotal'];
      final itemTotal = (itl != null && _number(itl) > 0) ? _number(itl) : _round2(base + gstAmt);
      sub += base;
      gst += gstAmt;
      sum += itemTotal;
    }
    dynamic firstTruthy(List<String> keys) => keys.map((k) => raw[k]).firstWhere(_truthy, orElse: () => 0);
    total = priced ? sum : _number(firstTruthy(const ['totalAmount', 'sellingPrice']));
    subtotal = priced ? sub : _number(firstTruthy(const ['subtotal', 'sellingPrice']));
    totalGst = priced ? gst : _number(raw['totalGst']);
    if (raw['paidAmount'] != null) {
      paid = _number(raw['paidAmount']);
    } else if (raw['payments'] is List) {
      paid = asJsonList(raw['payments']).fold<num>(0, (s, p) => s + _number(p['amount']));
    } else {
      paid = _number(_truthy(raw['advanceAmount']) ? raw['advanceAmount'] : 0);
    }
    if (raw['balanceAmount'] != null) {
      balance = _number(raw['balanceAmount']);
    } else {
      final b = total - paid;
      balance = b < 0 ? 0 : b;
    }
    final rawPay = str(raw, const ['paymentStatus']).toLowerCase();
    if (balance <= 0 && (total > 0 || paid > 0)) {
      payStatus = 'paid';
    } else if (paid > 0) {
      payStatus = 'partial';
    } else {
      payStatus = rawPay == 'paid' ? 'paid' : 'pending';
    }
    final payments = asJsonList(raw['payments']);
    final first = payments.isEmpty ? const <String, dynamic>{} : payments.first;
    final modeSource = [raw['paymentMode'], raw['mode'], first['paymentMode']].firstWhere(_truthy, orElse: () => null);
    paymentMode = webPaymentMode(modeSource?.toString(), first['type']?.toString());
  }

  final Order order;
  late final num total;
  late final num subtotal;
  late final num totalGst;
  late final num paid;
  late final num balance;

  /// paid / partial / pending.
  late final String payStatus;
  late final String paymentMode;

  Json get raw => order.raw;
  String get id => order.id;

  /// The status exactly as stored (the web compares it case by case).
  String get rawStatus => raw['status'] == null ? '' : raw['status'].toString();

  OrderStatusConfig get statusConfig => orderStatusConfig(rawStatus);

  /// Card heading: `orderNumber || soNumber || id`.
  String get number => str(raw, const ['orderNumber', 'soNumber', '_id', 'id']);

  /// Modal heading: `soNumber || orderNumber`.
  String get soNumber => str(raw, const ['soNumber', 'orderNumber']);

  String get rfqNumber => str(raw, const ['rfqNumber']);
  DateTime? get orderDate => dateOrNull(raw, const ['orderDate']);
  DateTime? get expectedDelivery => dateOrNull(raw, const ['expectedDelivery']);
  String get product => str(raw, const ['product']);
  String get quantity => str(raw, const ['quantity']);
  String get deliveryLocation => str(raw, const ['deliveryLocation']);
  String get deliveryVendor => str(raw, const ['deliveryVendor']);
  String get deliveryPerson => str(raw, const ['deliveryPersonName', 'dispatchDetails.deliveryPersonName', 'deliveryBoy']);
  String get deliveryPersonPhone => str(raw, const ['deliveryPersonPhone', 'dispatchDetails.deliveryPersonPhone']);
  String get cancelReason => str(raw, const ['cancelReason']);
  List<Json> get payments => asJsonList(raw['payments']);

  /// `totalAmount || sellingPrice` after the page's mapping (cancel modal).
  num get cancelValue {
    if (total != 0) return total;
    return subtotal > 0 ? subtotal : total;
  }

  /// Receipt shown on the card: the order's own, else the first payment's.
  String get receipt {
    final own = str(raw, const ['billImage', 'receiptImage']);
    if (own.isNotEmpty) return own;
    for (final p in payments) {
      final r = str(p, const ['billImage', 'receiptImage']);
      if (r.isNotEmpty) return r;
    }
    return '';
  }

  /// "Payment History (n)".
  int get paymentHistoryCount => payments.isNotEmpty ? payments.length : (paid > 0 ? 1 : 0);

  /// Rows of the Payment Status modal. With no payment entries but an amount
  /// paid, one row is built from the order itself.
  List<PaymentRow> get paymentRows {
    if (payments.isNotEmpty) {
      return [
        for (final p in payments)
          PaymentRow(
            date: dateOrNull(p, const ['paymentDate', 'createdAt']),
            mode: webPaymentMode(str(p, const ['paymentMode']).isEmpty ? paymentMode : str(p, const ['paymentMode']),
                p['type']?.toString()),
            amount: _number(p['amount']),
            collectedBy: str(p, const ['collectedBy'], 'Sivasai'),
            receipt: str(p, const ['billImage', 'receiptImage']),
          ),
      ];
    }
    if (paid > 0) {
      return [
        PaymentRow(
          date: orderDate,
          mode: paymentMode,
          amount: paid,
          collectedBy: str(raw, const ['collectedBy'], 'RPC Accounts'),
          receipt: str(raw, const ['billImage', 'receiptImage']),
        ),
      ];
    }
    return const [];
  }

  /// `deliveryVendorId || dispatchDetails.vendorId`.
  String get vendorId => str(raw, const ['deliveryVendorId', 'dispatchDetails.vendorId']);

  /// `deliveryVendor || dispatchDetails.vendorName`.
  String get vendorName => str(raw, const ['deliveryVendor', 'dispatchDetails.vendorName']);

  /// Item names for the vendor rating's `productDetails`.
  String get productDetails => asJsonList(raw['items'])
      .map((i) => str(i, const ['productName', 'name']))
      .where((n) => n.isNotEmpty)
      .join(', ');
}

class PaymentRow {
  const PaymentRow({
    required this.date,
    required this.mode,
    required this.amount,
    required this.collectedBy,
    required this.receipt,
  });

  final DateTime? date;
  final String mode;
  final num amount;
  final String collectedBy;
  final String receipt;
}

/// Splits orders into the Current / Past tabs.
({List<CustomerOrderView> current, List<CustomerOrderView> past}) splitOrders(List<Order> orders) {
  final views = orders.map(CustomerOrderView.new).toList();
  return (
    current: views.where((o) => !isPastOrderStatus(o.rawStatus)).toList(),
    past: views.where((o) => isPastOrderStatus(o.rawStatus)).toList(),
  );
}

/// `d/M/yyyy` — `new Date(x).toLocaleDateString('en-IN')`.
String webShortDate(DateTime? d) => d == null ? '—' : '${d.day}/${d.month}/${d.year}';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// `toLocaleDateString('en-IN', {day: '2-digit', month: 'short', year: 'numeric'})`.
String webOrderDate(DateTime? d) =>
    d == null ? '—' : '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';

/// `toLocaleDateString('en-IN', {day: '2-digit', month: 'short'})`.
String webDayMonth(DateTime d) => '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]}';

// ── Cancel / rate ───────────────────────────────────────────────────────────

const cancelReasonChips = ['Ordered by mistake', 'Found better price', 'Delivery location changed', 'Project plan delayed'];

const complaintCategories = [
  'Damaged / Broken Material',
  'Delayed Delivery',
  'Quantity Discrepancy / Shortage',
  'Driver / Vendor Misbehavior',
  'Incorrect Specification / Inferior Grade',
  'Overcharging / Billing Issue',
  'Other Issue',
];

/// The form's initial complaint type. It is not one of the options, so the
/// website sends it unless the customer picks another category.
const defaultComplaintType = 'Damaged Material';

String overallRatingText(int stars) => switch (stars) {
      5 => '★★★★★ Excellent',
      4 => '★★★★☆ Very Good',
      3 => '★★★☆☆ Average',
      2 => '★★☆☆☆ Poor',
      1 => '★☆☆☆☆ Very Poor',
      _ => '',
    };

class OrderReview {
  const OrderReview({
    required this.overall,
    required this.productQuality,
    required this.deliveryService,
    required this.behaviour,
    required this.comment,
    required this.isComplaint,
    required this.complaintType,
    required this.complaintText,
  });

  final int overall;
  final int productQuality;
  final int deliveryService;
  final int behaviour;
  final String comment;
  final bool isComplaint;
  final String complaintType;
  final String complaintText;
}

/// PATCH /orders/:id/rate body.
Json rateOrderBody(OrderReview r, String customerName) => {
      'productQuality': r.productQuality == 0 ? r.overall : r.productQuality,
      'deliveryTime': r.deliveryService == 0 ? r.overall : r.deliveryService,
      'overall': r.overall,
      'comment': r.comment,
      'customerName': customerName,
      'isComplaint': r.isComplaint,
      'complaintText': r.isComplaint ? r.complaintText : '',
      'complaintType': r.isComplaint ? r.complaintType : '',
    };

/// POST /vendors/:id/rate body.
Json rateVendorBody(OrderReview r, CustomerOrderView o, String customerName) => {
      'rating': r.overall,
      'comment': r.comment,
      'customerName': customerName,
      'orderId': str(o.raw, const ['soNumber', 'orderNumber', '_id', 'id']),
      'isComplaint': r.isComplaint,
      'complaintText': r.isComplaint ? r.complaintText : '',
      'complaintType': r.isComplaint ? r.complaintType : '',
      'productDetails': o.productDetails,
      'ratings': {
        'productQuality': r.productQuality,
        'deliveryService': r.deliveryService,
        'behaviour': r.behaviour,
        'overall': r.overall,
      },
    };

/// The vendor delivering the order, matched by id or company name.
Json? findOrderVendor(List<Json> vendors, CustomerOrderView o) {
  final id = o.vendorId;
  final name = o.vendorName.trim().toLowerCase();
  for (final v in vendors) {
    final vid = str(v, const ['_id', 'id']);
    if (id.isNotEmpty && vid == id) return v;
    final company = v['companyName'];
    if (name.isNotEmpty && company is String && company.trim().toLowerCase() == name) return v;
  }
  return null;
}

/// Calls of the My Orders page that CustomerRepository doesn't make the
/// same way (complaint fields, the vendor rating).
class CustomerOrdersApi {
  CustomerOrdersApi(this._api);

  final ApiClient _api;

  /// Same as the website: a failed order rating is ignored, then the vendor
  /// (if found in GET /vendors) is rated too, also ignoring failures.
  Future<void> submitReview(CustomerOrderView o, OrderReview review, String customerName) async {
    if (o.id.isNotEmpty) {
      try {
        await _api.patch('/orders/${o.id}/rate', body: rateOrderBody(review, customerName));
      } catch (_) {}
    }
    List<Json> vendors;
    try {
      vendors = listFrom(await _api.get('/vendors'), const ['vendors', 'data']);
    } catch (_) {
      vendors = const [];
    }
    final vendor = findOrderVendor(vendors, o);
    final vendorId = vendor == null ? '' : str(vendor, const ['_id', 'id']);
    if (vendorId.isEmpty) return;
    try {
      await _api.post('/vendors/$vendorId/rate', body: rateVendorBody(review, o, customerName));
    } catch (_) {}
  }
}
