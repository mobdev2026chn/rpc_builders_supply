import 'dart:math' as math;

import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../widgets/common.dart';

// Light wrappers over the loosely-typed order / dispatch / vendor JSON the
// panel endpoints return (Backend/src/models/order.model.js, dispatch.model.js,
// excessPayment.model.js). Field fallbacks follow Orders.jsx, OrderDetail.jsx,
// PackingDispatch.jsx and Payments.jsx.

/// Extra accessors on the shared [Order] used by the staff order screens.
extension StaffOrderX on Order {
  Json get dispatch => asJson(raw['dispatchDetails']);

  String get soNumber => str(raw, const ['soNumber']);

  String get displayNumber {
    final n = str(raw, const ['orderNumber', 'soNumber', 'orderNo']);
    if (n.isNotEmpty) return n;
    return id.length >= 6 ? 'SO-${id.substring(id.length - 6).toUpperCase()}' : 'Order';
  }

  String get customerLabel => str(raw, const ['customer', 'customerName', 'clientName'], 'Customer');
  String get phone => str(raw, const ['customerPhone', 'phone', 'mobile']);
  String get email => str(raw, const ['customerEmail', 'email']);
  String get product => str(raw, const ['product', 'productName', 'material']);
  String get quantityText => str(raw, const ['quantity', 'qty']);
  String get site => str(raw, const ['deliveryLocation', 'location', 'address']);
  String get customerId => idOf(raw['customerId']);
  String get notes => str(raw, const ['notes']);

  String get vendorName => str(raw, const ['deliveryVendor', 'vendorName', 'dispatchDetails.vendorName']);
  String get vendorId =>
      str(raw, const ['deliveryVendorId', 'dispatchDetails.vendorId', 'assignedVendorId', 'vendorId']);
  String get vehicleNo => str(raw, const ['vehicle', 'vehicleNumber', 'dispatchDetails.vehicleNumber']);
  String get km => str(raw, const ['km', 'dispatchDetails.km']);
  String get fromAddress => str(raw, const ['dispatchDetails.fromAddress', 'fromAddress']);
  String get contactMobile => str(raw, const ['dispatchDetails.mobileNumber', 'mobileNumber']);
  String get dispatchNote => str(raw, const ['dispatchDetails.comments', 'comments']);

  /// First positive delivery charge (order → dispatch details).
  num get deliveryCharge {
    for (final p in const [
      'deliveryCharge',
      'dispatchDetails.deliveryCharge',
      'dispatchDetails.charges',
      'charges',
    ]) {
      final v = numOrNull(raw, [p]);
      if (v != null && v > 0) return v;
    }
    return 0;
  }

  String get personName => str(raw, const [
    'deliveryPersonName',
    'dispatchDetails.deliveryPersonName',
    'deliveryBoy',
    'dispatchDetails.deliveryBoy',
    'collectedBy',
    'dispatchDetails.collectedBy',
  ]);
  String get personPhone =>
      str(raw, const ['deliveryPersonPhone', 'dispatchDetails.deliveryPersonPhone', 'deliveryBoyPhone']);

  LatLon? get coordinates => LatLon.from(dispatch['coordinates']) ?? LatLon.from(raw['coordinates']);

