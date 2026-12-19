import 'dart:math' as math;

import 'package:flutter/material.dart' show DateTimeRange;
import 'package:intl/intl.dart';

import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../widgets/common.dart';
import '../orders/order_models.dart';
import '../orders/order_widgets.dart' show inRange;

// Formulas of the live Payment Details page (`c0e`), its payment modal (`C2`),
// task / note modal (`i0e`) and order details modal (`t3`), ported literally.

// ─── Number formats ──────────────────────────────────────────────────────────

final _inrWhole = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _groupWhole = NumberFormat.decimalPattern('en_IN')..maximumFractionDigits = 0;
final _groupLocale = NumberFormat.decimalPattern('en_IN')..maximumFractionDigits = 3;

/// `Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', maximumFractionDigits: 0 })`.
String inrWhole(num? v) => _inrWhole.format(v ?? 0);

/// `Intl.NumberFormat('en-IN', { maximumFractionDigits: 0 })` — the modal's `₹${Te(x)}`.
String groupWhole(num? v) => _groupWhole.format(v ?? 0);

/// `` `₹${Number(v).toLocaleString('en-IN')}` ``.
String inrLocale(num? v) => '₹${_groupLocale.format(v ?? 0)}';

// ─── JS coercion helpers ─────────────────────────────────────────────────────

/// `Number(v)` with NaN read as 0.
num jsNum(dynamic v) {
  if (v is num) return v.isNaN ? 0 : v;
  if (v is bool) return v ? 1 : 0;
  if (v is String) return v.trim().isEmpty ? 0 : (num.tryParse(v.trim()) ?? 0);
  return 0;
}

/// JS truthiness of a JSON value.
bool jsTruthy(dynamic v) => v != null && v != false && v != 0 && v != '' && !(v is num && v.isNaN);

/// `a || b || …` over JSON keys; null when none is truthy.
dynamic jsOr(Json j, List<String> keys) {
  for (final k in keys) {
    final v = pick(j, k);
    if (jsTruthy(v)) return v;
  }
  return null;
}

/// `String(a || b || '')`.
String jsStr(Json j, List<String> keys) {
  final v = jsOr(j, keys);
  return v == null ? '' : '$v';
}

