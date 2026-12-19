import 'dart:math' as math;

import 'package:flutter/material.dart' show DateTimeRange;

import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import 'dispatch_logic.dart' show cleanNum, firstTruthy, jsNumber, jsString, jsTruthy, orStr;

// Literal ports of the data rules of the live Order Management list (web
// component D$e and its helpers f3 / d3 / u3 / E$e / x2 / v2 / y2). Kept free
// of widgets so they can be unit-tested against the web behaviour.

/// `f3`: lower-cased status with the legacy spellings folded in.
String webOrderStatus(dynamic status) {
  final s = jsString(jsTruthy(status) ? status : 'pending').toLowerCase().trim();
  return switch (s) {
    'moved to dispatch' || 'despatch the order' => 'move to dispatch',
    'delivery' => 'delivered',
    'canceled' => 'cancelled',
    _ => s,
  };
}

/// `d3`: the forward pipeline.
const webOrderPipeline = ['pending', 'confirmed', 'move to dispatch', 'dispatched', 'out for delivery', 'delivered'];

/// `u3`: status options (value → label).
const webStatusLabels = {
  'pending': 'Pending',
  'confirmed': 'Confirmed',
  'move to dispatch': 'Move to Dispatch',
  'dispatched': 'Dispatched',
  'out for delivery': 'Out for Delivery',
  'delivered': 'Delivered',
  'cancelled': 'Cancelled',
};