  String get proofImage => str(raw, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']);
  DateTime? get proofUploadedAt =>
      dateOrNull(raw, const ['deliveryProofUploadedAt', 'dispatchDetails.deliveryProofUploadedAt']);

  List<VendorQuote> get quotations {
    final top = asJsonList(raw['vendorQuotations']);
    final list = top.isNotEmpty ? top : asJsonList(dispatch['vendorQuotations']);
    return list.map(VendorQuote.new).toList();
  }

  /// Item names (or dispatch product list / summary) for the dispatch form.
  List<String> get productNames {
    final fromDispatch = (dispatch['noOfProducts'] is List ? dispatch['noOfProducts'] as List : const [])
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (fromDispatch.isNotEmpty) return fromDispatch;
    final names = items.map((i) => i.name).where((n) => n.isNotEmpty && n != 'Item').toList();
    if (names.isNotEmpty) return names;
    return product.isEmpty ? const [] : [product];
  }

  String get cancelledBy => str(raw, const ['cancelledBy']);
  DateTime? get cancelledAt => dateOrNull(raw, const ['cancelledAt']);
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt', 'lastUpdated', 'createdAt']);

  num get creditOnOrder => numOr(raw, const ['creditAmount']);
  num get creditSettled => numOr(raw, const ['creditSettledAmount']);
  num get creditOut => math.max(0, creditOnOrder - creditSettled);
  num get excessAmount => numOr(raw, const ['excessAmount']);

  List<PaymentRequest> get paymentRequests =>
      asJsonList(raw['pendingPayments']).map(PaymentRequest.new).toList();
  List<PaymentRequest> get openRequests => paymentRequests.where((r) => r.status == 'pending').toList();
  List<LedgerPayment> get ledger => asJsonList(raw['payments']).map(LedgerPayment.new).toList();

  bool get isWaiting => rawPaymentStatus.toLowerCase() == 'waiting' || openRequests.isNotEmpty;
  bool get isPaymentFailed =>
      rawPaymentStatus.toLowerCase() == 'failed' || openRequests.any((r) => r.creditInsufficient);
  num get waitingAmount => openRequests.where((r) => r.action == 'add').fold<num>(0, (s, r) => s + r.amount);

  /// Payment badge on the Orders list ("Payment & Balance" column).
  PayBadge get listBadge {
    if (isPaymentFailed) return PayBadge.failed;
    if (isWaiting) return PayBadge.waiting;
    if (balance == 0 && total > 0) return PayBadge.paid;
    if (paid <= 0 && balance > 0 && creditOut >= balance) return PayBadge.onCredit;
    if (paid > 0 && balance > 0) return PayBadge.partial;
    if (total > 0) return PayBadge.unpaid;
    return PayBadge.none;
  }

  /// Status used by Payment Details (pending / partial / paid, overridden by waiting).
  String get ledgerStatus {
    var s = 'pending';
    if (balance <= 0 && (total > 0 || paid > 0)) {
      s = 'paid';
    } else if (paid > 0) {
      s = 'partial';
    } else if (rawPaymentStatus.toLowerCase() == 'paid') {
      s = 'paid';
    }
    if (isWaiting) s = 'waiting';
    return s;
  }

  bool get isSettled => balance <= 0 || ledgerStatus == 'paid';

  Json get invoice => asJson(raw['invoice']);
  bool get hasInvoice => str(invoice, const ['invoiceNumber']).isNotEmpty;

  /// Customer rating left on the website after delivery.
  num? get productRating {
    final r = raw['customerRating'];
    if (r is num) return r;
    final j = asJson(r);
    final v = numOrNull(j, const ['productQuality', 'overall']);
    return v != null && v > 0 ? v : null;
  }

  num? get deliveryRating {
    final r = raw['customerRating'];
    if (r is num) return r;
    final j = asJson(r);
    final v = numOrNull(j, const ['deliveryTime', 'overall']);
    return v != null && v > 0 ? v : null;
  }

  /// Key used by the vendor rating (`orderReviewKey` on the web).
  String get reviewKey => str(raw, const ['soNumber', 'orderNumber', '_id', 'id']);
}

enum PayBadge { failed, waiting, paid, onCredit, partial, unpaid, none }

extension PayBadgeX on PayBadge {
  String get label => switch (this) {
    PayBadge.failed => 'FAILED',
    PayBadge.waiting => 'WAITING',
    PayBadge.paid => 'PAID IN FULL',
    PayBadge.onCredit => 'ON CREDIT',
    PayBadge.partial => 'PARTIAL',
    PayBadge.unpaid => 'UNPAID',
    PayBadge.none => '—',
  };

