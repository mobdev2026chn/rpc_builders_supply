import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'crm_records_models.dart';

// Pure helpers behind the Customer detail page — literal ports of the
// useMemo / helper chain of the live web component (`_3`, CustomerDetail):
// which orders and RFQs belong to the customer, the payment summary, the
// order status / payment status tags, the order payment logs and the
// activity timeline. Kept free of widgets so they can be unit tested.

// ─── JavaScript-style value helpers ──────────────────────────────────────────

/// JavaScript truthiness of a JSON value.
bool jsTruthy(dynamic v) =>
    v != null && v != false && v != 0 && !(v is String && v.isEmpty) && !(v is double && v.isNaN);

/// `String(v || '')` — a populated object becomes "[object Object]".
String jsText(dynamic v) {
  if (!jsTruthy(v)) return '';
  if (v is Map) return '[object Object]';
  if (v is List) return v.map((e) => e is Map ? '[object Object]' : '$e').join(',');
  return '$v';
}

/// `a || b || c` over the keys of [j], as text.
String jsOr(Json j, List<String> keys, [String fallback = '']) {
  for (final k in keys) {
    final v = j[k];
    if (jsTruthy(v)) return jsText(v);
  }
  return fallback;
}

/// `Number(v)` with NaN read as 0.
num jsNum(dynamic v) {
  if (v is num) return v.isNaN ? 0 : v;
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return 0;
    return num.tryParse(t) ?? 0;
  }
  return 0;
}

/// The web's `gr`: digits only, last 10.
String phoneKey(dynamic v) {
  final d = jsText(v).replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

/// `dayjs(v)` for date strings / epoch numbers (null when invalid).
DateTime? jsDate(dynamic v) {
  if (v is String && v.trim().isNotEmpty) return DateTime.tryParse(v.trim())?.toLocal();
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt()).toLocal();
  return null;
}

/// The web's `m1`: `₹` + toLocaleString('en-IN').
String rupees(num value) => Fmt.inr(value);

/// CSS `text-transform: capitalize`.
String cssCapitalize(String s) => s.replaceAllMapped(RegExp(r'(^|\s)(\S)'), (m) => '${m[1]}${m[2]!.toUpperCase()}');

// ─── Which orders / RFQs belong to the customer (`_r` / `vr`) ────────────────

/// Customer identity keys used by the matcher.
class _Who {
  _Who(Json c)
    : phone = phoneKey(jsOr(c, const ['mobile', 'phone'])),
      email = jsText(c['email']).trim().toLowerCase(),
      name = jsOr(c, const ['name', 'customerName']).trim().toLowerCase(),
      code = jsText(c['customerId']).trim().toLowerCase(),
      id = jsOr(c, const ['_id', 'id']).trim();
  final String phone;
  final String email;
  final String name;
  final String code;
  final String id;

  bool matches({
    required String phone,
    required String email,
    required String name,
    required String code,
    required String userId,
  }) {
    if (this.phone.isNotEmpty && phone.isNotEmpty && this.phone.length >= 10 && this.phone == phone) return true;
    if (this.email.isNotEmpty && email.isNotEmpty && this.email == email) return true;
    if (this.code.isNotEmpty && code.isNotEmpty && this.code == code) return true;
    if (id.isNotEmpty && (code == id || userId == id)) return true;
    if (this.name.isNotEmpty && name.isNotEmpty && this.name == name) {
      return !((this.phone.isNotEmpty && phone.isNotEmpty && this.phone != phone) ||
          (this.email.isNotEmpty && email.isNotEmpty && this.email != email));
    }
    return false;
  }
}

/// The customer's orders (web `_r`): phone, email, customer code / id, else
/// the same name without a conflicting phone or email.
List<OrderRecord> customerDetailOrders(CustomerRecord customer, List<OrderRecord> orders) {
  final who = _Who(customer.raw);
  return orders.where((o) {
    final a = o.raw;
    return who.matches(
      phone: phoneKey(jsOr(a, const ['customerPhone', 'phone', 'mobile', 'customerMobile'])),
      email: jsOr(a, const ['customerEmail', 'email']).trim().toLowerCase(),
      name: jsOr(a, const ['customer', 'customerName']).trim().toLowerCase(),
      code: jsText(a['customerId']).trim().toLowerCase(),
      userId: jsText(a['userId']).trim(),
    );
  }).toList();
}

/// The customer's RFQs (web `vr`), same rule over the RFQ fields.
List<RfqRecord> customerDetailRfqs(CustomerRecord customer, List<RfqRecord> rfqs) {
  final who = _Who(customer.raw);
  return rfqs.where((r) {
    final a = r.raw;
    return who.matches(
      phone: phoneKey(jsOr(a, const ['phone', 'mobile'])),
      email: jsText(a['email']).trim().toLowerCase(),
      name: jsOr(a, const ['customerName', 'name']).trim().toLowerCase(),
      code: jsText(a['customerId']).trim().toLowerCase(),
      userId: jsText(a['userId']).trim(),
    );
  }).toList();
}

