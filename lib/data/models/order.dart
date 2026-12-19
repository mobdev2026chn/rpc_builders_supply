import '../../core/utils/json.dart';
import '../../widgets/common.dart';

/// Order status vocabulary shared by MyOrders.jsx (customer) and
/// Orders.jsx (staff). Values are normalised the same way the web does.
class OrderStatus {
  OrderStatus._();

  static const pending = 'pending';
  static const confirmed = 'confirmed';
  static const moveToDispatch = 'move to dispatch';
  static const dispatched = 'dispatched';
  static const outForDelivery = 'out for delivery';
  static const delivered = 'delivered';
  static const cancelled = 'cancelled';

  /// Forward pipeline (staff can advance one step at a time).
  static const pipeline = [pending, confirmed, moveToDispatch, dispatched, outForDelivery, delivered];

  static String normalize(String raw) {
    final s = raw.toLowerCase().trim();
    if (s == 'moved to dispatch' || s == 'despatch the order' || s == 'move to dispatch') return moveToDispatch;
    if (s == 'delivery' || s == 'delivered') return delivered;
    if (s == 'canceled' || s == 'cancelled') return cancelled;
    if (s.isEmpty) return pending;
    return s;
  }

  static String customerLabel(String status) => switch (normalize(status)) {
        pending => 'Pending Confirmation',
        confirmed => 'Confirmed',
        moveToDispatch => 'Moved to Dispatch',
        dispatched => 'Dispatched',
        outForDelivery => 'Out for Delivery',
        delivered => 'Delivered',
        cancelled => 'Cancelled',
        final other => _title(other),
      };

  static String staffLabel(String status) => switch (normalize(status)) {
        pending => 'Pending',
        confirmed => 'Confirmed',
        moveToDispatch => 'Move to Dispatch',
        dispatched => 'Dispatched',
        outForDelivery => 'Out for Delivery',
        delivered => 'Delivered',
        cancelled => 'Cancelled',
        final other => _title(other),
      };

  static Tone tone(String status) => switch (normalize(status)) {
        pending => Tone.amber,
        confirmed => Tone.blue,
        moveToDispatch => Tone.purple,
        dispatched => Tone.cyan,
        outForDelivery => Tone.indigo,
        delivered => Tone.emerald,
        cancelled => Tone.rose,
        _ => Tone.slate,
      };

  /// Timeline labels on the customer order card.
  static const timeline = ['Pending', 'Confirmed', 'To Dispatch', 'Dispatched', 'Out for Delivery', 'Delivered'];

  static int stepIndex(String status) => pipeline.indexOf(normalize(status));

  static String? next(String status) {
    final i = stepIndex(status);
    if (i < 0 || i >= pipeline.length - 1) return null;
    return pipeline[i + 1];
  }

  static String _title(String s) =>
      s.split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
}

class OrderItem {
  OrderItem(this.raw);
  final Json raw;

  String get name => str(raw, const ['name', 'productName'], 'Item');
  num get quantity => numOr(raw, const ['quantity'], 1);
  String get unit => str(raw, const ['unit']);
  /// Web: `price > 0 ? price : negotiatedPrice || vendorPrice || targetPrice || 0`.
  num get price {
    final p = numOr(raw, const ['price']);
    if (p > 0) return p;
    for (final k in const ['negotiatedPrice', 'vendorPrice', 'targetPrice']) {
      final v = numOr(raw, [k]);
      if (v != 0) return v;
    }
    return 0;
  }
  num get gstPercent => numOr(raw, const ['gstPercent'], 18);
  num get gstAmount => numOr(raw, const ['gstAmount']);
  num get itemTotal {
    final t = numOr(raw, const ['itemTotal']);
    if (t > 0) return t;
    final base = price * quantity;
    return base + (gstAmount > 0 ? gstAmount : base * gstPercent / 100);
  }

  String get vendorName => str(raw, const ['vendorName']);
}

class OrderPayment {
  OrderPayment(this.raw);
  final Json raw;