/// The last ten digits of a phone number (`replace(/\D/g, '').slice(-10)`).
String phoneDigits(String s) {
  final d = s.replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

// ─── Order figures (computedTotal / computedPaid / computedBalance) ──────────

extension PaymentOrderX on Order {
  /// `Number(totalAmount || sellingPrice || 0)`.
  num get payTotal => jsNum(jsOr(raw, const ['totalAmount', 'sellingPrice']));

  /// `paidAmount ?? (payments[] ? Σ amount : advanceAmount || 0)`.
  num get payPaid {
    if (raw['paidAmount'] != null) return jsNum(raw['paidAmount']);
    final p = raw['payments'];
    if (p is List) return p.fold<num>(0, (s, e) => s + (e is Map ? jsNum(e['amount']) : 0));
    return jsNum(jsOr(raw, const ['advanceAmount']));
  }

  /// `balanceAmount ?? max(0, total − paid)`.
  num get payBalance =>
      raw['balanceAmount'] != null ? jsNum(raw['balanceAmount']) : math.max(0, payTotal - payPaid);

  /// `v2`: payment status "waiting" or an open request for Accounts.
  bool get awaitingApproval =>
      '${raw['paymentStatus'] ?? ''}'.toLowerCase() == 'waiting' ||
      asJsonList(raw['pendingPayments']).any((r) => r['status'] == 'pending');

  /// `computedPayStatus`: pending / partial / paid, overridden by waiting.
  String get payStatus {
    final total = payTotal, paid = payPaid, balance = payBalance;
    var s = 'pending';
    if (balance <= 0 && (total > 0 || paid > 0)) {
      s = 'paid';
    } else if (paid > 0) {
      s = 'partial';
    } else if ('${raw['paymentStatus'] ?? ''}'.toLowerCase() == 'paid') {
      s = 'paid';
    }
    return awaitingApproval ? 'waiting' : s;
  }

  /// Fully paid on the list: balance ≤ 0 or computed status paid.
  bool get paySettled => payBalance <= 0 || payStatus == 'paid';

  /// `String(status || '').toLowerCase()`.
  String get rawStatusKey => jsStr(raw, const ['status']).toLowerCase();

  bool get payDelivered => rawStatusKey == 'delivered' || rawStatusKey == 'completed';

  /// "Completed (Delivered & Paid)".
  bool get payCompleted => payDelivered && paySettled;

  /// "Active & In-Progress": not cancelled and not completed.
  bool get payActive => rawStatusKey != 'cancelled' && !payCompleted;

  /// `orderNumber || soNumber || id`.
  String get payRef => jsStr(raw, const ['orderNumber', 'soNumber', '_id', 'id']);

  /// `orderNumber || soNumber || ''` (search key and activity order ref).
  String get payNumber => jsStr(raw, const ['orderNumber', 'soNumber']);

  /// `M6`: orderDate, else createdAt.
  DateTime? get payDate => dateOrNull(raw, const ['orderDate']) ?? dateOrNull(raw, const ['createdAt']);

  /// The list's date line: raw `orderDate`, else createdAt as DD MMM YYYY, else —.
  String get payDateLabel {
    final od = jsStr(raw, const ['orderDate']);
    if (od.isNotEmpty) return od;
    final c = dateOrNull(raw, const ['createdAt']);
    return c == null ? '—' : DateFormat('dd MMM yyyy').format(c);
  }
}

/// Payment badge: Paid / Partial / Waiting / Pending.
(String, Tone) payStatusBadge(String s) => switch (s.toLowerCase()) {
  'paid' => ('Paid', Tone.emerald),
  'partial' => ('Partial', Tone.amber),
  'waiting' => ('Waiting', Tone.orange),
  _ => ('Pending', Tone.rose),
};

/// Delivery tag: raw status; Delivered green, Dispatched / Out for Delivery
/// cyan, Confirmed blue, anything else grey.
(String, Tone) deliveryBadge(Order o) {
  final s = jsStr(o.raw, const ['status']);
  final label = s.isEmpty ? 'Pending' : s;
  final tone = switch (label) {
    'Delivered' || 'delivered' => Tone.emerald,
    'Dispatched' || 'Out for Delivery' => Tone.cyan,
    'Confirmed' => Tone.blue,
    _ => Tone.slate,
  };
  return (label, tone);
}

// ─── List filters and KPIs ───────────────────────────────────────────────────

/// Orders whose [PaymentOrderX.payDate] falls in [range] (all when null).
List<Order> paymentOrdersInRange(List<Order> all, DateTimeRange? range) {
  if (range == null) return all;
  return all.where((o) {
    final d = o.payDate;
    return d != null && inRange(d, range);
  }).toList();
}

/// Search (order #, customer, phone, product) and the payment-status select.
List<Order> filterPaymentOrders(List<Order> list, String query, String status) {
  final q = query.toLowerCase().trim();
  return list.where((o) {
    final matches =
        q.isEmpty ||
        o.payNumber.toLowerCase().contains(q) ||
        jsStr(o.raw, const ['customer']).toLowerCase().contains(q) ||
        jsStr(o.raw, const ['customerPhone']).contains(q) ||
        jsStr(o.raw, const ['product']).toLowerCase().contains(q);
    return matches && (status == 'all' || o.payStatus == status);
  }).toList();
}

/// Active excess records after search (order #, customer, phone, notes) and
/// the date range (`paymentDate || createdAt`; unparseable dates stay).
List<ExcessRecord> filterExcessRecords(List<ExcessRecord> all, String query, DateTimeRange? range) {
  final q = query.toLowerCase().trim();
  if (q.isEmpty && range == null) return all;
  return all.where((e) {
    final r = e.raw;
    final matches =
        q.isEmpty ||
        jsStr(r, const ['orderNumber']).toLowerCase().contains(q) ||
        jsStr(r, const ['customerName']).toLowerCase().contains(q) ||
        jsStr(r, const ['customerPhone']).contains(q) ||
        jsStr(r, const ['notes']).toLowerCase().contains(q);
    if (!matches) return false;
    if (range != null) {
      final raw = jsStr(r, const ['paymentDate', 'createdAt']);
      final d = _parseExcessDate(raw);
      if (d != null && !inRange(d, range)) return false;
    }
    return true;
  }).toList();
}

DateTime? _parseExcessDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final iso = DateTime.tryParse(s)?.toLocal();
  if (iso != null) return iso;
  for (final fmt in const ['dd MMM yyyy', 'd MMM yyyy', 'dd-MM-yyyy', 'dd/MM/yyyy']) {
    try {
      return DateFormat(fmt).parse(s);
    } catch (_) {}
  }
  return null;
}