// ─── Order money / status ─────────────────────────────────────────────────────

/// `Number(o.totalAmount || o.sellingPrice || 0)`.
num orderTotal(Json o) => jsNum(jsTruthy(o['totalAmount']) ? o['totalAmount'] : o['sellingPrice']);

/// `paidAmount` when present, else `advanceAmount || receivedAmount || 0`.
num orderPaid(Json o) {
  final p = o['paidAmount'];
  if (p != null) return jsNum(p);
  return jsNum(jsTruthy(o['advanceAmount']) ? o['advanceAmount'] : o['receivedAmount']);
}

/// `balanceAmount` when present, else max(0, total - paid).
num orderBalance(Json o) {
  final b = o['balanceAmount'];
  if (b != null) return jsNum(b);
  final d = orderTotal(o) - orderPaid(o);
  return d > 0 ? d : 0;
}

/// A coloured tag (antd preset colour names).
class CustomerTag {
  const CustomerTag(this.label, this.color);
  final String label;
  final Color color;
}

const tagGreen = Color(0xFF16A34A);
const tagOrange = Color(0xFFEA580C);
const tagRed = Color(0xFFDC2626);
const tagBlue = Color(0xFF2563EB);
const tagPurple = Color(0xFF7C3AED);
const tagCyan = Color(0xFF0891B2);
const tagGeekBlue = Color(0xFF2F54EB);
const tagGold = Color(0xFFCA8A04);
const tagMagenta = Color(0xFFDB2777);
const tagVolcano = Color(0xFFEA580C);
const tagGrey = Color(0xFF64748B);

/// Payment status of an order (web `Hr`).
CustomerTag orderPaymentTag(Json o) {
  final s = jsText(o['paymentStatus']).toLowerCase().trim();
  if (s == 'paid') return const CustomerTag('Paid', tagGreen);
  if (s == 'partial' || s == 'partially paid') return const CustomerTag('Partial', tagOrange);
  if (s == 'pending') return const CustomerTag('Pending', tagRed);
  final total = orderTotal(o);
  final paid = orderPaid(o);
  if (total > 0 && paid >= total) return const CustomerTag('Paid', tagGreen);
  if (paid > 0) return const CustomerTag('Partial', tagOrange);
  return const CustomerTag('Pending', tagRed);
}

bool _delivered(Json o) =>
    const {'delivered', 'delivery', 'completed'}.contains(jsText(o['status']).toLowerCase().trim());

bool _settled(Json o) {
  if (orderPaymentTag(o).label == 'Paid') return true;
  final total = orderTotal(o);
  return total > 0 && (orderBalance(o) <= 0 || orderPaid(o) >= total);
}

bool _cancelled(Json o) =>
    const {'cancelled', 'canceled', 'rejected'}.contains(jsText(o['status']).toLowerCase().trim());

/// Order History (web `Jr`): cancelled / rejected, or delivered and settled.
/// Everything else is a Current Order (`qr`).
bool orderInHistory(Json o) => _cancelled(o) || (_delivered(o) && _settled(o));

/// Web `f3`: normalised order status key.
String orderStatusKey(String status) {
  final t = (status.isEmpty ? 'pending' : status).toLowerCase().trim();
  if (t == 'moved to dispatch' || t == 'despatch the order') return 'move to dispatch';
  if (t == 'delivery') return 'delivered';
  if (t == 'canceled') return 'cancelled';
  return t;
}

/// Current Orders "Order Status" tag (web `u3` list).
CustomerTag currentOrderStatusTag(String status) {
  final key = orderStatusKey(status);
  return switch (key) {
    'pending' => const CustomerTag('Pending', tagGold),
    'confirmed' => const CustomerTag('Confirmed', tagBlue),
    'move to dispatch' => const CustomerTag('Move to Dispatch', tagPurple),
    'dispatched' => const CustomerTag('Dispatched', tagCyan),
    'out for delivery' => const CustomerTag('Out for Delivery', tagBlue),
    'delivered' => const CustomerTag('Delivered', tagGreen),
    'cancelled' => const CustomerTag('Cancelled', tagRed),
    _ => CustomerTag(status.isEmpty ? 'Pending' : status, tagGold),
  };
}

/// Order History / negotiation status colour (web `Vr`).
Color historyStatusColor(String status) {
  final t = status.toLowerCase().trim();
  if (t == 'delivered' || t == 'completed' || t == 'delivery') return tagGreen;
  if (t == 'cancelled' || t == 'canceled') return tagRed;
  if (t == 'confirmed') return tagBlue;
  if (t == 'move to dispatch' || t == 'moved to dispatch') return tagPurple;
  if (t == 'dispatched') return tagCyan;
  if (t == 'out for delivery') return tagGeekBlue;
  if (t == 'pending') return tagGold;
  return tagGrey;
}