  num get amount => numOr(raw, const ['amount']);
  String get mode => str(raw, const ['paymentMode', 'mode']);
  DateTime? get date => dateOrNull(raw, const ['paymentDate', 'date', 'createdAt']);
  String get status => str(raw, const ['paymentStatus', 'status']);
  String get collectedBy => str(raw, const ['collectedBy', 'recordedBy']);
}

/// A sales order (GET /orders/my-orders for customers, GET /orders for staff).
class Order {
  Order(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get number => str(raw, const ['orderNumber', 'soNumber'], 'Order');
  String get rfqNumber => str(raw, const ['rfqNumber']);
  String get status => OrderStatus.normalize(str(raw, const ['status']));
  String get customerName => str(raw, const ['customer', 'customerName']);
  String get customerPhone => str(raw, const ['customerPhone', 'phone']);
  String get customerEmail => str(raw, const ['customerEmail', 'email']);
  String get productSummary => str(raw, const ['product']);
  String get quantitySummary => str(raw, const ['quantity']);
  String get deliveryLocation => str(raw, const ['deliveryLocation']);
  String get deliveryPincode => str(raw, const ['deliveryPincode']);
  String get deliveryVendor => str(raw, const ['deliveryVendor', 'deliveryVendor.companyName']);
  String get vehicle => str(raw, const ['vehicle', 'vehicle.vehicleNumber', 'dispatchDetails.vehicleNumber']);
  String get deliveryPerson =>
      str(raw, const ['deliveryPersonName', 'dispatchDetails.deliveryPersonName', 'deliveryBoy', 'driver']);
  String get deliveryPersonPhone => str(raw, const ['deliveryPersonPhone', 'dispatchDetails.deliveryPersonPhone']);
  String get expectedDelivery => str(raw, const ['expectedDelivery']);
  String get cancelReason => str(raw, const ['cancelReason']);
  String get paymentMode => str(raw, const ['paymentMode']);
  String get rawPaymentStatus => str(raw, const ['paymentStatus']);

  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  DateTime? get orderDate => dateOrNull(raw, const ['orderDate', 'createdAt']);

  List<OrderItem> get items => asJsonList(raw['items']).map(OrderItem.new).toList();
  List<OrderPayment> get payments => asJsonList(raw['payments']).map(OrderPayment.new).toList();

  bool get isPast => status == OrderStatus.delivered || status == OrderStatus.cancelled;
  bool get canCustomerCancel => status == OrderStatus.pending;
  bool get isRated => raw['customerRating'] is Map && asJson(raw['customerRating'])['overall'] != null;

  num get subtotal {
    final s = numOr(raw, const ['subtotal']);
    if (s > 0) return s;
    return items.fold<num>(0, (sum, i) => sum + i.price * i.quantity);
  }

  num get totalGst => numOr(raw, const ['totalGst']);

  num get total {
    final t = numOr(raw, const ['totalAmount', 'sellingPrice']);
    if (t > 0) return t;
    return items.fold<num>(0, (sum, i) => sum + i.itemTotal);
  }

  num get paid {
    final p = numOrNull(raw, const ['paidAmount']);
    if (p != null) return p;
    return payments.fold<num>(0, (sum, p) => sum + p.amount);
  }

  num get balance {
    final b = numOrNull(raw, const ['balanceAmount']);
    if (b != null) return b;
    final v = total - paid;
    return v < 0 ? 0 : v;
  }

  /// paid / partial / pending — the badge on MyOrders.jsx.
  String get paymentState {
    if (rawPaymentStatus.toLowerCase() == 'waiting') return 'waiting';
    if (total > 0 && balance <= 0) return 'paid';
    if (paid > 0) return 'partial';
    return 'pending';
  }

  static Tone paymentTone(String state) => switch (state) {
        'paid' => Tone.emerald,
        'partial' => Tone.amber,
        'waiting' => Tone.orange,
        _ => Tone.rose,
      };

  static String paymentLabel(String state) => switch (state) {
        'paid' => 'Paid',
        'partial' => 'Partial',
        'waiting' => 'Waiting Approval',
        _ => 'Payment Pending',
      };
}