/// `remainingExcessAmount ?? excessAmount` (the Excess Amount column).
num excessShown(ExcessRecord e) =>
    e.raw['remainingExcessAmount'] != null ? jsNum(e.raw['remainingExcessAmount']) : jsNum(e.raw['excessAmount']);

/// The four KPI cards above the tabs.
class PaymentKpis {
  PaymentKpis({required List<Order> inRange, required List<ExcessRecord> excess}) {
    final active = inRange.where((o) => o.payActive);
    final pending = active.where((o) => o.payBalance > 0 || o.payStatus != 'paid').toList();
    pendingCount = pending.length;
    receivables = pending.fold<num>(0, (s, o) => s + o.payBalance);
    collected = inRange.fold<num>(0, (s, o) => s + o.payPaid);
    completedCount = inRange.where((o) => o.payCompleted).length;
    activeExcess = excess.fold<num>(0, (s, e) {
      final rem = jsNum(e.raw['remainingExcessAmount']);
      return s + (rem != 0 ? rem : jsNum(e.raw['excessAmount']));
    });
  }

  /// "Unpaid / Pending Orders".
  late final int pendingCount;

  /// "Total Balance Due".
  late final num receivables;

  /// "Total Amount Collected".
  late final num collected;

  late final int completedCount;

  /// "Active Excess Amount".
  late final num activeExcess;
}

// ─── Customer look-ups ───────────────────────────────────────────────────────

/// The customer behind an order on the list's Customer column (credit line):
/// customer id, phone or name.
PayCustomer? creditCustomerFor(Order o, List<PayCustomer> customers) {
  final oid = idOf(o.raw['customerId']);
  final phone = jsStr(o.raw, const ['customerPhone']);
  final name = jsStr(o.raw, const ['customer']).toLowerCase().trim();
  for (final c in customers) {
    if (oid.isNotEmpty && (idOf(c.raw['_id']) == oid || str(c.raw, const ['customerId']) == oid)) return c;
    if (phone.isNotEmpty && phoneDigits(str(c.raw, const ['mobile'])) == phoneDigits(phone)) return c;
    if (name.isNotEmpty && str(c.raw, const ['name']).toLowerCase().trim() == name) return c;
  }
  return null;
}

/// The customer the payment / task / note modals use: customer id, user id,
/// phone, email or name.
PayCustomer? modalCustomerFor(Order o, List<PayCustomer> customers) {
  final oid = idOf(o.raw['customerId']);
  final uid = idOf(o.raw['userId']);
  final phone = phoneDigits(jsStr(o.raw, const ['customerPhone']));
  final email = jsStr(o.raw, const ['customerEmail']).toLowerCase().trim();
  final name = jsStr(o.raw, const ['customer']).toLowerCase().trim();
  for (final c in customers) {
    if (oid.isNotEmpty && (str(c.raw, const ['customerId']) == oid || idOf(c.raw['_id']) == oid)) return c;
    if (uid.isNotEmpty && (idOf(c.raw['userId']) == uid || idOf(c.raw['_id']) == uid)) return c;
    if (phone.isNotEmpty && phoneDigits(str(c.raw, const ['mobile'])) == phone) return c;
    if (email.isNotEmpty && c.email.toLowerCase().trim() == email) return c;
    if (name.isNotEmpty && str(c.raw, const ['name']).toLowerCase().trim() == name) return c;
  }
  return null;
}

/// Whether [o] belongs to [c] on the Activities tab (customer id, phone, name).
bool activityOrderOf(Order o, PayCustomer c) {
  final oid = idOf(o.raw['customerId']);
  final cid = jsStr(c.raw, const ['_id', 'customerId']);
  if (oid.isNotEmpty && oid == cid) return true;
  final phone = jsStr(o.raw, const ['customerPhone']);
  if (phone.isNotEmpty && phoneDigits(phone) == phoneDigits(str(c.raw, const ['mobile']))) return true;
  final name = jsStr(o.raw, const ['customer']);
  return name.isNotEmpty && name.toLowerCase().trim() == str(c.raw, const ['name']).toLowerCase().trim();
}