  Tone get tone => switch (this) {
    PayBadge.failed => Tone.rose,
    PayBadge.waiting => Tone.orange,
    PayBadge.paid => Tone.emerald,
    PayBadge.onCredit => Tone.amber,
    PayBadge.partial => Tone.amber,
    PayBadge.unpaid => Tone.rose,
    PayBadge.none => Tone.slate,
  };
}

class LatLon {
  const LatLon(this.lat, this.lon);
  final double lat;
  final double lon;

  static LatLon? from(dynamic v) {
    final j = asJson(v);
    final lat = numOrNull(j, const ['lat', 'latitude']);
    final lon = numOrNull(j, const ['lon', 'lng', 'longitude']);
    if (lat == null || lon == null) return null;
    return LatLon(lat.toDouble(), lon.toDouble());
  }

  Json toJson() => {'lat': lat, 'lon': lon};

  /// The pinned site on OpenStreetMap ("View on OpenStreetMap" on the web).
  String get osmUrl => 'https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=16/$lat/$lon';

  @override
  String toString() => '${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}';
}

/// A vendor's quoted delivery rate (`vendorQuotations[]`).
class VendorQuote {
  VendorQuote(this.raw);
  final Json raw;

  factory VendorQuote.create({
    required String vendorId,
    required String vendorName,
    required String phone,
    required num amount,
    required bool isSelected,
  }) => VendorQuote({
    'vendorId': vendorId,
    'vendorName': vendorName,
    'phone': phone,
    'amount': amount,
    'isSelected': isSelected,
    'quotedAt': DateTime.now().toIso8601String(),
  });