/// Orders search + sort (web `Xr`): order number / product / status contain
/// the text; newest first (`date-desc`).
List<OrderRecord> searchCustomerOrders(List<OrderRecord> orders, String query) {
  final q = query.trim().toLowerCase();
  var list = [...orders];
  if (q.isNotEmpty) {
    list = list.where((o) {
      final r = o.raw;
      final number = jsOr(r, const ['orderNumber', 'soNumber', '_id', 'id']).toLowerCase();
      final product = jsText(r['product']).toLowerCase();
      final status = jsText(r['status']).toLowerCase();
      return number.contains(q) || product.contains(q) || status.contains(q);
    }).toList();
  }
  int at(OrderRecord o) => jsDate(jsOr(o.raw, const ['orderDate', 'createdAt']))?.millisecondsSinceEpoch ?? 0;
  list.sort((a, b) => at(b).compareTo(at(a)));
  return list;
}

/// The order's date column: `createdAt || orderDate` as DD MMM YYYY.
String orderDateText(Json o) {
  final raw = jsOr(o, const ['createdAt', 'orderDate']);
  if (raw.isEmpty) return '—';
  final d = jsDate(raw);
  return d == null ? raw : Fmt.date(d);
}

/// The products column of Order History.
String orderProductsText(Json o) {
  final product = jsText(o['product']);
  if (product.isNotEmpty) return product;
  final products = asJsonList(o['products']);
  if (products.isNotEmpty) return products.map((p) => jsOr(p, const ['name', 'productName'])).join(', ');
  final items = asJsonList(o['items']);
  if (items.isNotEmpty) return items.map((p) => jsText(p['name'])).join(', ');
  return '—';
}

// ─── Payment summary (web `ni`) ───────────────────────────────────────────────

class CustomerDetailTotals {
  const CustomerDetailTotals(this.total, this.paid);
  final num total;
  final num paid;
  num get balance => total - paid > 0 ? total - paid : 0;
}

/// Total / Advance / Balance on the Overview: summed over the customer's
/// orders that are not exactly "cancelled", else the customer's own amounts.
CustomerDetailTotals customerDetailTotals(CustomerRecord customer, List<OrderRecord> orders) {
  num total = 0;
  num paid = 0;
  var count = 0;
  for (final o in orders) {
    if (jsText(o.raw['status']).toLowerCase() == 'cancelled') continue;
    count++;
    total += orderTotal(o.raw);
    paid += orderPaid(o.raw);
  }
  final t = count > 0 ? total : jsNum(customer.raw['totalAmount']);
  final p = count > 0 ? paid : jsNum(customer.raw['paidAmount']);
  return CustomerDetailTotals(t, p < t ? p : t);
}

// ─── Order detail (expanded row, web `ti`) ────────────────────────────────────

/// The order's item lines: items, else products, else one line built from
/// the order's own product / amount.
List<Json> orderLineItems(Json o) {
  final items = asJsonList(o['items']);
  if (items.isNotEmpty) return items;
  final products = asJsonList(o['products']);
  if (products.isNotEmpty) return products;
  final total = orderTotal(o);
  return [
    {
      'name': jsOr(o, const ['product'], 'Building Material Supply Item'),
      'specs': jsText(o['specs']),
      'quantity': jsTruthy(o['quantity']) ? o['quantity'] : 1,
      'unit': jsOr(o, const ['unit'], 'units'),
      'price': jsTruthy(total) ? total : (o['sellingPrice'] ?? 0),
    },
  ];
}

