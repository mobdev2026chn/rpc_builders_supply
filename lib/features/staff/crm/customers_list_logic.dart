import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import 'crm_records_models.dart';
import 'crm_web_fields.dart';

// Pure ports of the live web Customer Management page (F$e) and its form
// (z4): the customer row normalisation, the per-customer order / RFQ
// matching and totals (Je), the record scopes, the filter options and the
// staff / source option builders. Kept free of widgets so they can be tested.

// ─── JS value helpers ─────────────────────────────────────────────────────────

bool _truthy(Object? v) => switch (v) {
  null => false,
  false => false,
  num n => n != 0 && !n.isNaN,
  String s => s.isNotEmpty,
  _ => true,
};

/// `String(v || '')`.
String jsStr(Object? v) {
  if (!_truthy(v)) return '';
  if (v is Map) return '[object Object]';
  if (v is double && v == v.roundToDouble()) return v.toInt().toString();
  return '$v';
}

/// `Number(v) || 0`.
num jsNum(Object? v) {
  if (v is num) return v.isNaN ? 0 : v;
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return 0;
    return num.tryParse(t) ?? 0;
  }
  return 0;
}

Object? _or(Iterable<Object?> values) => values.firstWhere(_truthy, orElse: () => null);

String _low(Object? v) => jsStr(v).toLowerCase().trim();

