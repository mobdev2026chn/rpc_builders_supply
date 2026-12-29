import '../../../core/utils/json.dart';
import 'crm_records_models.dart';

// The Customer RFQ page's data rules, ported literally from the live web
// bundle (CustomerRFQ page `EQe` and its modals). Pure functions so they can
// be unit tested; the screens only render what these return.

bool _truthy(Object? v) => v != null && v != false && v != '' && v != 0 && !(v is num && v.isNaN);

/// JS `String(v || '')`, with populated documents read by their id.
String _s(Object? v) => !_truthy(v) ? '' : (v is Map ? idOf(v) : '$v');

/// JS `Number(v) || 0`.
num _n(Object? v) {
  if (v is num) return v.isNaN ? 0 : v;
  if (v is bool) return v ? 1 : 0;
  final s = '${v ?? ''}'.trim();
  return s.isEmpty ? 0 : (num.tryParse(s) ?? 0);
}

/// `Number(v)` for a value that may be missing (`v == null` → null).
num? _nn(Object? v) => v == null ? null : _n(v);

/// JS `a || b`.
Object? _or(Object? a, Object? b) => _truthy(a) ? a : b;

String _lower(Object? v) => _s(v).toLowerCase().trim();

/// Last ten digits of a phone number (`replace(/\D/g, '').slice(-10)`).
String _phone10(Object? v) {
  final d = _s(v).replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

Json _obj(Object? v) => v is Map ? asJson(v) : const {};

// ─── Customer / source resolution ──────────────────────────────────────────

/// The customer an RFQ belongs to: by customer id, last ten phone digits or
/// email (EQe `U`).
Json? rfqMatchCustomer(Json rfq, List<Json> customers) {
  final id = _s(_or(rfq['customerId'], _obj(rfq['customerDetails'])['customerId'])).trim();
  final phone = _phone10(rfq['phone']);
  final email = _lower(rfq['email']);
  for (final c in customers) {
    if (id.isNotEmpty && [c['customerId'], c['_id'], c['id']].any((x) => _s(x) == id)) return c;
    if (phone.isNotEmpty && _phone10(_or(c['mobile'], c['phone'])) == phone) return c;
    if (email.isNotEmpty && _lower(c['email']) == email) return c;
  }
  return null;
}

/// EQe `Ut`: a customer RFQ (by source, customer id or a matching customer).
bool rfqIsCustomer(Json rfq, List<Json> customers) {
  if (rfq['sourceType'] == 'customer' ||
      _truthy(rfq['customerId']) ||
      _truthy(_obj(rfq['customerDetails'])['customerId'])) {
    return true;
  }
  return rfqMatchCustomer(rfq, customers) != null;
}

/// EQe `Wt`: a company RFQ.
bool rfqIsCompany(Json rfq) =>
    rfq['computedSource'] == 'company' ||
    rfq['sourceType'] == 'company' ||
    _truthy(rfq['companyId']) ||
    _truthy(rfq['companyRef']);

/// EQe `Gt`: customer or company (a lead otherwise). Only these convert
/// single items into orders.
bool rfqIsCustomerOrCompany(Json rfq, List<Json> customers) => rfqIsCompany(rfq) || rfqIsCustomer(rfq, customers);

// ─── The list rows (EQe `Kt`) ───────────────────────────────────────────────

/// Paid amount of one order, as the RFQ payment column counts it.
num _orderPaid(Json t) {
  final total = _n(_or(t['totalAmount'], t['sellingPrice']));
  final payments = t['payments'] is List
      ? asJsonList(t['payments']).fold<num>(0, (s, p) => s + _n(p['amount']))
      : 0;
  if (payments > 0) return payments;
  if (_n(t['paidAmount']) > 0) return _n(t['paidAmount']);
  if (_n(t['balanceAmount']) > 0) {
    final left = total - _n(t['balanceAmount']);
    return left > 0 ? left : 0;
  }
  return _lower(t['paymentStatus']) == 'paid' ? total : 0;
}

/// The orders created from an RFQ (by rfqId, rfqNumber, orderId(s) or order number).
List<Json> rfqLinkedOrders(Json rfq, List<Json> orders) {
  final refs = <String>{
    for (final v in [rfq['orderId'], ...(rfq['orderIds'] is List ? rfq['orderIds'] as List : const [])])
      if (_truthy(v)) _s(v),
  };
  final id = _s(rfq['_id']);
  final number = _s(rfq['rfqNumber']);
  return [
    for (final t in orders)
      if ((id.isNotEmpty && _s(t['rfqId']) == id) ||
          (number.isNotEmpty && _s(t['rfqNumber']) == number) ||
          refs.contains(_s(_or(t['_id'], t['id']))) ||
          refs.contains(_s(_or(t['orderNumber'], t['soNumber']))))
        t,
  ];
}

/// The "Payment" column: from the linked orders' payments, else the RFQ's own
/// status, overridden by the backend's credit `paymentStage`.
String rfqComputedPaymentStatus(Json rfq, List<Json> orders) {
  var status = _s(_or(_or(rfq['paymentStatus'], rfq['paymentMode']), 'Pending'));
  final linked = rfqLinkedOrders(rfq, orders);
  if (linked.isNotEmpty) {
    final total = linked.fold<num>(0, (s, t) => s + _n(_or(t['totalAmount'], t['sellingPrice'])));
    final paid = linked.fold<num>(0, (s, t) => s + _orderPaid(t));
    if (total > 0) {
      status = paid >= total ? 'Paid' : (paid > 0 ? 'Partial' : 'Pending');
    } else {
      status = linked.every((t) => _lower(t['paymentStatus']) == 'paid')
          ? 'Paid'
          : (paid > 0 ? 'Partial' : 'Pending');
    }
  }
  switch (rfq['paymentStage']) {
    case 'credit_declined':
      status = 'Credit Exceeded';
    case 'credit_insufficient':
      status = 'Credit Insufficient';
    case 'waiting':
      if (!status.toLowerCase().contains('paid')) status = 'Waiting';
  }
  return status;
}

/// One list row: the RFQ with `computedSource`, `customerAvailableCredit`
/// (customers and companies only) and `computedPaymentStatus`.
Json rfqWebRow(Json e, {List<Json> orders = const [], List<Json> customers = const []}) {
  final company = e['sourceType'] == 'company' || _truthy(e['companyId']) || _truthy(e['companyRef']);
  final match = company ? null : rfqMatchCustomer(e, customers);
  final customer = !company && rfqIsCustomer(e, customers);
  final limit = _n(e['customerCreditLimit'] ?? match?['creditLimit']);
  final used = _n(e['customerUsedCredit'] ?? match?['usedCredit']);
  final num available = e['customerAvailableCredit'] == null
      ? (match?['availableCredit'] == null ? (limit - used > 0 ? limit - used : 0) : _n(match!['availableCredit']))
      : _n(e['customerAvailableCredit']);
  final id = _or(e['_id'], e['id']);
  return {
    ...e,
    'id': id,
    '_id': id,
    'computedSource': company ? 'company' : (customer ? 'customer' : 'lead'),
    'customerAvailableCredit': customer || company ? available : null,
    'computedPaymentStatus': rfqComputedPaymentStatus(e, orders),
  };
}

/// Every row of the page, newest first.
List<RfqRecord> rfqWebRows(List<Json> rfqs, {List<Json> orders = const [], List<Json> customers = const []}) {
  int time(Json r) => DateTime.tryParse(_s(r['createdAt']))?.millisecondsSinceEpoch ?? 0;
  final rows = [for (final r in rfqs) rfqWebRow(r, orders: orders, customers: customers)]
    ..sort((a, b) => time(b) - time(a));
  return rows.map(RfqRecord.new).toList();
}

// ─── Values shown per row ──────────────────────────────────────────────────

/// Total column / Total Value KPI (summed over the rows): `totalAmount`, else
/// subtotal + GST + freight. The export still shows the subtotal, as on the web.
num rfqWebTotal(Json r) {
  final t = _n(r['totalAmount']);
  if (t != 0) return t;
  return _n(_or(r['subtotal'], 0)) + _n(_or(r['totalGst'], 0)) + _n(_or(r['negotiatedPrice'], 0));
}

/// The RFQ value used by the credit modals: `totalAmount || subtotal`.
num rfqValue(Json r) => _n(_or(r['totalAmount'], r['subtotal']));

/// A credit alert: flagged by the server or at or below the alert threshold.
bool rfqCreditAlert(Json e) {
  const flagged = {'Alert', 'Exceeded'};
  if (flagged.contains(e['creditAlertStatus']) || flagged.contains(e['customerCreditStatus'])) return true;
  final limit = _nn(e['customerCreditLimit']);
  final available = _nn(e['customerAvailableCredit']);
  return limit != null && limit > 0 && available != null && available <= _n(_or(e['customerCreditAlertThreshold'], 0));
}

/// The card's credit badge: `creditAlertStatus || customerCreditStatus`, else
/// "Alert" when at the threshold ('' for none).
String rfqCreditBadge(Json e) {
  final s = _s(_or(e['creditAlertStatus'], e['customerCreditStatus']));
  if (s.isNotEmpty) return s;
  final limit = _nn(e['customerCreditLimit']);
  final available = _nn(e['customerAvailableCredit']);
  return limit != null && limit > 0 && available != null && available <= _n(_or(e['customerCreditAlertThreshold'], 0))
      ? 'Alert'
      : '';
}

/// The Vendor column: "N Vendors" for multi-vendor RFQs, else the line or
/// RFQ vendor ('' when none).
String rfqVendorLabel(Json r) {
  final names = <String>{
    for (final i in asJsonList(r['items']))
      if (_s(i['vendorName']).trim().isNotEmpty) _s(i['vendorName']).trim(),
  };
  if (names.length > 1) return '${names.length} Vendors';
  final vendor = _obj(r['vendor']);
  return _s(
    _or(
      _or(_or(names.isEmpty ? null : names.first, r['assignedVendorName']), r['vendorName']),
      _or(vendor['companyName'], vendor['vendorName']),
    ),
  );
}

/// The search box keys.
bool rfqSearchMatch(Json e, String query) {
  final q = query.toLowerCase().trim();
  if (q.isEmpty) return true;
  return [
    'customerName',
    'phone',
    'rfqNumber',
    'location',
    'customerId',
    'leadId',
    'vendorName',
    'assignedVendorName',
  ].any((k) => _s(e[k]).toLowerCase().contains(q));
}

/// The status tabs: PENDING, ACCEPTED, DECLINED (or Rejected), INVOICE.
bool rfqInTab(Json e, String tab) {
  final status = _s(_or(e['status'], 'Pending')).toUpperCase();
  return switch (tab) {
    'ALL' => true,
    'DECLINED' => status == 'DECLINED' || status == 'REJECTED',
    'INVOICE' => _truthy(_obj(e['invoice'])['invoiceNumber']),
    _ => status == tab,
  };
}

/// The KPI cards and tab counts, over the rows left by search, source and
/// date (EQe `nn`).
class RfqWebStats {
  RfqWebStats(List<Json> rows)
    : total = rows.length,
      pending = rows.where((e) => _s(_or(e['status'], 'Pending')).toLowerCase() == 'pending').length,
      accepted = rows.where((e) => _s(e['status']).toLowerCase() == 'accepted').length,
      rejected = rows.where((e) => const {'declined', 'rejected'}.contains(_s(e['status']).toLowerCase())).length,
      creditAlerts = rows.where(rfqCreditAlert).length,
      invoices = rows.where((e) => _truthy(_obj(e['invoice'])['invoiceNumber'])).length,
      totalValue = rows.fold<num>(0, (s, e) => s + rfqWebTotal(e)),
      customerCount = rows.where((e) => e['computedSource'] == 'customer').length,
      leadCount = rows.where((e) => e['computedSource'] == 'lead').length;

  final int total;
  final int pending;
  final int accepted;
  final int rejected;
  final int creditAlerts;
  final int invoices;
  final num totalValue;
  final int customerCount;
  final int leadCount;
}

// ─── Credit approval review (EQe `sn` / `on`) ──────────────────────────────

/// Outstanding order balance of the RFQ's customer (matched by id, phone or
/// email), as the review modal's "Total Outstanding".
num rfqCustomerOutstanding(Json? customer, Json rfq, List<Json> orders) {
  final rfqPhone = _phone10(rfq['phone']);
  final custPhone = _phone10(_or(customer?['mobile'], customer?['phone']));
  final id = _s(_or(_or(customer?['customerId'], customer?['_id']), rfq['customerId']));
  final mongo = _s(customer?['_id']);
  final email = _lower(_or(customer?['email'], rfq['email']));
  num total = 0;
  for (final t in orders) {
    final ref = _s(t['customerId']);
    final phone = _phone10(t['customerPhone']);
    final mail = _lower(t['customerEmail']);
    final hit =
        (id.isNotEmpty && (ref == id || (mongo.isNotEmpty && ref == mongo))) ||
        (custPhone.isNotEmpty && phone == custPhone) ||
        (rfqPhone.isNotEmpty && phone == rfqPhone) ||
        (email.isNotEmpty && mail == email);
    if (!hit) continue;
    final balance = _n(t['computedBalance'] ?? t['balanceAmount']);
    if (balance > 0) total += balance;
  }
  return total;
}

/// The review modal's "Available Credit".
num rfqReviewAvailableCredit(Json? customer, Json rfq) {
  if (customer?['availableCredit'] != null) return _n(customer!['availableCredit']);
  if (rfq['customerAvailableCredit'] != null) return _n(rfq['customerAvailableCredit']);
  final d = _n(customer?['creditLimit']) - _n(customer?['usedCredit']);
  return d > 0 ? d : 0;
}

// ─── Move to Order / Credit Limit modal (`dQe`) ─────────────────────────────

/// The party's credit (`uQe`): the company or customer details, else the
/// credit SuperAdmin approved for this lead RFQ.
class RfqCreditSummary {
  const RfqCreditSummary({
    required this.limit,
    required this.used,
    required this.available,
    required this.partyLabel,
    this.days = 0,
    this.dueDate,
    this.expired = false,
  });

  factory RfqCreditSummary.of(Json rfq) {
    final details = _obj(rfq['computedSource'] == 'company' ? rfq['companyDetails'] : rfq['customerDetails']);
    if (rfq[rfq['computedSource'] == 'company' ? 'companyDetails' : 'customerDetails'] is Map) {
      final limit = _n(details['creditLimit']);
      final used = _n(details['usedCredit']);
      return RfqCreditSummary(
        limit: limit,
        used: used,
        available: limit - used > 0 ? limit - used : 0,
        partyLabel: rfq['computedSource'] == 'company' ? 'Company' : 'Customer',
        days: _n(details['creditDueDays']),
        dueDate: dateOrNull(details, const ['creditDueDate']),
        expired: _truthy(details['creditExpired']),
      );
    }
    final decision = _obj(rfq['creditApprovalDecision']);
    final granted = rfq['creditApprovalStatus'] == 'approved' ? _n(decision['creditGranted']) : 0;
    return RfqCreditSummary(
      limit: granted,
      used: 0,
      available: granted,
      partyLabel: 'Lead',
      days: _n(decision['creditDays']),
    );
  }

  final num limit;
  final num used;
  final num available;
  final String partyLabel;
  final num days;
  final DateTime? dueDate;
  final bool expired;
}

/// Payment methods and online modes of the payment editor.
const rfqPaymentMethods = [('credit', 'Credit'), ('cash', 'Cash'), ('online', 'Online Payment')];
const rfqOnlineModes = [('card', 'Card'), ('upi', 'UPI'), ('bank transfer', 'Bank Transfer'), ('cheque', 'Cheque')];

/// `d2`: what a payment line still needs ('' when complete).
String rfqPaymentMethodError(String method, String onlineMode, String referenceId) {
  if (method.isEmpty) return 'Choose a payment method.';
  if (method == 'online') {
    if (onlineMode.isEmpty) return 'Choose the payment mode: Card, UPI, Bank Transfer or Cheque.';
    if (referenceId.trim().isEmpty) return 'Enter the Reference ID (transaction / UTR / cheque number).';
  }
  return '';
}

/// The per-line message under the amount (`ie`).
String rfqPaymentLineError(String method, num amount, String onlineMode, String referenceId) {
  if (method.isEmpty) return 'Select a payment method';
  if (amount <= 0) return 'Enter an amount';
  return rfqPaymentMethodError(method, onlineMode, referenceId);
}

String _inr(num v) => '₹${_group(v)}';

/// `toLocaleString('en-IN')`.
String _group(num v) {
  final neg = v < 0;
  final abs = v.abs();
  final whole = abs.truncate();
  final frac = abs - whole;
  var digits = '$whole';
  var out = '';
  if (digits.length > 3) {
    out = ',${digits.substring(digits.length - 3)}';
    digits = digits.substring(0, digits.length - 3);
    while (digits.length > 2) {
      out = ',${digits.substring(digits.length - 2)}$out';
      digits = digits.substring(0, digits.length - 2);
    }
    out = '$digits$out';
  } else {
    out = digits;
  }
  if (frac > 0) {
    final f = frac.toStringAsFixed(3).substring(1).replaceAll(RegExp(r'0+$'), '');
    if (f != '.') out = '$out$f';
  }
  return neg ? '-$out' : out;
}

/// ₹ amount as the web prints it (`₹${n.toLocaleString('en-IN')}`).
String rfqRupees(Object? v) => _inr(_n(v));

/// Parses an entered rupee string like `"₹ 10,000"` into a numeric value.
num rfqParseRupees(String text) => num.tryParse(text.replaceAll(RegExp(r'[₹,\s]'), '').trim()) ?? 0;

/// Formats a numeric amount like the Web `InputNumber` formatter (`"₹ 10,000"`).
String rfqFormatRupeesInput(num v) => '₹ ${_group(v)}';

/// One Account-Company split group for Tab 2 (`companySplits` in `RfqMoveToOrderModal.jsx`).
class RfqCompanySplit {
  const RfqCompanySplit({
    required this.key,
    required this.accountCompanyId,
    required this.accountCompanyName,
    required this.items,
    required this.subtotal,
  });

  final String key;
  final String accountCompanyId;
  final String accountCompanyName;
  final List<Json> items;
  final num subtotal;
}

/// Groups RFQ line items by assigned Account Company, matching `RfqMoveToOrderModal.jsx`.
List<RfqCompanySplit> rfqCompanySplits(Json rfq) {
  final rfqItems = asJsonList(rfq['items']);
  final hasAssigned = rfqItems.any((it) => _truthy(it['accountCompanyId']) || _truthy(it['accountCompanyName']));
  if (!hasAssigned || rfqItems.isEmpty) return const [];

  final rfqAmount = rfqValue(rfq);
  final groups = <String, ({String compId, String label, List<Json> items, double subtotal})>{};
  for (final it in rfqItems) {
    final compId = _s(it['accountCompanyId']).trim();
    final compName = _s(it['accountCompanyName']).trim();
    final key = compId.isNotEmpty ? compId : (compName.isNotEmpty ? compName : '__unassigned__');
    final label = compName.isNotEmpty ? compName : 'General / Unassigned';
    final qty = _n(it['quantity']) > 0 ? _n(it['quantity']) : 1;
    final unitPrice = _n(it['negotiatedPrice']) > 0 ? _n(it['negotiatedPrice']) : _n(it['price']);
    final gstPct = it['gstPercent'] != null ? _n(it['gstPercent']) : 18;
    final computedTotal = ((qty * unitPrice * (1 + gstPct / 100)) * 100).round() / 100;
    final itemAmt = _n(it['itemTotal']) > 0 ? _n(it['itemTotal']).toDouble() : computedTotal;

    final prev = groups[key];
    if (prev == null) {
      groups[key] = (compId: compId, label: label, items: [it], subtotal: itemAmt);
    } else {
      prev.items.add(it);
      groups[key] = (
        compId: prev.compId,
        label: prev.label,
        items: prev.items,
        subtotal: ((prev.subtotal + itemAmt) * 100).round() / 100,
      );
    }
  }

  final rawList = groups.entries.toList();
  final rawSum = rawList.fold<double>(0, (s, e) => s + e.value.subtotal);
  final out = <RfqCompanySplit>[];
  if (rfqAmount > 0 && rawSum > 0 && (rawSum - rfqAmount).abs() > 0.01) {
    double running = 0;
    for (var i = 0; i < rawList.length; i++) {
      final entry = rawList[i];
      final sub = i == rawList.length - 1
          ? ((rfqAmount - running) > 0 ? ((rfqAmount - running) * 100).round() / 100 : 0.0)
          : ((entry.value.subtotal / rawSum) * rfqAmount * 100).round() / 100;
      running += sub;
      out.add(
        RfqCompanySplit(
          key: entry.key,
          accountCompanyId: entry.value.compId,
          accountCompanyName: entry.value.label,
          items: entry.value.items,
          subtotal: sub,
        ),
      );
    }
  } else {
    for (var i = 0; i < rawList.length; i++) {
      final entry = rawList[i];
      final sub = (rfqAmount > 0 && rawSum == 0 && rawList.length == 1) ? rfqAmount : entry.value.subtotal;
      out.add(
        RfqCompanySplit(
          key: entry.key,
          accountCompanyId: entry.value.compId,
          accountCompanyName: entry.value.label,
          items: entry.value.items,
          subtotal: sub,
        ),
      );
    }
  }
  return out;
}

/// The toast after POST /rfqs/:id/accept (`mn`); `.$2` is true for the
/// warning variants.
(String, bool) rfqMoveToOrderMessage(Json res, Json rfq, {required String firstMode, required bool isCustomer}) {
  final orders = asJsonList(res['orders']);
  final order = res['order'] is Map ? asJson(res['order']) : (orders.isEmpty ? const <String, dynamic>{} : orders.first);
  final number = _s(_or(_or(order['orderNumber'], order['soNumber']), 'NEW-ORDER'));
  final pay = _obj(res['payment']);
  final amount = _n(pay['amount']);
  final lines = pay['lines'] is List ? (pay['lines'] as List).length : 1;
  final credit = _n(pay['creditUsed'] ?? pay['creditApplied']);
  final onCredit = credit > 0
      ? ' ${_inr(credit)} is on credit — it stays as balance due until the customer settles credit.'
      : '';
  final rfqNo = _s(rfq['rfqNumber']);
  if (_truthy(pay['creditInsufficient'])) {
    final avail = _n(pay['creditAvailable']);
    return (
      'Order #$number created from RFQ #$rfqNo — status: '
          '${avail > 0 ? 'Credit Insufficient (only ${_inr(avail)} credit available)' : 'Credit Exceeded (no credit available)'}'
          '. Nothing is sent to Accounts yet. Set the credit limit (Credit Limit → SuperAdmin approval); then the status '
          'changes to Waiting and the cash / online payment goes to Accounts automatically.',
      true,
    );
  }
  if (_truthy(pay['creditPartial'])) {
    return (
      'Order #$number created from RFQ #$rfqNo. Only ${_inr(credit)} credit was available and is used (balance due '
          'until settled); ${_inr(_n(pay['creditShortfall']))} stays as normal balance due.'
          '${amount > 0 ? ' ${_inr(amount)} is sent to Accounts for approval.' : ' The order is in Order Management.'}',
      true,
    );
  }
  if (_truthy(pay['pendingApproval']) && !isCustomer) {
    return (
      'Lead order #$number created from RFQ #$rfqNo: ${_inr(amount)} sent to Accounts for approval.$onCredit '
          '"${_s(_or(rfq['customerName'], 'The lead'))}" becomes a customer automatically when the order is delivered.',
      false,
    );
  }
  if (_truthy(pay['pendingApproval'])) {
    return (
      'RFQ #$rfqNo sent to Accounts: ${_inr(amount)} ${lines > 1 ? 'cash / online payment' : '$firstMode payment'} '
          'needs approval.$onCredit Order #$number appears in Order Management once Accounts approves it.',
      false,
    );
  }
  return ('RFQ #$rfqNo moved to Order #$number.${onCredit.isEmpty ? ' No payment recorded yet.' : onCredit}', false);
}

// ─── Credit Requests modal (`oQe`) ─────────────────────────────────────────

const rfqCreditStatusLabels = {'pending': 'Pending', 'approved': 'Approved', 'declined': 'Rejected'};

/// RFQs with a credit request, for one status tab, searched and newest first.
List<RfqRecord> rfqCreditRequests(List<RfqRecord> rfqs, String status, String query) {
  final q = query.trim().toLowerCase();
  DateTime? when(RfqRecord r) =>
      dateOrNull(status == 'pending' ? r.creditRequest : r.creditDecision, [
        status == 'pending' ? 'requestedAt' : 'resolvedAt',
      ]) ??
      r.createdAt;
  final rows = [
    for (final r in rfqs)
      if (r.raw['creditApprovalStatus'] == status &&
          (q.isEmpty ||
              [
                r.raw['rfqNumber'],
                r.raw['customerName'],
                r.raw['companyName'],
                r.raw['phone'],
                r.creditRequest['requestedBy'],
              ].any((v) => _s(v).toLowerCase().contains(q))))
        r,
  ];
  rows.sort((a, b) {
    final x = when(a)?.millisecondsSinceEpoch ?? 0;
    final y = when(b)?.millisecondsSinceEpoch ?? 0;
    return y - x;
  });
  return rows;
}

/// Count of RFQs per credit request status.
int rfqCreditRequestCount(List<RfqRecord> rfqs, String status) =>
    rfqs.where((r) => r.raw['creditApprovalStatus'] == status).length;

/// The Expired tab rows matching the search (name, code, phone, staff).
List<Json> rfqExpiredCredits(List<Json> expired, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return expired;
  return [
    for (final e in expired)
      if ([e['name'], e['code'], e['phone'], e['assignedTo']].any((v) => _s(v).toLowerCase().contains(q))) e,
  ];
}

// ─── Line items (RFQ details / Requested Materials) ─────────────────────────

/// A line's amounts as the web prints them: base, GST % (18 when unset), GST
/// amount and line total.
({num base, num gstPercent, num gst, num total}) rfqItemAmounts(Json e) {
  final base = _n(_or(e['price'], 0)) * _n(_or(e['quantity'], 1));
  final pct = e['gstPercent'] == null ? 18 : _n(e['gstPercent']);
  final gst = e['gstAmount'] == null ? (base * pct / 100 * 100).round() / 100 : _n(e['gstAmount']);
  final total = e['itemTotal'] == null ? base + gst : _n(e['itemTotal']);
  return (base: base, gstPercent: pct, gst: gst, total: total);
}

/// Ordered lines: `orderStatus === 'Ordered'` or an order id.
bool rfqItemOrdered(Json e) => e['orderStatus'] == 'Ordered' || _truthy(e['orderId']);

/// A line's vendor, falling back to the RFQ's.
String rfqItemVendor(Json e, Json rfq, {bool rfqVendorFirst = false}) {
  final vendor = _obj(e['vendor']);
  final own = _or(_or(e['vendorName'], vendor['name']), vendor['companyName']);
  final fallback = rfqVendorFirst
      ? _or(rfq['vendorName'], rfq['assignedVendorName'])
      : _or(rfq['assignedVendorName'], rfq['vendorName']);
  return _s(_or(own, fallback));
}

/// Distinct line vendors (RFQ details "Vendor Assignment").
List<String> rfqLineVendors(Json rfq) => <String>{
  for (final e in asJsonList(rfq['items']))
    if (_s(_or(_or(e['vendorName'], _obj(e['vendor'])['name']), _obj(e['vendor'])['companyName'])).isNotEmpty)
      _s(_or(_or(e['vendorName'], _obj(e['vendor'])['name']), _obj(e['vendor'])['companyName'])),
}.toList();

/// Amount in words, as the invoice prints it (`fQe`).
String rfqAmountInWords(Object? value) {
  final t = _n(value).round();
  if (t <= 0) return 'Zero Rupees Only';
  const ones = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine'];
  const teens = [
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];
  const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
  String two(int e) {
    if (e == 0) return '';
    if (e < 10) return ones[e];
    if (e < 20) return teens[e - 10];
    final u = e % 10;
    return tens[e ~/ 10] + (u == 0 ? '' : ' ${ones[u]}');
  }

  String three(int e) {
    final h = e ~/ 100;
    final r = e % 100;
    var out = '';
    if (h > 0) {
      out += '${ones[h]} Hundred';
      if (r > 0) out += ' and ';
    }
    if (r > 0) out += two(r);
    return out;
  }

  final crore = t ~/ 10000000;
  var rest = t % 10000000;
  final lakh = rest ~/ 100000;
  rest %= 100000;
  final thousand = rest ~/ 1000;
  rest %= 1000;
  var out = '';
  if (crore > 0) out += '${three(crore)} Crore ';
  if (lakh > 0) out += '${three(lakh)} Lakh ';
  if (thousand > 0) out += '${three(thousand)} Thousand ';
  if (rest > 0) out += three(rest);
  return '${out.trim()} Rupees Only';
}

/// Web-computed values carried on a list row.
extension RfqWebRow on RfqRecord {
  /// `computedSource` (customer / lead / company).
  String get computedSource => sourceType;

  /// Customer or company — single items convert to orders, the move-to-order
  /// modal is not a lead order.
  bool get isCustomerOrCompany => computedSource == 'customer' || computedSource == 'company';

  /// Available Credit column (null shows "—").
  num? get listAvailableCredit =>
      isCustomerOrCompany && raw['customerAvailableCredit'] != null ? _n(raw['customerAvailableCredit']) : null;

  String get computedPaymentStatus =>
      _s(_or(_or(_or(raw['computedPaymentStatus'], raw['paymentStatus']), raw['paymentMode']), 'Pending'));

  num get webTotal => rfqWebTotal(raw);
}