/// The order's payment logs (web `ei`): the order's payments plus the
/// customer's payments for this order (by order id or number) that are not
/// already listed, sorted by S.No.
List<Json> orderPaymentLogs(Json o, CustomerRecord customer) {
  final own = asJsonList(o['payments']);
  final id = jsOr(o, const ['_id', 'id']);
  final number = jsOr(o, const ['orderNumber', 'soNumber']).toLowerCase().trim();
  final extra = asJsonList(customer.raw['payments']).where((p) {
    final pid = jsText(p['orderId']);
    final pn = jsText(p['orderNumber']).toLowerCase().trim();
    return (id.isNotEmpty && pid.isNotEmpty && id == pid) ||
        (number.isNotEmpty && pn.isNotEmpty && (number == pn || pn.contains(number) || number.contains(pn)));
  });
  final list = [...own];
  for (final t in extra) {
    final dup = list.any((e) {
      if (jsTruthy(t['_id']) && jsTruthy(e['_id']) && jsText(t['_id']) == jsText(e['_id'])) return true;
      final a = jsNum(jsTruthy(e['amount']) ? e['amount'] : e['paidAmount']);
      final b = jsNum(jsTruthy(t['amount']) ? t['amount'] : t['paidAmount']);
      String day(String s) => s.length > 10 ? s.substring(0, 10) : s;
      final da = day(jsOr(e, const ['paymentDate', 'date']));
      final db = day(jsOr(t, const ['date', 'paymentDate']));
      return a == b && da == db && a > 0;
    });
    if (dup) continue;
    final date = t['date'] ?? t['paymentDate'];
    list.add({
      '_id': t['_id'],
      'sno': t['sno'],
      'amount': jsTruthy(t['amount']) ? t['amount'] : (jsTruthy(t['paidAmount']) ? t['paidAmount'] : 0),
      'paidAmount': jsTruthy(t['paidAmount']) ? t['paidAmount'] : (jsTruthy(t['amount']) ? t['amount'] : 0),
      'balanceAmount': t['balanceAmount'] ?? 0,
      'date': date,
      'paymentDate': jsTruthy(t['date'])
          ? t['date']
          : (jsTruthy(t['paymentDate']) ? t['paymentDate'] : t['recordedAt']),
      'time': jsOr(t, const ['time', 'paymentTime']),
      'paymentTime': jsOr(t, const ['time', 'paymentTime']),
      'paymentMode': jsOr(t, const ['paymentMode', 'mode'], 'gpay'),
      'paymentStatus': jsOr(t, const ['paymentStatus'], 'paid'),
      'billImage': jsText(t['billImage']),
      'receiptImage': jsText(t['billImage']),
      'comments': jsOr(t, const ['comments', 'notes']),
      'notes': jsOr(t, const ['comments', 'notes']),
      'recordedBy': jsOr(t, const ['recordedBy'], 'Staff'),
      'recordedAt': jsTruthy(t['recordedAt']) ? t['recordedAt'] : t['date'],
    });
  }
  list.sort((a, b) => jsNum(a['sno']).compareTo(jsNum(b['sno'])));
  return list;
}

/// Web `oT`: payment mode label (credit wins, then the known modes).
String paymentModeText(String mode, String type) {
  final n = mode.trim().toLowerCase();
  final r = type.trim().toLowerCase();
  if (n.contains('credit') || r.contains('credit')) return 'Credit';
  if (n == 'cash') return 'Cash';
  if (n == 'card') return 'Card';
  if (n == 'upi') return 'UPI';
  if (n == 'cheque' || n == 'check') return 'Cheque';
  if (n == 'bank transfer') return 'Bank Transfer';
  if (n.isEmpty || const ['online', 'online payment', 'gpay'].contains(n)) return 'Online Payment';
  return n.replaceAllMapped(RegExp(r'\b\w'), (m) => m[0]!.toUpperCase());
}

/// The payment-mode tag colour of the logs table.
Color paymentModeColor(String label) => switch (label) {
  'Cash' => tagGreen,
  'Card' => tagPurple,
  'Credit' => tagOrange,
  'UPI' => tagCyan,
  'Cheque' => tagGeekBlue,
  _ => tagBlue,
};

// ─── Customer RFQs ────────────────────────────────────────────────────────────

/// RFQ "Est. Amount": estimatedAmount || totalAmount || amount || subtotal.
num rfqEstimate(Json r) => jsNum(jsOr(r, const ['estimatedAmount', 'totalAmount', 'amount', 'subtotal'], '0'));

/// RFQ list status tag colour.
Color rfqStatusColor(String status) => switch (status) {
  'Accepted' || 'Converted to Order' => tagGreen,
  'Rejected' => tagRed,
  _ => tagGold,
};

// ─── Who may manage notes / tasks (web `ur`) ─────────────────────────────────

/// Notes and tasks are managed by the assigned staff (matched by full name,
/// name or email) or a super admin, and only once the customer is assigned.
bool customerManageable({required String assignedTo, required bool superAdmin, required Json user}) {
  final a = assignedTo.trim().toLowerCase();
  if (a.isEmpty) return false;
  if (superAdmin) return true;
  if (user.isEmpty) return false;
  return a == jsText(user['fullName']).trim().toLowerCase() ||
      a == jsText(user['name']).trim().toLowerCase() ||
      a == jsText(user['email']).trim().toLowerCase();
}