double _n(dynamic v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

num _clean(double v) => cleanNum(v.isNaN ? 0 : v);

/// One row of the list after the web's normalisation (`Ze`): totals rebuilt
/// from priced items, paid / balance fallbacks and the derived payment status.
class ListOrder {
  ListOrder(this.order) {
    final raw = order.raw;
    final items = raw['items'] is List ? asJsonList(raw['items']) : const <Json>[];
    var base = 0.0, gst = 0.0, total = 0.0;
    var priced = false;
    for (final e in items) {
      final q = _n(e['quantity']);
      final qty = q == 0 ? 1.0 : q;
      final p = _n(e['price']);
      final rate = p > 0 ? p : [e['negotiatedPrice'], e['vendorPrice'], e['targetPrice']].map(_n).firstWhere(
        (v) => v != 0,
        orElse: () => 0,
      );
      if (rate > 0) priced = true;
      final pct = e['gstPercent'] != null ? _n(e['gstPercent']) : 18.0;
      final lineBase = qty * rate;
      final lineGst = e['gstAmount'] != null && _n(e['gstAmount']) > 0
          ? _n(e['gstAmount'])
          : (lineBase * pct / 100 * 100).round() / 100;
      final lineTotal = e['itemTotal'] != null && _n(e['itemTotal']) > 0
          ? _n(e['itemTotal'])
          : ((lineBase + lineGst) * 100).round() / 100;
      base += lineBase;
      gst += lineGst;
      total += lineTotal;
    }
    subtotal = _clean(priced ? base : _n(firstTruthy(raw, const ['subtotal', 'sellingPrice'])));
    totalGst = _clean(priced ? gst : _n(raw['totalGst']));
    totalAmount = _clean(priced ? total : _n(firstTruthy(raw, const ['totalAmount', 'sellingPrice'])));
    paidAmount = _clean(
      raw['paidAmount'] != null ? _n(raw['paidAmount']) : _n(firstTruthy(raw, const ['advanceAmount', 'receivedAmount'])),
    );
    balanceAmount = _clean(
      raw['balanceAmount'] != null ? _n(raw['balanceAmount']) : math.max(0, totalAmount - paidAmount).toDouble(),
    );
    sellingPrice = subtotal > 0 ? subtotal : totalAmount;
    phone = orStr(raw, const ['customerPhone', 'phone', 'mobile']);
    final ps = orStr(raw, const ['paymentStatus']);
    paymentStatus = ps.isNotEmpty
        ? ps
        : (balanceAmount == 0 && totalAmount > 0 ? 'paid' : (paidAmount > 0 ? 'partial' : 'pending'));
    final od = orStr(raw, const ['orderDate']);
    final created = orStr(raw, const ['createdAt']);
    orderDate = od.isNotEmpty ? od : (created.isNotEmpty ? created.split('T').first : _ymd(DateTime.now()));
  }

  final Order order;
  Json get raw => order.raw;
  String get id => order.id;

  late final num subtotal;
  late final num totalGst;
  late final num totalAmount;
  late final num paidAmount;
  late final num balanceAmount;
  late final num sellingPrice;
  late final String phone;
  late final String paymentStatus;
  late final String orderDate;

  /// `f3(status)`.
  String get status => webOrderStatus(raw['status']);

  /// The raw status text (`e.status`).
  String get rawStatus => jsString(raw['status']);

  bool get isActive => status != 'delivered' && status != 'cancelled';

  /// Order ID column: `orderNumber || soNumber || id.slice(0, 10).toUpperCase()`.
  String get orderIdLabel {
    final n = orStr(raw, const ['orderNumber', 'soNumber']);
    if (n.isNotEmpty) return n;
    final id = order.id;
    return (id.length > 10 ? id.substring(0, 10) : id).toUpperCase();
  }

  /// `orderNumber || soNumber || 'Order'` (toasts).
  String get toastNumber => orStr(raw, const ['orderNumber', 'soNumber']).ifEmptyThen('Order');

  /// `i3`: the key staff vendor ratings are stored under.
  String get reviewKey => orStr(raw, const ['soNumber', 'orderNumber', '_id', 'id']).trim();

  String get rfqNumber => orStr(raw, const ['rfqNumber']);
  String get customer => orStr(raw, const ['customer']);
  String get deliveryLocation => orStr(raw, const ['deliveryLocation']);
  String get deliveryVendor => orStr(raw, const ['deliveryVendor']);
  String get proofImage => orStr(raw, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']);
  String get cancelReason => orStr(raw, const ['cancelReason']);

  /// Payment & Balance column figures.
  /// `totalAmount || sellingPrice || 0`.
  num get shownTotal => totalAmount != 0 ? totalAmount : sellingPrice;
  num get shownBase => subtotal;

  /// `max(0, creditAmount - creditSettledAmount)`.
  num get creditOut => _clean(math.max(0, _n(raw['creditAmount']) - _n(raw['creditSettledAmount'])).toDouble());

  List<Json> get _pendingRequests => (raw['pendingPayments'] is List ? asJsonList(raw['pendingPayments']) : <Json>[])
      .where((r) => r['status'] == 'pending')
      .toList();

  /// `x2`: credit payment recorded without enough credit.
  bool get paymentFailed =>
      paymentStatus.toLowerCase() == 'failed' || _pendingRequests.any((r) => r['creditInsufficient'] == true);

  /// `v2`: a payment change waits for Accounts.
  bool get paymentWaiting => paymentStatus.toLowerCase() == 'waiting' || _pendingRequests.isNotEmpty;

  /// `y2`: amount of the pending "add" requests.
  num get waitingAmount => _clean(
    _pendingRequests
        .where((r) => jsString(r['action']).ifEmptyThen('add') == 'add')
        .fold<double>(0, (s, r) => s + _n(r['amount'])),
  );

  /// The badge under Payment & Balance.
  String get paymentBadge {
    final n = shownTotal;
    final o = balanceAmount;
    final a = paidAmount;
    if (paymentFailed) return 'FAILED';
    if (paymentWaiting) return 'WAITING';
    if (o == 0 && n > 0) return 'PAID IN FULL';
    if (a <= 0 && o > 0 && creditOut >= o) return 'ON CREDIT';
    if (a > 0 && o > 0) return 'PARTIAL';
    if (n > 0) return 'UNPAID';
    return '—';
  }

  /// "Payment Status" of the export.
  String get exportPaymentStatus {
    if (paymentFailed) return 'Failed';
    if (paymentWaiting) return 'Waiting';
    if (balanceAmount == 0 && shownTotal > 0) return 'Paid';
    if (paidAmount > 0) return 'Partial';
    return 'Unpaid';
  }

  /// One export row (columns of [webOrderExportHeaders]).
  List<Object?> get exportRow => [
    orStr(raw, const ['orderNumber', 'soNumber']),
    customer,
    phone,
    deliveryLocation,
    orStr(raw, const ['product']),
    orStr(raw, const ['quantity']),
    shownTotal,
    paidAmount,
    balanceAmount,
    exportPaymentStatus,
    rawStatus,
    deliveryVendor,
    orderDate,
  ];

  /// The order date the date-range filter reads (local day).
  DateTime? get orderDay {
    final d = DateTime.tryParse(orderDate);
    if (d == null) return null;
    return orderDate.length <= 10 ? d : d.toLocal();
  }

  /// Search box: customer, phone, product, SO / order number, location, vendor.
  bool matches(String query) {
    final q = query.toLowerCase().trim();
    if (q.isEmpty) return true;
    bool has(dynamic v, {bool lower = true}) =>
        v is String && (lower ? v.toLowerCase() : v).contains(q);
    return has(raw['customer']) ||
        has(phone, lower: false) ||
        has(raw['product']) ||
        has(raw['soNumber']) ||
        has(raw['orderNumber']) ||
        has(raw['deliveryLocation']) ||
        has(raw['deliveryVendor']);
  }
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

extension on String {
  String ifEmptyThen(String other) => isEmpty ? other : this;
}

const webOrderExportHeaders = [
  'Order #',
  'Customer',
  'Phone',
  'Delivery Location',
  'Product',
  'Quantity',
  'Total Amount (₹)',
  'Paid Amount (₹)',
  'Balance Amount (₹)',
  'Payment Status',
  'Status',
  'Vendor',
  'Order Date',
];

/// Who is looking at the list (`sw().user` + `Kn().isSuperAdmin`).
class OrdersListViewer {
  OrdersListViewer({required this.user, required this.isSuperAdmin});

  final Json user;
  final bool isSuperAdmin;

  /// `p`: lower-cased role name without spaces, dashes or underscores.
  String get roleKey {
    final role = user['role'];
    final raw = firstTruthy(user, const ['roleName']) ?? (role is Map ? asJson(role)['name'] : role) ?? '';
    return jsString(raw).toLowerCase().trim().replaceAll(RegExp(r'[\s\-_]'), '');
  }

  /// `h`: super admin or an admin role — sees every order.
  bool get isAdmin => isSuperAdmin || roleKey == 'superadmin' || roleKey == 'admin';

  /// `v`: a dispatch role.
  bool get isDispatch => roleKey == 'dispatchmanager' || roleKey == 'dispatch' || roleKey.contains('dispatch');

  bool get _vendorRole => roleKey == 'vendor' || roleKey.contains('vendor') || user['designation'] == 'Vendor';

  /// `y`: vendor login (header tag, cancel attribution, status options).
  bool get isVendorPortal =>
      _vendorRole ||
      jsTruthy(user['vendorId']) ||
      (user['assignedVendors'] is List && (user['assignedVendors'] as List).isNotEmpty);

  /// `b`: vendor login used for the row scope.
  bool get scopesToVendor => _vendorRole || jsTruthy(user['vendorId']);

  /// Header subtitle.
  String get subtitle => isDispatch
      ? 'Dispatch manager flow: manage dispatched & out for delivery orders.'
      : isVendorPortal
      ? 'Vendor flow: view assigned orders and update delivered / cancelled status.'
      : 'Process orders, assign vendors, move to dispatch manager, and track status till delivery.';

  /// Rows the viewer may see (`Ze` scope).
  List<ListOrder> scope(List<ListOrder> all, List<Json> vendors) {
    if (isAdmin) return all;
    if (isDispatch) {
      const stages = {'move to dispatch', 'dispatched', 'out for delivery', 'delivered'};
      return all.where((o) => stages.contains(o.status)).toList();
    }
    if (!scopesToVendor) return all;
    final ids = <String>[];
    final names = <String>[];
    void name(dynamic v) {
      if (jsTruthy(v)) names.add(jsString(v).toLowerCase().trim());
    }

    void id(dynamic v) {
      if (jsTruthy(v)) ids.add(jsString(v));
    }

    final vendorId = jsString(user['vendorId']);
    final email = jsString(user['email']).toLowerCase();
    final fullName = jsString(user['fullName']).toLowerCase();
    final own = vendors.where((e) {
      if (jsTruthy(user['vendorId']) && (jsString(e['_id']) == vendorId || jsString(e['id']) == vendorId)) return true;
      if (jsTruthy(e['userId']) && (e['userId'] == user['_id'] || e['userId'] == user['id'])) return true;
      if (jsTruthy(e['email']) && email.isNotEmpty && jsString(e['email']).toLowerCase() == email) return true;
      return jsTruthy(e['companyName']) && fullName.isNotEmpty && jsString(e['companyName']).toLowerCase() == fullName;
    }).firstOrNull;
    if (own != null) {
      id(own['_id']);
      id(own['id']);
      name(own['companyName']);
      name(own['vendorName']);
      name(own['contactPerson']);
    }
    name(user['fullName']);
    name(user['name']);
    id(user['vendorId']);
    final assigned = user['assignedVendors'];
    if (assigned is List) {
      for (final a in assigned) {
        if (a is Map) {
          final m = asJson(a);
          id(m['_id']);
          id(m['id']);
          name(m['companyName']);
          name(m['name']);
        } else if (a is String) {
          ids.add(a);
        }
      }
    }
    final me = jsString(firstTruthy(user, const ['_id', 'id']));
    if (me.isNotEmpty) {
      for (final e in vendors) {
        final users = e['assignedUsers'];
        final mine =
            (jsTruthy(e['assignedToUser']) && jsString(e['assignedToUser']) == me) ||
            (users is List &&
                users.any((u) => jsString(u is Map ? firstTruthy(asJson(u), const ['_id', 'id']) ?? u : u) == me));
        if (mine) {
          id(e['_id']);
          id(e['id']);
          name(e['companyName']);
          name(e['vendorName']);
          name(e['contactPerson']);
        }
      }
    }
    return all.where((o) {
      final e = o.raw;
      final vid = orStr(e, const [
        'deliveryVendorId',
        'dispatchDetails.vendorId',
        'assignedVendorId',
        'assignedVendor',
        'vendorId',
      ]).trim();
      final vname = orStr(e, const [
        'deliveryVendor',
        'dispatchDetails.vendorName',
        'assignedVendorName',
        'vendorName',
        'vendor',
      ]).toLowerCase().trim();
      if (vid.isNotEmpty && ids.contains(vid)) return true;
      if (vname.isNotEmpty && names.any((n) => n.isNotEmpty && (vname == n || vname.contains(n) || n.contains(vname)))) {
        return true;
      }
      if (e['vendorQuotations'] is List &&
          asJsonList(e['vendorQuotations']).any(
            (q) => ids.contains(jsString(q['vendorId'])) || names.contains(orStr(q, const ['vendorName']).toLowerCase().trim()),
          )) {
        return true;
      }
      if (e['items'] is List &&
          asJsonList(e['items']).any(
            (i) =>
                (jsTruthy(i['vendorId']) && ids.contains(jsString(i['vendorId']))) ||
                (jsTruthy(i['vendorName']) && names.contains(jsString(i['vendorName']).toLowerCase().trim())),
          )) {
        return true;
      }
      return ids.isEmpty && names.isEmpty;
    }).toList();
  }

  /// `E$e`: the options of a row's Order Status select (current status first).
  List<String> statusOptions(String status) {
    final i = webOrderStatus(status);
    if (i == 'delivered' || i == 'cancelled') return const [];
    List<String> known(Iterable<String> v) => v.where(webStatusLabels.containsKey).toList();
    if (isDispatch) {
      return known(switch (i) {
        'out for delivery' => const ['out for delivery', 'delivered'],
        'dispatched' => const ['dispatched', 'out for delivery'],
        'move to dispatch' => const ['move to dispatch', 'dispatched'],
        _ => [i],
      });
    }
    if (isVendorPortal) {
      final out = known([i]);
      if (i == 'dispatched') {
        out.addAll(const ['out for delivery', 'delivered']);
      } else if (i == 'out for delivery') {
        out.add('delivered');
      }
      if (isAdmin && !out.contains('cancelled')) out.add('cancelled');
      return out;
    }
    final a = webOrderPipeline.indexOf(i);
    if (a == -1) return webStatusLabels.keys.toList();
    final out = known([i, if (a + 1 < webOrderPipeline.length) webOrderPipeline[a + 1]]);
    if (isAdmin && !out.contains('cancelled')) out.add('cancelled');
    return out;
  }
}

/// The step check of the status select (`at`) before anything is sent. Returns
/// the warning to show, or null when the move may go ahead.
String? statusMoveWarning(ListOrder o, String target, {required bool isAdmin}) {
  final cur = o.status;
  final s = webOrderStatus(target);
  if (cur == s) return '';
  if (cur == 'delivered') {
    return 'Delivered orders are completed and sealed under the No Return Policy. Status cannot be modified.';
  }
  if (cur == 'cancelled') return 'Cancelled orders cannot be modified.';
  if (s == 'cancelled') return isAdmin ? null : 'Access denied. Only Superadmin has permission to cancel orders.';
  if (s == 'out for delivery' && cur != 'dispatched') {
    return 'Cannot move to "Out for Delivery" before "Dispatched". The order must be Dispatched first.';
  }
  final c = webOrderPipeline.indexOf(cur);
  final l = webOrderPipeline.indexOf(s);
  if (c != -1 && l != -1) {
    if (l < c) {
      final from = o.rawStatus.isEmpty ? 'Pending' : o.rawStatus;
      return 'Order status cannot be moved backwards from "$from" to "$target". Order progression is forward-only.';
    }
    if (l > c + 1) {
      final next = webStatusLabels[webOrderPipeline[c + 1]] ?? webOrderPipeline[c + 1];
      return 'Cannot skip stages. You must follow the sequence: Pending → Confirmed → Move to Dispatch → '
          'Dispatched → Out for Delivery → Delivered. The next valid status is "$next".';
    }
  }
  return null;
}

/// Active / history tab rows, then the history sub-filter.
List<ListOrder> tabRows(List<ListOrder> rows, {required String tab, required String history}) {
  if (tab == 'active') return rows.where((o) => o.isActive).toList();
  return rows.where((o) {
    final t = o.status;
    return history == 'delivered'
        ? t == 'delivered'
        : history == 'cancelled'
        ? t == 'cancelled'
        : (t == 'delivered' || t == 'cancelled');
  }).toList();
}

/// Search + From / To date filter (`Qe`), whole days inclusive.
List<ListOrder> filterRows(List<ListOrder> rows, {String query = '', DateTimeRange? range}) => rows.where((o) {
  if (range != null) {
    final d = o.orderDay;
    if (d == null) return false;
    final from = DateTime(range.start.year, range.start.month, range.start.day);
    final to = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59, 999);
    if (d.isBefore(from) || d.isAfter(to)) return false;
  }
  return o.matches(query);
}).toList();

/// The three KPI cards (`it`).
({num total, num paid, num balance}) listTotals(List<ListOrder> rows) {
  var total = 0.0, paid = 0.0, balance = 0.0;
  for (final o in rows) {
    total += o.shownTotal;
    paid += o.paidAmount;
    balance += o.balanceAmount;
  }
  return (total: _clean(total), paid: _clean(paid), balance: _clean(balance));
}