  String get vendorId => idOf(raw['vendorId']);
  String get vendorName => str(raw, const ['vendorName'], 'Vendor');
  String get phone => str(raw, const ['phone']);
  num? get amount => numOrNull(raw, const ['amount', 'rate']);
  bool get isSelected => boolOr(raw, const ['isSelected']);
  Json toJson() => raw;
}

/// A request waiting for Accounts (`order.pendingPayments[]`).
class PaymentRequest {
  PaymentRequest(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get action => str(raw, const ['action'], 'add').toLowerCase();
  String get status => str(raw, const ['status']).toLowerCase();
  num get amount => numOr(raw, const ['amount']);
  num get previousAmount => numOr(raw, const ['previousAmount']);
  String get mode => str(raw, const ['paymentMode']);
  String get requestedBy => str(raw, const ['requestedByName'], 'staff');
  DateTime? get requestedAt => dateOrNull(raw, const ['requestedAt']);
  bool get creditInsufficient => boolOr(raw, const ['creditInsufficient']);
  String get rejectionReason => str(raw, const ['rejectionReason']);

  String get summary => switch (action) {
    'delete' => 'Remove payment of ${_inr(amount)}',
    'edit' => 'Change payment ${_inr(previousAmount)} → ${_inr(amount)}',
    _ => 'New payment of ${_inr(amount)}',
  };

  /// `₹${Intl.NumberFormat('en-IN', { maximumFractionDigits: 0 }).format(v)}` (₹1,23,456).
  static String _inr(num v) {
    final n = v.round();
    var s = n.abs().toString();
    if (s.length > 3) {
      var head = s.substring(0, s.length - 3);
      final groups = <String>[];
      while (head.length > 2) {
        groups.insert(0, head.substring(head.length - 2));
        head = head.substring(0, head.length - 2);
      }
      if (head.isNotEmpty) groups.insert(0, head);
      s = '${groups.join(',')},${s.substring(s.length - 3)}';
    }
    return '₹${n < 0 ? '-' : ''}$s';
  }
}

/// One installment in `order.payments[]`.
class LedgerPayment {
  LedgerPayment(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  int get sno => numOr(raw, const ['sno']).toInt();
  num get amount => numOr(raw, const ['amount']);
  num? get paidSoFar => numOrNull(raw, const ['paidAmount']);
  num? get balanceAfter => numOrNull(raw, const ['balanceAmount']);
  String get mode => str(raw, const ['paymentMode', 'mode']);
  String get type => str(raw, const ['type']);
  String get method => str(raw, const ['paymentMethod']);
  String get referenceId => str(raw, const ['referenceId']);
  String get status => str(raw, const ['paymentStatus', 'status']);
  String get dateText => str(raw, const ['date', 'paymentDate']);
  String get timeText => str(raw, const ['time', 'paymentTime']);
  DateTime? get date => dateOrNull(raw, const ['date', 'paymentDate', 'recordedAt', 'createdAt']);
  String get comments => str(raw, const ['comments', 'notes']);
  String get collectedBy => str(raw, const ['collectedBy', 'recordedBy']);
  String get recordedBy => str(raw, const ['recordedBy']);
  String get receipt => str(raw, const [
    'billImage',
    'receiptImage',
    'receipt',
    'receiptUrl',
    'bill',
    'billUrl',
    'receiptDocument.url',
    'receiptDocument',
  ]);
}

/// Payment-mode label (getPaymentModeLabel, `oT` in the live bundle): exact
/// matches only, anything else title-cased.
String paymentModeLabel(String mode, [String type = '']) {
  final m = mode.trim().toLowerCase();
  final t = type.trim().toLowerCase();
  if (m.contains('credit') || t.contains('credit')) return 'Credit';
  if (m == 'cash') return 'Cash';
  if (m == 'card') return 'Card';
  if (m == 'upi') return 'UPI';
  if (m == 'cheque' || m == 'check') return 'Cheque';
  if (m == 'bank transfer') return 'Bank Transfer';
  if (m.isEmpty || m == 'online' || m == 'online payment' || m == 'gpay') return 'Online Payment';
  return m.replaceAllMapped(RegExp(r'\b\w'), (x) => x[0]!.toUpperCase());
}

Tone paymentModeTone(String label) => switch (label) {
  'Cash' => Tone.emerald,
  'Card' => Tone.purple,
  'Credit' => Tone.orange,
  'UPI' => Tone.cyan,
  'Cheque' => Tone.indigo,
  _ => Tone.blue,
};

/// A record from GET /dispatches.
class DispatchRecord {
  DispatchRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get orderNumber => str(raw, const ['orderNumber', 'soNumber'], 'Dispatch');
  String get orderId => idOf(raw['orderId']);
  String get customer => str(raw, const ['customer', 'customerName'], 'Customer');
  String get location => str(raw, const ['location', 'customerLocation', 'deliveryLocation']);
  String get fromAddress => str(raw, const ['fromAddress', 'dispatchDetails.fromAddress']);
  String get material => str(raw, const ['material', 'product']);
  String get quantity => str(raw, const ['quantity']);
  String get vendorName => str(raw, const ['vendorName', 'deliveryVendor']);
  String get vendorType => str(raw, const ['vendorType']);
  String get vehicle => str(raw, const ['vehicleNumber', 'vehicle']);
  String get km => str(raw, const ['km']);
  num get charges => numOr(raw, const ['charges', 'deliveryCharge']);
  String get mobileNumber => str(raw, const ['mobileNumber']);
  String get personName => str(raw, const ['deliveryPersonName', 'deliveryBoy', 'collectedBy']);
  String get personPhone => str(raw, const ['deliveryPersonPhone', 'deliveryBoyPhone']);
  String get comments => str(raw, const ['comments']);
  String get pod => str(raw, const ['pod']);
  String get proofImage => str(raw, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']);
  String get status => str(raw, const ['status'], 'Dispatched');
  String get statusKey => status.toLowerCase().trim();
  DateTime? get dispatchDate => dateOrNull(raw, const ['dispatchDate', 'createdAt']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  LatLon? get coordinates =>
      LatLon.from(raw['coordinates']) ?? LatLon.from(asJson(raw['dispatchDetails'])['coordinates']);
  List<String> get products => (raw['noOfProducts'] is List ? raw['noOfProducts'] as List : const [])
      .map((e) => '$e'.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  List<VendorQuote> get quotations => asJsonList(raw['vendorQuotations']).map(VendorQuote.new).toList();

  bool get isDelivered => statusKey == 'delivered' || statusKey == 'delivery';
  bool get isQueued =>
      statusKey == 'dispatch queue' || statusKey == 'vehicle assigned' || statusKey == 'moved to dispatch';
  bool get isOutForDelivery => statusKey == 'out for delivery';
  bool get canGoOutForDelivery => statusKey == 'dispatched';

  static String label(String status) {
    final s = status.toLowerCase().trim();
    return switch (s) {
      'delivered' || 'delivery' => 'Delivered',
      'out for delivery' => 'Out for Delivery',
      'dispatched' => 'Dispatched',
      'dispatch queue' => 'Dispatch Queue',
      'vehicle assigned' => 'Vehicle Assigned',
      'in transit' => 'In Transit',
      _ => status.isEmpty ? 'Dispatched' : status,
    };
  }

  static Tone tone(String status) => switch (status.toLowerCase().trim()) {
    'delivered' || 'delivery' => Tone.emerald,
    'out for delivery' => Tone.purple,
    'dispatched' => Tone.cyan,
    'vehicle assigned' => Tone.amber,
    'in transit' => Tone.blue,
    _ => Tone.slate,
  };
}

/// A vendor from GET /vendors?forSelection=true.
class VendorOption {
  VendorOption(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['companyName', 'name'], 'Vendor');
  String get phone => str(raw, const ['phone', 'mobile', 'mobileNumber']);
  String get contactPerson => str(raw, const ['contactPerson']);
  String get district => str(raw, const ['district', 'city']);
  String get category => str(raw, const ['primaryCategory', 'category']);
  String get status => str(raw, const ['status'], 'active').toLowerCase();
  String get vendorType => str(raw, const ['vendorType'], 'distributor');
  String get vehicleNumber {
    final direct = str(raw, const ['vehicleNumber']);
    if (direct.isNotEmpty) return direct;
    final vehicles = asJsonList(raw['vehicles']);
    return vehicles.isEmpty ? '' : str(vehicles.first, const ['vehicleNumber', 'vehicleNo']);
  }

  String get address => [
    str(raw, const ['address']),
    district,
    str(raw, const ['state']),
    str(raw, const ['pincode', 'zipCode']),
  ].where((s) => s.isNotEmpty).join(', ');

  /// utils/vendorStatus.js → isVendorSelectable (+ the extra pending/rejected filter).
  bool get isSelectable =>
      !const ['inactive', 'blocked', 'declined', 'pending', 'pending_approval', 'rejected'].contains(status);

  /// Rating already given by staff for [orderKey] (vendors[].reviews).
  num? staffRatingFor(String orderKey) {
    for (final r in asJsonList(raw['reviews'])) {
      if (str(r, const ['ratingSource']) == 'rpc_employee' && str(r, const ['orderId']) == orderKey) {
        return numOrNull(r, const ['rating', 'overallExperience']) ?? 0;
      }
    }
    return null;
  }

  /// Staff ratings across [vendors], keyed by order (`ratedOrderMap` on the
  /// web): order review key → stars, for "Vendor Rated (N★)".
  static Map<String, num> staffRatingsByOrder(Iterable<VendorOption> vendors) => {
    for (final v in vendors)
      for (final r in asJsonList(v.raw['reviews']))
        if (str(r, const ['ratingSource']) == 'rpc_employee' && str(r, const ['orderId']).isNotEmpty)
          str(r, const ['orderId']): numOrNull(r, const ['rating']) ?? 0,
  };
}

/// A fleet vehicle from GET /vehicles (vehicle module, optional picker).
class FleetVehicle {
  FleetVehicle(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get number => str(raw, const ['vehicleNo', 'vehicleNumber']);
  String get name => str(raw, const ['vehicleName', 'model']);
  String get type => str(raw, const ['vehicleType']);
  String get driver => str(raw, const ['assignedDriver', 'driverName']);
  String get driverPhone => str(raw, const ['driverContact', 'driverPhone']);
  String get status => str(raw, const ['status'], 'Active');
  bool get isUsable => status != 'Decommissioned' && status != 'Under Maintenance';
}

/// An overpayment record from GET /excess-payments.
class ExcessRecord {
  ExcessRecord(this.raw);
  final Json raw;

  // Keys as the live Payment Details page reads them (no populated fallbacks).
  String get id => str(raw, const ['_id', 'id']);
  String get orderNumber => str(raw, const ['orderNumber']);
  String get customerName => str(raw, const ['customerName']);
  String get customerPhone => str(raw, const ['customerPhone']);
  num get amountPaid => numOr(raw, const ['amountPaid']);
  num get totalOrderAmount => numOr(raw, const ['totalOrderAmount']);

  /// Matches the web KPI: remaining (or the original excess when remaining is 0).
  num get kpiAmount {
    final r = numOr(raw, const ['remainingExcessAmount']);
    return r != 0 ? r : numOr(raw, const ['excessAmount']);
  }

  num get remaining => numOrNull(raw, const ['remainingExcessAmount']) ?? numOr(raw, const ['excessAmount']);
  String get mode => str(raw, const ['paymentMode'], 'Online');
  String get receipt => str(raw, const ['billImage', 'receiptImage']);
  String get paymentDate => str(raw, const ['paymentDate']);
  String get paymentTime => str(raw, const ['paymentTime']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  DateTime? get date => dateOrNull(raw, const ['paymentDate', 'createdAt']);
  String get notes => str(raw, const ['notes']);
  String get status => str(raw, const ['status'], 'active');
}

/// Customer from GET /customers (credit, excess and payment reminders).
class PayCustomer {
  PayCustomer(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get customerId => str(raw, const ['customerId']);
  String get name => str(raw, const ['name', 'fullName'], 'Customer');
  String get mobile => str(raw, const ['mobile', 'phone']);
  String get email => str(raw, const ['email']);
  num get creditLimit => numOr(raw, const ['creditLimit']);
  num get usedCredit => numOr(raw, const ['usedCredit']);
  num get availableCredit =>
      numOrNull(raw, const ['availableCredit']) ?? math.max(0, creditLimit - usedCredit);
  num get excessCredit => numOr(raw, const ['excessCredit']);
  num get creditAlertThreshold => numOr(raw, const ['creditAlertThreshold']);
  String get assignedUserId => idOf(raw['assignedToUser']);

  String get assignedName {
    for (final k in const ['assignedTo', 'staff', 'salesPerson', 'assignedStaff']) {
      final v = raw[k];
      if (v is Map) {
        final n = str(asJson(v), const ['fullName', 'name', 'email']);
        if (n.isNotEmpty) return n;
      } else if (v is String && v.trim().isNotEmpty) {
        return v.trim();
      }
    }
    return '';
  }

  List<Json> get reminders => asJsonList(raw['reminders']);

  static String _digits(String s) {
    final d = s.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  /// Order ↔ customer match used by Payments.jsx (id, phone or name).
  bool matchesOrder(Order o) {
    final oid = idOf(o.raw['customerId']);
    if (oid.isNotEmpty && (oid == id || oid == customerId)) return true;
    final uid = idOf(o.raw['userId']);
    if (uid.isNotEmpty && (uid == id || uid == idOf(raw['userId']))) return true;
    final p = _digits(str(o.raw, const ['customerPhone', 'phone', 'mobile']));
    if (p.isNotEmpty && p == _digits(mobile)) return true;
    final e = str(o.raw, const ['customerEmail', 'email']).toLowerCase();
    if (e.isNotEmpty && e == email.toLowerCase()) return true;
    final n = str(o.raw, const ['customer', 'customerName']).toLowerCase().trim();
    return n.isNotEmpty && n == name.toLowerCase().trim();
  }

  static String digits(String s) => _digits(s);
}