/// Note author choices (web `N1`): active "Sales and Purchase" staff (or the
/// assigned person), sales / purchase designations first, then by name; the
/// assigned name is added when it is not a listed user.
List<String> noteAuthorOptions(List<Json> users, String assignedTo) {
  final want = assignedTo.trim().toLowerCase();
  String nameOf(Json u) => jsOr(u, const ['fullName', 'name', 'email']);
  String designationOf(Json u) {
    final role = u['role'];
    return jsOr(u, const ['designation']).isNotEmpty
        ? jsText(u['designation'])
        : (role is Map ? jsText(role['designation']) : '');
  }

  bool eligible(Json u) {
    if (u['isActive'] == false) return false;
    final role = u['role'];
    final roleObj = role is Map ? asJson(role) : const <String, dynamic>{};
    final roleName = jsOr(roleObj, const ['name']).isNotEmpty
        ? jsOr(roleObj, const ['name'])
        : jsOr(u, const ['roleName'], role is String ? role : '');
    final designation = designationOf(u).toLowerCase().trim();
    final name = nameOf(u).trim().toLowerCase();
    if (want.isNotEmpty && (name == want || jsText(u['email']).toLowerCase() == want)) return true;
    if (roleName.toLowerCase().trim() == 'customer' || designation == 'customer') return false;
    return designation.replaceAll('&', 'and').replaceAll(RegExp(r'[\s_-]+'), ' ').trim() == 'sales and purchase';
  }

  final list = users.where(eligible).toList()
    ..sort((x, y) {
      final dx = designationOf(x).toLowerCase();
      final dy = designationOf(y).toLowerCase();
      final sx = dx.contains('sales') || dx.contains('purchase');
      final sy = dy.contains('sales') || dy.contains('purchase');
      if (sx && !sy) return -1;
      if (!sx && sy) return 1;
      return nameOf(x).toLowerCase().compareTo(nameOf(y).toLowerCase());
    });
  final labels = <String>[];
  for (final u in list) {
    final n = nameOf(u).isEmpty ? 'Staff' : nameOf(u);
    if (!labels.contains(n)) labels.add(n);
  }
  if (want.isNotEmpty && !labels.any((l) => l.toLowerCase() == want)) labels.insert(0, assignedTo.trim());
  return labels;
}

// ─── Activity Logs (web `ci`) ─────────────────────────────────────────────────

class CustomerActivity {
  const CustomerActivity({
    required this.id,
    required this.action,
    required this.description,
    required this.performedBy,
    required this.timestamp,
    required this.source,
  });
  final String id;
  final String action;
  final String description;
  final String performedBy;
  final DateTime timestamp;
  final String source;
}

String _inrPlain(num v) => Fmt.number(v);