String _last10(Object? v) {
  final d = jsStr(v).replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

/// `id || _id` of a populated ref or the raw id string.
String _refId(Object? v) => v is Map ? jsStr(_or([v['_id'], v['id']])) : jsStr(v);

/// `a.localeCompare(b, undefined, {numeric: true, sensitivity: 'base'})`.
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final x = re.allMatches(a.toLowerCase()).toList();
  final y = re.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = x[i][0]!;
    final q = y[i][0]!;
    final pn = int.tryParse(p);
    final qn = int.tryParse(q);
    final c = pn != null && qn != null ? pn.compareTo(qn) : p.compareTo(q);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

int _time(Object? v) {
  if (!_truthy(v)) return 0;
  return DateTime.tryParse('$v')?.millisecondsSinceEpoch ?? 0;
}

/// `₹${Number(v||0).toLocaleString('en-IN')}` (the web's m1 / KPI format).
String rupees(num v) => '₹${Fmt.number(v)}';

// ─── Rows (We) ────────────────────────────────────────────────────────────────

/// GET /customers rows as the web list keeps them: `assignedTo` resolved to
/// a display name (assignedTo / staff / salesPerson / assignedStaff /
/// assigned_to), `isActive` defaulted, duplicates by customer code and by
/// source lead dropped, newest first (ties: higher customer code first).
List<CustomerRecord> customerListRows(Iterable<Json> raw) {
  final rows = <Json>[];
  for (final e in raw) {
    final t = _or([e['assignedTo'], e['staff'], e['salesPerson'], e['assignedStaff'], e['assigned_to']]);
    final name = t is Map ? jsStr(_or([t['fullName'], t['name'], t['email']])) : (t == null ? '' : '$t');
    final id = _or([e['_id'], e['id']]);
    rows.add({...e, 'id': id, '_id': id, 'assignedTo': name, 'isActive': e['isActive'] != false, 'isBackend': true});
  }
  final seen = <String>{};
  final out = <Json>[];
  for (final r in rows) {
    final key = jsStr(_or([r['customerId'], r['id'], r['_id']]));
    final lead = _truthy(r['leadId']) ? 'lead_${r['leadId']}' : null;
    if ((key.isNotEmpty && seen.contains(key)) || (lead != null && seen.contains(lead))) continue;
    if (key.isNotEmpty) seen.add(key);
    if (lead != null) seen.add(lead);
    out.add(r);
  }
  out.sort((a, b) {
    final ta = _time(a['createdAt']);
    final tb = _time(b['createdAt']);
    if (ta != tb) return tb.compareTo(ta);
    return naturalCompare(jsStr(_or([b['customerId'], b['id']])), jsStr(_or([a['customerId'], a['id']])));
  });
  return out.map(CustomerRecord.new).toList();
}

// ─── Record scopes (Ge / Ke / staffScope Pe) ─────────────────────────────────

/// staffScope `isOtherAccessRecord`: the record belongs to one of the user's
/// "Other Access" staff (by id fields or by assignee name / email).
bool otherAccessRecord(
  Json record,
  Json user, {
  List<String> idFields = const ['assignedToUser'],
  List<String> nameFields = const ['assignedTo'],
}) {
  final self = jsStr(_or([user['_id'], user['id']]));
  final people = (user['otherAccessUsers'] is List ? user['otherAccessUsers'] as List : const [])
      .where((e) => _truthy(e) && (e is Map ? jsStr(_or([e['_id'], e['id']])) : '') != self)
      .toList();
  final ids = people.map((e) => e is Map ? jsStr(_or([e['_id'], e['id']])) : '').where((s) => s.isNotEmpty).toSet();
  final names = people.map((e) => e is Map ? _low(_or([e['fullName'], e['name']])) : '').where((s) => s.isNotEmpty);
  final emails = people.map((e) => e is Map ? _low(e['email']) : '').where((s) => s.isNotEmpty).toSet();
  final nameSet = names.toSet();
  if (ids.isEmpty && nameSet.isEmpty) return false;
  for (final f in idFields) {
    final v = record[f];
    final list = v is List ? v : [v];
    if (list.any((x) => ids.contains(x is Map ? jsStr(_or([x['_id'], x['id']])) : jsStr(x)))) return true;
  }
  for (final f in nameFields) {
    final v = record[f];
    final n = _low(v is Map ? _or([v['fullName'], v['name'], v['email']]) : v);
    if (n.isNotEmpty && (nameSet.contains(n) || emails.contains(n))) return true;
  }
  return false;
}

/// RFQs the list counts per customer: everything for a super admin, else the
/// ones assigned to the user (id, name or email) or to an Other Access user.
List<Json> customerListRfqScope(List<Json> rfqs, Json? user, {required bool superAdmin}) {
  if (superAdmin || user == null) return rfqs;
  final me = jsStr(_or([user['id'], user['_id']]));
  final name = _low(_or([user['fullName'], user['name']]));
  final mail = _low(user['email']);
  return rfqs.where((t) {
    final assignee = t['assignedToUser'];
    final n = assignee is Map ? jsStr(_or([assignee['_id'], assignee])) : jsStr(assignee);
    if (n.isNotEmpty && me.isNotEmpty && n == me) return true;
    final o = _low(t['assignedTo']);
    return (o.isNotEmpty && (o == name || o == mail)) ||
        otherAccessRecord(t, user, idFields: const ['assignedToUser', 'user']);
  }).toList();
}

/// Orders the list totals: everything for a super admin, else orders whose
/// customer email or name belongs to one of the listed customers.
List<Json> customerListOrderScope(List<Json> orders, List<CustomerRecord> customers, {required bool superAdmin}) {
  if (superAdmin) return orders;
  final emails = customers.map((c) => _low(c.raw['email'])).where((s) => s.isNotEmpty).toSet();
  final names = customers
      .map((c) => _low(_or([c.raw['customerName'], c.raw['name']])))
      .where((s) => s.isNotEmpty)
      .toSet();
  return orders.where((o) {
    final t = _low(o['customerEmail']);
    final n = _low(o['customer']);
    return (t.isNotEmpty && emails.contains(t)) || (n.isNotEmpty && names.contains(n));
  }).toList();
}

// ─── Per-customer account (Je) ───────────────────────────────────────────────

/// One row of the web's "Order Products" modal.
class CustomerProductLine {
  const CustomerProductLine({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.amount,
    this.orderNumber = '',
    this.specs = '',
    this.source = 'Sales Order',
  });

  final String name;
  final String qty;
  final num unitPrice;
  final num amount;
  final String orderNumber;
  final String specs;
  final String source;
}

/// The web's per-customer summary: ordered products, order based totals and
/// the payment status (Paid / Partial / Pending / No Orders).
class CustomerAccount {
  const CustomerAccount({
    this.items = const [],
    this.orders = const [],
    this.totalAmount = 0,
    this.paidAmount = 0,
    this.balanceAmount = 0,
    this.status = 'No Orders',
    this.rfqCount = 0,
  });

  final List<CustomerProductLine> items;
  final List<Json> orders;
  final num totalAmount;
  final num paidAmount;
  final num balanceAmount;
  final String status;
  final int rfqCount;

  int get orderCount => orders.length;
}

bool _rfqOfCustomer(Json e, _Who w) {
  final s = _last10(_or([e['phone'], e['mobile']]));
  final c = _low(e['email']);
  final l = _low(_or([e['customerName'], e['name']]));
  final u = _low(e['customerId']);
  if ((w.phone.isNotEmpty && s.isNotEmpty && w.phone.length >= 10 && w.phone == s) ||
      (w.email.isNotEmpty && c.isNotEmpty && w.email == c) ||
      (w.code.isNotEmpty && u.isNotEmpty && w.code == u) ||
      (w.id.isNotEmpty && (e['userId'] == w.id || e['customerId'] == w.id)) ||
      (w.user.isNotEmpty && (e['userId'] == w.user || e['customerId'] == w.user))) {
    return true;
  }
  return w.name.isNotEmpty && l.isNotEmpty && w.name == l
      ? !((w.phone.isNotEmpty && s.isNotEmpty && w.phone != s) || (w.email.isNotEmpty && c.isNotEmpty && w.email != c))
      : false;
}

bool _orderOfCustomer(Json e, _Who w) {
  final s = _last10(_or([e['customerPhone'], e['phone'], e['mobile'], e['customerMobile']]));
  final c = _low(_or([e['customerEmail'], e['email']]));
  final l = _low(_or([e['customer'], e['customerName']]));
  final u = _low(e['customerId']);
  final d = jsStr(e['userId']).trim();
  if ((w.phone.isNotEmpty && s.isNotEmpty && w.phone.length >= 10 && w.phone == s) ||
      (w.email.isNotEmpty && c.isNotEmpty && w.email == c) ||
      (w.code.isNotEmpty && u.isNotEmpty && w.code == u) ||
      (w.id.isNotEmpty && (u == w.id || d == w.id)) ||
      (w.user.isNotEmpty && (d == w.user || u == w.user))) {
    return true;
  }
  return w.name.isNotEmpty && l.isNotEmpty && w.name == l
      ? !((w.phone.isNotEmpty && s.isNotEmpty && w.phone != s) || (w.email.isNotEmpty && c.isNotEmpty && w.email != c))
      : false;
}

class _Who {
  _Who(Json e)
    : phone = _last10(_or([e['mobile'], e['phone']])),
      email = _low(e['email']),
      name = _low(_or([e['name'], e['customerName']])),
      code = _low(e['customerId']),
      id = jsStr(_or([e['_id'], e['id']])).trim(),
      user = (e['user'] is Map ? jsStr((e['user'] as Map)['_id']) : jsStr(e['user'])).trim();
  final String phone;
  final String email;
  final String name;
  final String code;
  final String id;
  final String user;
}

/// The order the web's "Payment Details" / "Update Payment" opens in its
/// payment modal (`C2`): the first order with a balance due, else the first
/// order. Null when the customer has no orders (the web then opens the
/// customer account itself).
String? customerPaymentOrderId(CustomerAccount account) {
  num due(Json o) {
    final balance = o['balanceAmount'];
    if (balance != null) return jsNum(balance);
    return jsNum(_or([o['totalAmount'], o['sellingPrice']])) - jsNum(_or([o['paidAmount'], o['advanceAmount']]));
  }

  final order = account.orders.where((o) => due(o) > 0).firstOrNull ?? account.orders.firstOrNull;
  final id = order == null ? '' : jsStr(_or([order['_id'], order['id']])).trim();
  return id.isEmpty ? null : id;
}

/// Port of the web list's per-customer summary. [orders] and [rfqs] are the
/// scoped lists ([customerListOrderScope], [customerListRfqScope]).
CustomerAccount customerAccount(CustomerRecord customer, List<Json> orders, List<Json> rfqs) {
  final e = customer.raw;
  final who = _Who(e);
  final rfqCount = rfqs.where((r) => _rfqOfCustomer(r, who)).length;
  final mine = orders.where((o) => _orderOfCustomer(o, who)).toList();
  final items = <CustomerProductLine>[];
  num total = 0;
  num paid = 0;
  for (final o in mine) {
    final cancelled = _low(o['status']) == 'cancelled';
    final number = jsStr(_or([o['orderNumber'], o['_id'], o['id']]));
    final orderTotal = jsNum(_or([o['totalAmount'], o['sellingPrice']]));
    num sum = 0;
    final lines = o['items'] is List && (o['items'] as List).isNotEmpty
        ? asJsonList(o['items'])
        : const <Json>[];
    final products = lines.isEmpty && o['products'] is List && (o['products'] as List).isNotEmpty
        ? asJsonList(o['products'])
        : const <Json>[];
    if (lines.isNotEmpty || products.isNotEmpty) {
      final list = lines.isNotEmpty ? lines : products;
      for (final t in list) {
        final qty = jsNum(t['quantity']) == 0 ? 1 : jsNum(t['quantity']);
        final price = lines.isNotEmpty
            ? jsNum(_or([t['price'], t['unitPrice']]))
            : jsNum(_or([t['sellingPrice'], t['price']]));
        final amt = jsNum(t['amount']) != 0 ? jsNum(t['amount']) : (price > 0 ? price * qty : 0);
        sum += amt;
        final name = lines.isNotEmpty
            ? jsStr(_or([t['name'], t['productName']]))
            : jsStr(_or([t['name'], t['productName'], t['title']]));
        items.add(
          CustomerProductLine(
            name: name.isEmpty ? 'Material' : name,
            qty: '${_truthy(t['quantity']) ? t['quantity'] : 1} ${_truthy(t['unit']) ? t['unit'] : 'unit'}',
            unitPrice: price,
            amount: amt > 0 ? amt : orderTotal / list.length,
            orderNumber: number,
            specs: lines.isNotEmpty ? jsStr(t['specs']) : '',
          ),
        );
      }
    } else if (_truthy(o['product'])) {
      sum += orderTotal;
      items.add(
        CustomerProductLine(
          name: '${o['product']}',
          qty: _truthy(o['quantity']) ? '${o['quantity']}' : '1 Load',
          unitPrice: orderTotal,
          amount: orderTotal,
          orderNumber: number,
        ),
      );
    }
    final amount = orderTotal != 0 ? orderTotal : sum;
    final recorded = o['paidAmount'] != null
        ? jsNum(o['paidAmount'])
        : jsNum(_or([o['advanceAmount'], o['receivedAmount']]));
    final fromPayments = asJsonList(o['payments']).fold<num>(0, (s, p) => s + jsNum(p['amount']));
    if (!cancelled) {
      total += amount;
      paid += recorded > fromPayments ? recorded : fromPayments;
    }
  }
  if (items.isEmpty) {
    final list = e['products'] is List && (e['products'] as List).isNotEmpty
        ? (e['products'] as List)
        : _truthy(e['product'])
        ? '${e['product']}'.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
        : const [];
    final each = list.length == 1 ? jsNum(e['totalAmount']) : 0;
    for (final n in list) {
      final name = n is Map ? jsStr(_or([n['name'], n['productName']])) : '$n';
      items.add(
        CustomerProductLine(
          name: n is Map && name.isEmpty ? 'Material' : name,
          qty: _truthy(e['quantity']) ? '${e['quantity']}' : '—',
          unitPrice: each,
          amount: each,
          source: 'Customer Profile',
        ),
      );
    }
  }
  final profileTotal = jsNum(e['totalAmount']);
  final profilePaid = jsNum(e['paidAmount']);
  final paymentsSum = asJsonList(
    e['payments'],
  ).fold<num>(0, (s, p) => s + (jsNum(p['amount']) != 0 ? jsNum(p['amount']) : jsNum(p['paidAmount'])));
  final live = mine.any((o) => _low(o['status']) != 'cancelled');
  final t = live ? total : profileTotal;
  final cap = live ? paid : (profilePaid > paymentsSum ? profilePaid : paymentsSum);
  final v = cap < t ? cap : t;
  final balance = t - v > 0 ? t - v : 0;
  final status = t > 0
      ? (v >= t || balance <= 0
            ? 'Paid'
            : v > 0
            ? 'Partial'
            : 'Pending')
      : 'No Orders';
  return CustomerAccount(
    items: items,
    orders: mine,
    totalAmount: t,
    paidAmount: v,
    balanceAmount: balance,
    status: status,
    rfqCount: rfqCount,
  );
}

/// The list's "Available Credit" column.
num customerAvailableCredit(CustomerRecord c) {
  final v = c.raw['availableCredit'];
  if (v == null) {
    final d = jsNum(c.raw['creditLimit']) - jsNum(c.raw['usedCredit']);
    return d > 0 ? d : 0;
  }
  return jsNum(v);
}

/// GST counts as present when it is not blank or "—".
bool customerHasGst(CustomerRecord c) {
  final g = jsStr(c.raw['gst']).trim();
  return g.isNotEmpty && g != '—';
}

// ─── Sources and agents ───────────────────────────────────────────────────────

/// Default channels when GET /leads/enums gives none (v3 / F4).
const customerDefaultSources = ['whatsapp', 'indiamart', 'facebook', 'website', 'direct', 'referel'];

/// The web's normalised source key of a customer (A$e).
String customerSourceKey(Json e) {
  final t = _low(e['source']);
  if (t == 'agent' || t.startsWith('agent') || _truthy(e['agent']) || _truthy(e['agentName'])) return 'agent';
  if (t.contains('whatsapp')) return 'whatsapp';
  if (t.contains('refer')) return 'referel';
  if (t.contains('indiamart')) return 'indiamart';
  if (t.contains('facebook')) return 'facebook';
  if (t.contains('direct') || t.contains('walk')) return 'direct';
  return 'website';
}

/// Agent code shown on the customer card tag (k$e): the populated agent's
/// code or id, else the raw agent ref, else `agentId`.
String customerAgentTag(Json e) {
  final t = e['agent'];
  if (t is Map) return jsStr(_or([t['agentId'], t['_id'], t['id']]));
  if (t is String && t.trim().isNotEmpty) return t.trim();
  return jsStr(e['agentId']);
}

/// The card's source tag: the agent code for agent customers, else the
/// channel ("Referral" or the source in title case); empty when none.
String customerSourceTag(Json e) {
  if (e['source'] == 'agent' || _truthy(e['agent']) || _truthy(e['agentName'])) {
    final t = customerAgentTag(e);
    return t.isEmpty ? 'Agent' : t;
  }
  final s = jsStr(e['source']);
  if (s.isEmpty) return '';
  if (s == 'referel' || s == 'referral') return 'Referral';
  return s.split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
}

/// Source filter test for one picked option.
bool customerMatchesSource(Json e, String option) {
  final key = customerSourceKey(e);
  if (option == 'agent') return key == 'agent' || _truthy(e['agent']) || _truthy(e['agentName']);
  if (option.startsWith('agent:')) {
    final a = e['agent'];
    final id = a is Map ? jsStr(_or([a['_id'], a])) : jsStr(a);
    return id == option.replaceFirst('agent:', '').trim();
  }
  final want = option.toLowerCase() == 'referral' ? 'referel' : option.toLowerCase();
  return key == want;
}

/// A registered agent option (`agent:<id>`, labelled `[AGT-001]`).
class CustomerAgentOption {
  const CustomerAgentOption({required this.value, required this.label, required this.agentId, required this.agentName});
  final String value;
  final String label;
  final String agentId;
  final String agentName;
}

/// Active agents (`status === 'active'`) as source options; the list sorts
/// them by name, the form keeps the API order.
List<CustomerAgentOption> customerAgentOptions(Iterable<Json> agents, {bool sort = true}) {
  final out = [
    for (final e in agents)
      if (e['status'] == 'active')
        CustomerAgentOption(
          value: 'agent:${jsStr(_or([e['_id'], e['id']]))}',
          label: _truthy(e['agentId']) ? '[${e['agentId']}]' : '',
          agentId: jsStr(_or([e['_id'], e['id']])),
          agentName: jsStr(e['agentName']).isEmpty ? 'Agent' : jsStr(e['agentName']),
        ),
  ];
  if (sort) out.sort((a, b) => a.agentName.toLowerCase().compareTo(b.agentName.toLowerCase()));
  return out;
}

/// Whether the signed-in user is an agent login (the list then offers only
/// their own agents as sources).
bool customerAgentLogin(Json? user, {required bool superAdmin}) {
  if (superAdmin || user == null) return false;
  final role = user['role'];
  final roleName = _low(_or([user['roleName'], role is Map ? role['name'] : role]));
  final designation = _low(user['designation']);
  return user['userType'] == 'agent' ||
      _truthy(user['agentId']) ||
      roleName.contains('agent') ||
      designation.contains('agent');
}

/// The agent ids an agent login may filter by (own agentId + assignedAgents).
List<String> customerAgentLoginIds(Json user) {
  final ids = <String>[];
  final own = _refId(user['agentId']);
  if (own.isNotEmpty) ids.add(own);
  if (user['assignedAgents'] is List) {
    for (final a in user['assignedAgents'] as List) {
      final id = _refId(a);
      if (id.isNotEmpty && !ids.contains(id)) ids.add(id);
    }
  }
  return ids;
}

/// Label of a standard channel in the list's Source filter.
String customerListSourceLabel(String s) {
  final t = s.toLowerCase();
  if (t == 'referel' || t == 'referral') return 'Referral';
  if (t == 'indiamart') return 'Indiamart';
  return t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';
}

/// The list's Source filter options: standard channels (minus "agent") and
/// registered agents; an agent login sees only its own agents.
List<String> customerSourceFilterOptions({
  required List<String> sources,
  required List<CustomerAgentOption> agents,
  required bool agentLogin,
  List<String> agentLoginIds = const [],
}) {
  if (agentLogin) {
    final own = agentLoginIds.isEmpty ? agents : agents.where((a) => agentLoginIds.contains(a.agentId));
    return [for (final a in own) a.value];
  }
  return [
    for (final s in sources)
      if (s.toLowerCase() != 'agent') s,
    for (final a in agents) a.value,
  ];
}

/// Customer types (I4) plus any other type found on the customers.
const customerTypeList = ['Retail Buyer', 'Contractor', 'Builder', 'Company', 'Regular Buyer', 'Wholesale Buyer'];

List<String> customerTypeFilterOptions(Iterable<CustomerRecord> rows) {
  final map = <String, String>{for (final t in customerTypeList) t.toLowerCase(): t};
  for (final r in rows) {
    final t = jsStr(r.raw['customerType']).trim();
    if (t.isNotEmpty && !map.containsKey(t.toLowerCase())) map[t.toLowerCase()] = t;
  }
  return map.values.toList();
}

// ─── Form: staff options (F1 / N1 / j1 / M1) ─────────────────────────────────

class CustomerStaffOption {
  const CustomerStaffOption(this.value, this.label, {this.userId = ''});
  final String value;
  final String label;
  final String userId;
}

String _roleName(Json e) {
  final role = e['role'];
  return _low(_or([role is Map ? role['name'] : null, e['roleName'], role is String ? role : null]));
}

String _designation(Json e) {
  final role = e['role'];
  return _low(_or([e['designation'], role is Map ? role['designation'] : null]));
}

/// j1: an active Sales and Purchase user (or the current assignee by name).
bool customerAssignable(Json? e, [String current = '']) {
  if (e == null || e['isActive'] == false) return false;
  final r = _roleName(e);
  final i = _designation(e);
  final a = _low(_or([e['fullName'], e['name'], e['email']]));
  final o = current.trim().toLowerCase();
  if (o.isNotEmpty && (a == o || _low(e['email']) == o)) return true;
  if (r == 'customer' || i == 'customer') return false;
  return i.replaceAll('&', 'and').replaceAll(RegExp(r'[\s_-]+'), ' ').trim() == 'sales and purchase';
}

CustomerStaffOption _staffOption(Object? e) {
  final m = e is Map ? asJson(e) : const <String, dynamic>{};
  final label = jsStr(_or([m['fullName'], m['name'], m['email']]));
  final id = jsStr(_or([m['_id'], m['id']]));
  final l = label.isEmpty ? 'Staff' : label;
  return CustomerStaffOption(id.isEmpty ? l : id, l, userId: id);
}

List<CustomerStaffOption> _withCurrent(List<CustomerStaffOption> list, String current) {
  final cur = current.trim();
  if (cur.isEmpty) return list;
  final c = cur.toLowerCase();
  final known = list.any((o) => o.value.toLowerCase() == c || o.userId.toLowerCase() == c || o.label.toLowerCase() == c);
  return known ? list : [CustomerStaffOption(cur, cur, userId: cur), ...list];
}

/// The form's "Assigned To" options: a Sales and Purchase user or one with
/// Other Access gets themselves plus their Other Access staff; everyone
/// else gets the active Sales and Purchase staff (sales / purchase first,
/// then by name). The current assignee is kept when missing.
List<CustomerStaffOption> customerStaffOptions(List<Json> users, String current, Json? me) {
  final role = _roleName(me ?? const {});
  final designation = _designation(me ?? const {});
  final superAdmin =
      role.contains('super admin') || role.contains('superadmin') || designation.contains('super admin');
  final others = me != null && me['otherAccessUsers'] is List ? me['otherAccessUsers'] as List : const [];
  if (!superAdmin && (customerAssignable(me) || others.isNotEmpty)) {
    final seen = <String>{};
    final out = <CustomerStaffOption>[];
    for (final t in [me, ...others]) {
      if (!_truthy(t) || (t is Map && t['isActive'] == false)) continue;
      final o = _staffOption(t);
      final id = (o.userId.isNotEmpty ? o.userId : o.value).trim();
      if (id.isEmpty || seen.contains(id)) continue;
      seen.add(id);
      out.add(o);
    }
    return _withCurrent(out, current);
  }
  final list = users.where((u) => customerAssignable(u, current)).toList()
    ..sort((a, b) {
      final x = _designation(a);
      final y = _designation(b);
      final xs = x.contains('sales') || x.contains('purchase');
      final ys = y.contains('sales') || y.contains('purchase');
      if (xs && !ys) return -1;
      if (!xs && ys) return 1;
      return _low(_or([a['fullName'], a['name'], a['email']])).compareTo(_low(_or([b['fullName'], b['name'], b['email']])));
    });
  return _withCurrent(list.map(_staffOption).toList(), current);
}

/// A Sales and Purchase user without Other Access always saves customers
/// assigned to themselves.
bool customerForcedSelf(Json? me) {
  final others = me != null && me['otherAccessUsers'] is List && (me['otherAccessUsers'] as List).isNotEmpty;
  return customerAssignable(me) && !others;
}

/// The source value the form opens with (`agent:<id>` for agent customers).
String customerInitialSource(Json r, List<CustomerAgentOption> agents) {
  final agent = r['agent'];
  final id = agent is Map ? jsStr(_or([agent['_id'], agent['id']])) : jsStr(agent);
  var s = _truthy(r['source']) ? '${r['source']}'.toLowerCase() : 'website';
  if (id.isNotEmpty) return 'agent:$id';
  if (s == 'agent' && _truthy(r['agentName']) && agents.isNotEmpty) {
    final name = '${r['agentName']}'.toLowerCase();
    final match = agents.where((a) => a.agentName.toLowerCase() == name).firstOrNull;
    if (match != null) s = match.value;
  }
  return s;
}

/// The form's standard channels: lead-enum sources (or the defaults), plus
/// the customer's own unknown source, without "agent".
List<String> customerFormSources(List<String> sources, String? current) {
  final list = [...sources];
  final cur = (current ?? '').trim();
  if (cur.isNotEmpty &&
      cur.toLowerCase() != 'agent' &&
      !list.any((s) => s.toLowerCase() == cur.toLowerCase())) {
    list.add(cur);
  }
  return list.where((s) => s.toLowerCase() != 'agent').toList();
}

/// Requirement / remarks as the web form reads them (strings, or arrays of
/// strings / objects joined with ", ").
String customerFormText(Object? v, {Object? fallback}) {
  if (v is String) return v;
  if (v is List) {
    return v
        .map((e) {
          if (e is Map) {
            final t = _or([e['name'], e['text'], e['content'], e['title'], e['note']]);
            return t == null ? jsonEncode(e) : '$t';
          }
          return '$e';
        })
        .where((s) => s.isNotEmpty)
        .join(', ');
  }
  return fallback is String ? fallback : '';
}

// ─── Form: the live form's (q$) checks and body keys ─────────────────────────

/// GET /settings/crm → `!!(data.allowDuplicateCustomers ?? allowDuplicateCustomers)`:
/// when set, the form skips its own duplicate-mobile check.
bool customerDuplicatesAllowed(Json res) {
  final data = res['data'];
  final v = data is Map && data['allowDuplicateCustomers'] != null
      ? data['allowDuplicateCustomers']
      : res['allowDuplicateCustomers'];
  return _truthy(v);
}

/// GET /customers/check-phone: the number is refused only when the reply is
/// `blocked`, with its message.
String? customerPhoneBlocked(Json res) {
  if (!_truthy(res['blocked'])) return null;
  final m = jsStr(res['message']);
  return m.isNotEmpty ? m : 'Phone number already exists';
}

/// The Company Name select's `company`: the picked company's name, or the
/// attached company's when it is the one picked; '' otherwise.
String customerCompanyName(String? companyRef, List<Json> companies, Object? linkedCompany) {
  final ref = (companyRef ?? '').trim();
  if (ref.isEmpty) return '';
  final hit = companies.where((c) => jsStr(_or([c['_id'], c['id']])) == ref).firstOrNull;
  final name = jsStr(hit?['name']);
  if (name.isNotEmpty) return name;
  if (linkedCompany is Map && jsStr(linkedCompany['_id']) == ref) return jsStr(linkedCompany['name']);
  return '';
}

/// The body keys of Customer Category / Type, Company Name, the Live
/// Marketing block, Product Category Type and Additional Contacts. [source]
/// is the source as saved (`agent` for agents); the Live Marketing keys are
/// always sent, blank (rating 0) for other sources.
Json customerFormWebFields({
  required String? category,
  required String? type,
  required String source,
  required String? stage,
  required String sitePhoto,
  required String? companyRef,
  required List<Json> companies,
  Object? linkedCompany,
  required String? productType,
  required List<Json> additionalContacts,
  String? periodicPurchaseTime,
  String? customerPurchaseType,
  String? projectStatus,
  DateTime? projectUpcomingDate,
  int customerRating = 0,
  int buildingRating = 0,
  List<String> referralPersons = const [],
  List<Json> currentUsageProducts = const [],
  List<Json> sampleProducts = const [],
  String companyText = '',
}) {
  final live = crmIsLiveMarketing(source);
  final ref = (companyRef ?? '').trim();
  final isCompanyCategory = (category ?? '').trim().toLowerCase() == 'company';
  final resolvedCompanyName = isCompanyCategory
      ? customerCompanyName(ref, companies, linkedCompany)
      : companyText.trim();
  final srcLower = source.toLowerCase().trim();
  final isReferral = srcLower == 'referel' || srcLower == 'referral';
  final cleanReferrals = isReferral
      ? referralPersons.map((p) => p.trim()).where((p) => p.isNotEmpty).toSet().toList()
      : const <String>[];
  return {
    'company': resolvedCompanyName,
    'companyName': resolvedCompanyName,
    'companyRef': ref.isEmpty ? null : ref,
    'referralPersons': cleanReferrals,
    'referralPersonName': cleanReferrals.join(', '),
    'periodicPurchaseTime': periodicPurchaseTime ?? '',
    'customerPurchaseType': customerPurchaseType ?? '',
    'projectStatus': live ? (projectStatus ?? '') : '',
    'projectUpcomingDate': live && projectStatus == 'upcoming' && projectUpcomingDate != null
        ? projectUpcomingDate.toUtc().toIso8601String()
        : null,
    'sitePhoto': live ? sitePhoto : '',
    'constructionStage': live && (projectStatus == null || projectStatus == 'ongoing') ? (stage ?? '') : '',
    'customerRating': live ? customerRating : 0,
    'buildingRating': live ? customerRating == 0 && buildingRating == 0 ? 0 : buildingRating : 0,
    'liveMarketingRating': live ? crmStageRating(stage) : 0,
    'customerCategory': category ?? '',
    'customerType': type ?? '',
    'additionalContacts': additionalContacts,
    'productCategoryType': live ? '' : (productType ?? '').toLowerCase(),
    'currentUsageProducts': live ? currentUsageProducts : const [],
    'sampleProducts': live ? sampleProducts : const [],
  };
}

// ─── Extra endpoints the web page reads ──────────────────────────────────────

/// GET calls the customer pages need beyond [CrmRecordsRepository].
class CustomerPageApi {
  CustomerPageApi(this._api);
  final ApiClient _api;

  /// The one provided above [context] (tests inject a fake), or one built
  /// over the app's [ApiClient].
  static CustomerPageApi of(BuildContext context) {
    try {
      return Provider.of<CustomerPageApi>(context, listen: false);
    } on ProviderNotFoundException {
      return CustomerPageApi(context.read<ApiClient>());
    }
  }

  /// GET /leads/enums → sources (the list's and form's channels); null when
  /// the response has none, so callers fall back to [customerDefaultSources].
  Future<List<String>?> leadSources() async {
    final res = asJson(await _api.get('/leads/enums'));
    final s = res['sources'] ?? asJson(res['data'])['sources'];
    return s is List ? s.map((e) => '$e').toList() : null;
  }

  /// GET /users (the form's staff list).
  Future<List<Json>> users() async => listFrom(await _api.get('/users'), const ['users', 'data']);

  /// GET /vendors?… (the form's "Assign Vendor" names).
  Future<List<Json>> vendors() async => listFrom(await _api.get('/vendors'), const ['vendors', 'data']);

  /// GET /vendors/resolve-location-url?url= → pincode / district / city.
  Future<Json> resolveLocationUrl(String url) async =>
      asJson(await _api.get('/vendors/resolve-location-url', query: {'url': url}));

  /// GET /stages → dynamic construction stage names from Stage Management.
  Future<List<String>> stages() async {
    final res = await _api.get('/stages');
    return [
      for (final s in listFrom(res, const ['stages', 'data']))
        if (jsStr(s['stageName']).isNotEmpty) jsStr(s['stageName']),
    ];
  }

  /// GET /leads/referral-persons → saved referral names.
  Future<List<String>> referralPersons() async {
    final res = asJson(await _api.get('/leads/referral-persons'));
    final list = res['data'] ?? res['referralPersons'];
    return list is List ? [for (final x in list) if (jsStr(x).isNotEmpty) jsStr(x)] : const [];
  }

  /// POST /leads/referral-persons → persists a new referral name.
  Future<void> addReferralPerson(String name) async {
    if (name.trim().isEmpty) return;
    await _api.post('/leads/referral-persons', body: {'name': name.trim()});
  }
}

// ─── CSV export (the web's Export button) ────────────────────────────────────

const customerExportHeaders = [
  'Customer ID',
  'Name',
  'Mobile',
  'Email',
  'Location',
  'Assigned To',
  'Payment Status',
  'Total',
  'Paid',
  'Balance',
];

/// The export rows: each cell `"${v || ''}"` like the web (0 → blank).
String customerExportCsv(List<List<Object?>> rows) => [
  customerExportHeaders,
  ...rows,
].map((r) => r.map((v) => '"${jsStr(v)}"').join(',')).join('\n');

/// Saves `customers_YYYY-MM-DD.csv` where the user picks. True when saved.
Future<bool> saveCustomerCsv(String csv) async {
  final stamp = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  final uri = await fp.FilePicker.saveFile(
    fileName: 'customers_$stamp.csv',
    bytes: Uint8List.fromList(utf8.encode(csv)),
    mimeType: 'text/csv',
    dialogTitle: 'Save export',
  );
  return uri != null;
}