/// `assignedTo || staff || salesPerson || assignedStaff` as a display name.
String customerAssignee(PayCustomer c) {
  final v = jsOr(c.raw, const ['assignedTo', 'staff', 'salesPerson', 'assignedStaff']);
  if (v is Map) return jsStr(asJson(v), const ['fullName', 'name', 'email']).trim();
  return v == null ? '' : '$v'.trim();
}

// ─── Visibility scope ────────────────────────────────────────────────────────

/// Who is looking at Payment Details: super admin, or a staff member who sees
/// customers assigned to them (id, name, email) or to a colleague they have
/// "Other Access" to (staffScope `Pe`).
class PaymentViewer {
  PaymentViewer({
    required this.superAdmin,
    this.id = '',
    this.name = '',
    this.email = '',
    List<Json> otherAccessUsers = const [],
  }) {
    final people = otherAccessUsers.where((u) => jsStr(u, const ['_id', 'id']) != id);
    for (final u in people) {
      final uid = jsStr(u, const ['_id', 'id']);
      if (uid.isNotEmpty) _ids.add(uid);
      final n = jsStr(u, const ['fullName', 'name']).trim().toLowerCase();
      if (n.isNotEmpty) _names.add(n);
      final e = jsStr(u, const ['email']).trim().toLowerCase();
      if (e.isNotEmpty) _emails.add(e);
    }
  }

  /// From the signed-in user's JSON (`fullName || name`, `email`, `otherAccessUsers`).
  factory PaymentViewer.fromUser(Json user, {required bool superAdmin}) => PaymentViewer(
    superAdmin: superAdmin,
    id: jsStr(user, const ['_id', 'id']),
    name: jsStr(user, const ['fullName', 'name']),
    email: jsStr(user, const ['email']),
    otherAccessUsers: asJsonList(user['otherAccessUsers']),
  );

  final bool superAdmin;
  final String id;
  final String name;
  final String email;
  final Set<String> _ids = {};
  final Set<String> _names = {};
  final Set<String> _emails = {};

  static const _nameFields = ['assignedTo', 'staff', 'salesPerson', 'assignedStaff'];

  bool _otherAccess(PayCustomer c) {
    if (_ids.isEmpty && _names.isEmpty) return false;
    final v = c.raw['assignedToUser'];
    for (final e in (v is List ? v : [v])) {
      final key = e is Map ? jsStr(asJson(e), const ['_id', 'id']) : (jsTruthy(e) ? '$e' : '');
      if (_ids.contains(key)) return true;
    }
    for (final f in _nameFields) {
      final raw = c.raw[f];
      final n = (raw is Map ? jsStr(asJson(raw), const ['fullName', 'name', 'email']) : (jsTruthy(raw) ? '$raw' : ''))
          .trim()
          .toLowerCase();
      if (n.isNotEmpty && (_names.contains(n) || _emails.contains(n))) return true;
    }
    return false;
  }

  /// Whether the customer's payment activities are listed for this viewer.
  bool sees(PayCustomer c) {
    if (superAdmin) return true;
    final assignedUser = idOf(c.raw['assignedToUser']);
    if (id.isNotEmpty && assignedUser == id) return true;
    final f = customerAssignee(c).toLowerCase();
    final me = name.trim().toLowerCase();
    if (me.isNotEmpty && (f == me || f == 'agent: $me' || f.contains(me))) return true;
    final mail = email.trim().toLowerCase();
    if (mail.isNotEmpty && (f == mail || f.contains(mail))) return true;
    return _otherAccess(c);
  }
}

/// A staff choice for the Activities filter / task validator:
/// value `fullName || name`, label "Name (Role)".
typedef StaffOption = ({String value, String label});

/// Active, non-vendor users as staff options.
List<StaffOption> staffOptionsFrom(List<Json> users) => [
  for (final u in users)
    if (u['isActive'] != false && u['userType'] != 'vendor')
      (
        value: jsStr(u, const ['fullName', 'name']),
        label:
            '${jsStr(u, const ['fullName', 'name'])} (${jsStr(u, const ['role.name', 'designation']).isEmpty ? 'Staff' : jsStr(u, const ['role.name', 'designation'])})',
      ),
];