/// The customer's activity timeline, newest first: activity logs, payments,
/// notes, follow-ups, orders and RFQs (each skipped when a direct log of the
/// same kind sits within a minute), plus the profile-created entry.
List<CustomerActivity> customerActivityLog(
  CustomerRecord customer,
  List<OrderRecord> orders,
  List<RfqRecord> rfqs, {
  DateTime? now,
}) {
  final c = customer.raw;
  final clock = now ?? DateTime.now();
  final created = jsDate(c['createdAt']) ?? clock;
  DateTime when(dynamic v) => jsDate(v) ?? created;

  final logs = <CustomerActivity>[
    for (final (i, e) in asJsonList(c['activityLogs']).indexed)
      CustomerActivity(
        id: jsOr(e, const ['_id'], 'log-$i'),
        action: jsOr(e, const ['action'], 'Activity Recorded'),
        description: jsText(e['description']),
        performedBy: jsOr(e, const ['performedBy'], 'Staff'),
        timestamp: jsTruthy(e['timestamp']) ? when(e['timestamp']) : created,
        source: 'direct',
      ),
  ];
  bool near(String word, DateTime t) =>
      logs.any((e) => e.action.toLowerCase().contains(word) && e.timestamp.difference(t).inMilliseconds.abs() < 60000);
  bool nearAny(List<String> words, DateTime t) => logs.any(
    (e) =>
        words.any((w) => e.action.toLowerCase().contains(w)) && e.timestamp.difference(t).inMilliseconds.abs() < 60000,
  );

  final out = <CustomerActivity>[...logs];
  for (final (i, p) in asJsonList(c['payments']).indexed) {
    final t = when(jsOr(p, const ['recordedAt', 'date']));
    if (near('payment', t)) continue;
    final amount = jsNum(jsTruthy(p['paidAmount']) ? p['paidAmount'] : p['amount']);
    final mode = jsOr(p, const ['paymentMode', 'mode'], 'cash').toUpperCase();
    final status = jsOr(p, const ['paymentStatus', 'type'], 'paid').toUpperCase();
    final order = jsOr(p, const ['orderNumber', 'orderId']);
    final notes = jsText(p['notes']);
    out.add(
      CustomerActivity(
        id: 'pay-${jsTruthy(p['_id']) ? jsText(p['_id']) : i}',
        action: 'Payment Recorded',
        description:
            'Payment of ₹${_inrPlain(amount)} received ($mode, Status: $status)'
            '${order.isNotEmpty ? ' for Order $order' : ''}${notes.isNotEmpty ? ' — "$notes"' : ''}',
        performedBy: jsOr(p, const ['recordedBy'], 'Staff'),
        timestamp: t,
        source: 'payment',
      ),
    );
  }
  for (final (i, n) in asJsonList(c['notes']).indexed) {
    final t = when(n['createdAt']);
    if (near('note', t)) continue;
    out.add(
      CustomerActivity(
        id: 'note-${jsTruthy(n['_id']) ? jsText(n['_id']) : i}',
        action: 'Note Added',
        description: 'Note recorded: "${jsText(n['content'])}"',
        performedBy: jsOr(n, const ['author'], 'Staff'),
        timestamp: t,
        source: 'note',
      ),
    );
  }
  for (final (i, f) in asJsonList(c['followups']).indexed) {
    final t = when(jsOr(f, const ['createdAt', 'date']));
    if (near('follow-up', t)) continue;
    out.add(
      CustomerActivity(
        id: 'followup-${jsTruthy(f['_id']) ? jsText(f['_id']) : i}',
        action: 'Follow-up Recorded',
        description:
            '${jsOr(f, const ['type'], 'Phone Call')} follow-up recorded: "${jsOr(f, const ['note'], 'No notes')}"',
        performedBy: jsOr(f, const ['by'], jsOr(c, const ['assignedTo'], 'Staff')),
        timestamp: t,
        source: 'followup',
      ),
    );
  }
  for (final (i, o) in orders.indexed) {
    final r = o.raw;
    final t = when(r['createdAt']);
    if (near('order', t)) continue;
    final items = asJsonList(r['items']).length;
    out.add(
      CustomerActivity(
        id: 'order-${jsOr(r, const ['_id', 'id'], '$i')}',
        action: 'Order Placed',
        description:
            'Order ${jsOr(r, const ['orderNumber', 'soNumber', '_id', 'id'])} confirmed (${items > 0 ? items : 1} item(s), ₹${_inrPlain(orderTotal(r))})',
        performedBy: jsOr(r, const ['createdByName', 'salesExecutive'], 'System'),
        timestamp: t,
        source: 'order',
      ),
    );
  }
  for (final (i, q) in rfqs.indexed) {
    final r = q.raw;
    final t = when(r['createdAt']);
    if (nearAny(const ['rfq', 'quotation'], t)) continue;
    final items = asJsonList(r['items']).length;
    out.add(
      CustomerActivity(
        id: 'rfq-${jsOr(r, const ['_id', 'id'], '$i')}',
        action: 'Quotation Inquiry Submitted',
        description:
            'Quotation / RFQ ${jsOr(r, const ['rfqNumber', '_id', 'id'])} submitted (${items > 0 ? items : 1} product(s), Status: ${jsOr(r, const ['status'], 'Pending')})',
        performedBy: 'Customer / Portal',
        timestamp: t,
        source: 'rfq',
      ),
    );
  }
  final hasCreated = out.any(
    (e) => e.action.contains('Created') || e.action.contains('Established') || e.action.contains('Converted'),
  );
  if (!hasCreated) {
    final leadId = jsText(c['leadId']);
    final code = jsOr(c, const ['customerId'], 'CUST-2026');
    out.add(
      CustomerActivity(
        id: 'initial-create',
        action: leadId.isNotEmpty ? 'Converted from Lead' : 'Customer Profile Established',
        description: leadId.isNotEmpty
            ? 'Customer created from Lead ($leadId). Customer ID: $code.'
            : 'Customer profile established for ${jsOr(c, const ['name', 'customerName'])} ($code). '
                  'Source: ${jsOr(c, const ['source'], 'website')}, Type: ${jsOr(c, const ['customerType'], 'Retail Buyer')}.',
        performedBy: jsOr(c, const ['assignedTo'], 'System / CRM'),
        timestamp: created,
        source: 'profile',
      ),
    );
  }
  out.sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return out;
}

/// Timeline dot colour / icon by the action's wording.
(Color, IconData) activityStyle(String action) {
  final t = action.toLowerCase();
  if (t.contains('payment')) return (tagGreen, Icons.currency_rupee_rounded);
  if (t.contains('order')) return (tagBlue, Icons.shopping_cart_outlined);
  if (t.contains('quotation') || t.contains('rfq')) return (tagPurple, Icons.description_outlined);
  if (t.contains('note')) return (tagOrange, Icons.edit_outlined);
  if (t.contains('follow-up') || t.contains('followup')) return (tagCyan, Icons.phone_outlined);
  if (t.contains('converted')) return (tagPurple, Icons.check_circle_outline_rounded);
  if (t.contains('created') || t.contains('established')) return (tagGreen, Icons.person_outline_rounded);
  if (t.contains('updated')) return (tagBlue, Icons.edit_outlined);
  return (tagBlue, Icons.history_rounded);
}

// ─── Ordered Products tree (Web `CustomerDetail.jsx` Ordered Products tab) ──

enum OrderedProductFilter { all, primary, secondary, bought }

class OrderedProductItem {
  const OrderedProductItem({
    required this.key,
    required this.name,
    required this.category,
    required this.subCategory,
    required this.productType,
    required this.bought,
    required this.buyCount,
    required this.totalQty,
  });

  final String key;
  final String name;
  final String category;
  final String subCategory;
  final String productType; // 'primary' | 'secondary'
  final bool bought;
  final int buyCount;
  final num totalQty;
}

class OrderedProductSubcategory {
  const OrderedProductSubcategory({
    required this.key,
    required this.name,
    required this.products,
    required this.productCount,
    required this.boughtProductCount,
    required this.bought,
    required this.buyCount,
    required this.totalQty,
  });

  final String key;
  final String name;
  final List<OrderedProductItem> products;
  final int productCount;
  final int boughtProductCount;
  final bool bought;
  final int buyCount;
  final num totalQty;
}

class OrderedProductCategory {
  const OrderedProductCategory({
    required this.key,
    required this.name,
    required this.subcategories,
    required this.productCount,
    required this.boughtProductCount,
    required this.bought,
    required this.buyCount,
    required this.totalQty,
  });

  final String key;
  final String name;
  final List<OrderedProductSubcategory> subcategories;
  final int productCount;
  final int boughtProductCount;
  final bool bought;
  final int buyCount;
  final num totalQty;
}

class CustomerOrderedProductsSummary {
  const CustomerOrderedProductsSummary({
    required this.activeOrderCount,
    required this.allCount,
    required this.primaryCount,
    required this.secondaryCount,
    required this.boughtCount,
    required this.categories,
    required this.expandableKeys,
  });

  final int activeOrderCount;
  final int allCount;
  final int primaryCount;
  final int secondaryCount;
  final int boughtCount;
  final List<OrderedProductCategory> categories;
  final List<String> expandableKeys;
}

/// Computes the Web CustomerDetail `Ordered Products` hierarchy:
/// Category → Subcategory → Product, counting non-cancelled customer orders
/// synced with the product catalog (`GET /products`).
CustomerOrderedProductsSummary buildCustomerOrderedProducts({
  required List<OrderRecord> orders,
  required List<ProductOption> catalog,
  OrderedProductFilter filter = OrderedProductFilter.all,
}) {
  final activeOrders = orders.where((o) => jsText(o.raw['status']).toLowerCase() != 'cancelled').toList();

  final stats = <String, ({String name, int buyCount, num totalQty})>{};
  for (final so in activeOrders) {
    final seenInOrder = <String>{};
    for (final it in so.items) {
      final rawName = jsOr(it, const ['name', 'productName', 'product']).trim();
      if (rawName.isEmpty) continue;
      final key = rawName.toLowerCase();
      final prev = stats[key] ?? (name: rawName, buyCount: 0, totalQty: 0);
      final addedBuy = seenInOrder.add(key) ? 1 : 0;
      final q = jsNum(it['quantity']);
      final qtyToAdd = q != 0 ? q : 1;
      stats[key] = (name: prev.name, buyCount: prev.buyCount + addedBuy, totalQty: prev.totalQty + qtyToAdd);
    }
  }

  final rowsMap = <String, OrderedProductItem>{};
  for (final p in catalog) {
    final raw = p.raw;
    final pName = jsOr(raw, const ['productName', 'name', 'title']).trim();
    if (pName.isEmpty) continue;
    final key = pName.toLowerCase();
    if (rowsMap.containsKey(key)) continue;
    final stat = stats[key];
    final rawCat = raw['productCategory'] ??
        (raw['category'] is Map
            ? asJson(raw['category'])['Title'] ??
                asJson(raw['category'])['title'] ??
                asJson(raw['category'])['name']
            : raw['category']);
    final cat = jsText(rawCat).trim().isNotEmpty ? jsText(rawCat).trim() : 'General';
    final sub = jsOr(raw, const ['subCategory', 'productSubCategory', 'subcategory'], 'General').trim();
    final type = jsText(raw['productType']).toLowerCase().trim() == 'secondary' ? 'secondary' : 'primary';
    final buyCount = stat?.buyCount ?? 0;
    rowsMap[key] = OrderedProductItem(
      key: key,
      name: pName,
      category: cat.isEmpty ? 'General' : cat,
      subCategory: sub.isEmpty ? 'General' : sub,
      productType: type,
      bought: buyCount > 0,
      buyCount: buyCount,
      totalQty: stat?.totalQty ?? 0,
    );
  }

  for (final entry in stats.entries) {
    if (rowsMap.containsKey(entry.key)) continue;
    rowsMap[entry.key] = OrderedProductItem(
      key: entry.key,
      name: entry.value.name,
      category: 'Ordered Item',
      subCategory: 'General',
      productType: 'primary',
      bought: true,
      buyCount: entry.value.buyCount,
      totalQty: entry.value.totalQty,
    );
  }

  final allRows = rowsMap.values.toList()
    ..sort((a, b) {
      final byCount = b.buyCount.compareTo(a.buyCount);
      return byCount != 0 ? byCount : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  final displayRows = switch (filter) {
    OrderedProductFilter.all => allRows,
    OrderedProductFilter.primary => allRows.where((r) => r.productType == 'primary').toList(),
    OrderedProductFilter.secondary => allRows.where((r) => r.productType == 'secondary').toList(),
    OrderedProductFilter.bought => allRows.where((r) => r.bought).toList(),
  };

  final catBuckets = <String, ({String name, Map<String, ({String name, List<OrderedProductItem> products})> subs})>{};
  for (final r in displayRows) {
    final catKey = 'cat:${r.category.toLowerCase()}';
    final subKey = 'sub:${r.category.toLowerCase()}::${r.subCategory.toLowerCase()}';
    final catNode = catBuckets.putIfAbsent(catKey, () => (name: r.category, subs: {}));
    final subNode = catNode.subs.putIfAbsent(subKey, () => (name: r.subCategory, products: []));
    subNode.products.add(r);
  }

  final expandableKeys = <String>[];
  final categories = <OrderedProductCategory>[];
  for (final catEntry in catBuckets.entries) {
    final subs = <OrderedProductSubcategory>[];
    for (final subEntry in catEntry.value.subs.entries) {
      final prods = [...subEntry.value.products]
        ..sort((a, b) {
          final byCount = b.buyCount.compareTo(a.buyCount);
          return byCount != 0 ? byCount : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      final boughtCount = prods.where((p) => p.bought).length;
      final buyCount = prods.fold<int>(0, (s, p) => s + p.buyCount);
      final totalQty = prods.fold<num>(0, (s, p) => s + p.totalQty);
      expandableKeys.add(subEntry.key);
      subs.add(
        OrderedProductSubcategory(
          key: subEntry.key,
          name: subEntry.value.name,
          products: prods,
          productCount: prods.length,
          boughtProductCount: boughtCount,
          bought: boughtCount > 0,
          buyCount: buyCount,
          totalQty: totalQty,
        ),
      );
    }
    subs.sort((a, b) {
      final byCount = b.buyCount.compareTo(a.buyCount);
      return byCount != 0 ? byCount : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    final productCount = subs.fold<int>(0, (s, n) => s + n.productCount);
    final boughtCount = subs.fold<int>(0, (s, n) => s + n.boughtProductCount);
    final buyCount = subs.fold<int>(0, (s, n) => s + n.buyCount);
    final totalQty = subs.fold<num>(0, (s, n) => s + n.totalQty);
    expandableKeys.add(catEntry.key);
    categories.add(
      OrderedProductCategory(
        key: catEntry.key,
        name: catEntry.value.name,
        subcategories: subs,
        productCount: productCount,
        boughtProductCount: boughtCount,
        bought: boughtCount > 0,
        buyCount: buyCount,
        totalQty: totalQty,
      ),
    );
  }
  categories.sort((a, b) {
    final byCount = b.buyCount.compareTo(a.buyCount);
    return byCount != 0 ? byCount : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });

  return CustomerOrderedProductsSummary(
    activeOrderCount: activeOrders.length,
    allCount: allRows.length,
    primaryCount: allRows.where((r) => r.productType == 'primary').length,
    secondaryCount: allRows.where((r) => r.productType == 'secondary').length,
    boughtCount: allRows.where((r) => r.bought).length,
    categories: categories,
    expandableKeys: expandableKeys,
  );
}

/// Mirrors Web `buildGoogleMapsHref` for Location URL in Customer Overview.
String customerGoogleMapsHref(String rawLocationUrl, [String fallbackQuery = '']) {
  final raw = rawLocationUrl.trim();
  if (raw.isNotEmpty) {
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(raw)) return raw;
    if (RegExp(
      r'^(www\.|google\.com/|maps\.google\.|goo\.gl/|maps\.app\.goo\.gl/)',
      caseSensitive: false,
    ).hasMatch(raw)) {
      return 'https://$raw';
    }
    return 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(raw)}';
  }
  final fallback = fallbackQuery.trim();
  if (fallback.isNotEmpty) {
    return 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(fallback)}';
  }
  return '';
}

// ─── Page data ────────────────────────────────────────────────────────────────

/// Everything the Customer detail tabs read: the customer, its orders and
/// RFQs (matched like the web), and every RFQ (the Invoice action looks the
/// order's source RFQ up among all of them).
class CustomerDetailData {
  CustomerDetailData({
    required this.customer,
    this.orders = const [],
    this.rfqs = const [],
    this.allRfqs = const [],
    this.products = const [],
    this.ordersError,
    this.rfqsError,
    this.productsError,
  });
  final CustomerRecord customer;
  final List<OrderRecord> orders;
  final List<RfqRecord> rfqs;
  final List<RfqRecord> allRfqs;
  final List<ProductOption> products;
  final String? ordersError;
  final String? rfqsError;
  final String? productsError;

  /// Current Orders (web `qr`) and Order History (web `Jr`).
  List<OrderRecord> get currentOrders => orders.where((o) => !orderInHistory(o.raw)).toList();
  List<OrderRecord> get historyOrders => orders.where((o) => orderInHistory(o.raw)).toList();
}
