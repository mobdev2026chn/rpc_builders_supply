import 'package:intl/intl.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';

// Pure data rules of the live web Companies pages (KQe list, O4 form, $Qe
// detail), kept free of widgets so they can be unit tested.

// ─── List (KQe) ────────────────────────────────────────────────────────────────

/// Location filter options: the Tamil Nadu districts plus the web's extra
/// cities (HQe).
const companyLocationOptions = [
  ...tamilNaduDistricts,
  'Bengaluru',
  'Kochi',
  'Hyderabad',
  'Visakhapatnam',
  'Mumbai',
  'Pune',
  'Delhi',
];

/// Web `g4`: an empty selection passes, otherwise a trimmed, case-insensitive
/// equality with any selected option.
bool companyFilterMatch(String? value, Iterable<String> selected) {
  if (selected.isEmpty) return true;
  final v = (value ?? '').trim().toLowerCase();
  return selected.any((s) => s.trim().toLowerCase() == v);
}

/// The four KPI values of the Companies page.
class CompanyKpiValues {
  const CompanyKpiValues({
    required this.totalCompanies,
    required this.totalSales,
    required this.totalPurchases,
    required this.totalPlants,
  });
  final num totalCompanies;
  final num totalSales;
  final num totalPurchases;
  final num totalPlants;
}

num _n(Object? v) => v is num ? v : (num.tryParse('${v ?? ''}') ?? 0);

/// Web `Fe`: GET /companies/stats while no search or filter is active,
/// otherwise the sums over the filtered rows.
CompanyKpiValues companyListKpis({
  Json? stats,
  required bool filtered,
  required List<Json> rows,
}) {
  if (!filtered && stats != null && stats.isNotEmpty) {
    return CompanyKpiValues(
      totalCompanies: _n(stats['totalCompanies']),
      totalSales: _n(stats['totalSalesValue']),
      totalPurchases: _n(stats['totalPurchasesValue']),
      totalPlants: _n(stats['totalPlants']),
    );
  }
  num sales = 0, purchases = 0, plants = 0;
  for (final r in rows) {
    sales += _n(r['totalSales']);
    purchases += _n(r['totalPurchases']);
    plants += _n(r['plantsCount']);
  }
  return CompanyKpiValues(
    totalCompanies: rows.length,
    totalSales: sales,
    totalPurchases: purchases,
    totalPlants: plants,
  );
}

/// "N invoices" under the Sales column: `salesCount || salesTransactions.length || 0`.
int companySalesCount(Json c) {
  final n = _n(c['salesCount']);
  if (n != 0) return n.toInt();
  return asJsonList(c['salesTransactions']).length;
}

/// Type tag colour key of the list: Supplier → purple, Client → blue, else cyan.
String companyTypeTone(String type) => type.contains('Supplier')
    ? 'purple'
    : (type.contains('Client') ? 'blue' : 'cyan');

// ─── Form (O4) ────────────────────────────────────────────────────────────────

/// Web O4 `T`: trims / upper- / lower-cases the inputs and applies the
/// numeric fallbacks (`Number(x) || default`). New companies also send
/// `availableCredit = creditLimit`.
Json companyFormPayload(Json values, {required bool editing}) {
  String t(String k) => '${values[k] ?? ''}'.trim();
  num or(String k, num fallback) {
    final v = _n(values[k]);
    return v == 0 || v.isNaN ? fallback : v;
  }

  final body = <String, dynamic>{
    ...values,
    'name': t('name'),
    'legalName': t('legalName'),
    'gstin': t('gstin').toUpperCase(),
    'panNumber': t('panNumber').toUpperCase(),
    'cinNumber': t('cinNumber').toUpperCase(),
    'tanNumber': t('tanNumber').toUpperCase(),
    'msmeNumber': t('msmeNumber').toUpperCase(),
    'phone': t('phone'),
    'altPhone': t('altPhone'),
    'email': t('email').toLowerCase(),
    'accountsEmail': t('accountsEmail').toLowerCase(),
    'website': t('website'),
    'contactPerson': t('contactPerson'),
    'contactDesignation': t('contactDesignation'),
    'contactPhone': t('contactPhone'),
    'contactEmail': t('contactEmail').toLowerCase(),
    'creditLimit': or('creditLimit', 0),
    'creditDueDays': or('creditDueDays', 30),
    'creditAlertThreshold': or('creditAlertThreshold', 10000),
    'rating': or('rating', 5),
  };
  if (!editing) body['availableCredit'] = or('creditLimit', 0);
  return body;
}

/// "Assigned Account Manager" options of the form: GET /users, active only,
/// labelled `name (email)`.
List<Json> companyFormStaff(List<Json> users) =>
    users.where((u) => u['isActive'] != false).toList();

String companyFormStaffLabel(Json u) =>
    '${str(u, const ['name', 'fullName'])} (${str(u, const ['email'])})';

// ─── Detail ($Qe) ─────────────────────────────────────────────────────────────

/// Web `Ht`: staff options of "Assign Account Manager" — active, not vendors
/// or customers, plus the current manager when missing from the list.
List<Json> companyAssignStaff(List<Json> staff, Json company) {
  final list = staff.where((s) {
    final role = s['role'];
    final roleName = str(
      role is Map ? asJson(role) : const <String, dynamic>{},
      const ['name'],
      str(s, const ['roleName']),
    );
    return s['isActive'] != false &&
        str(s, const ['userType']) != 'vendor' &&
        roleName.toLowerCase().trim() != 'customer';
  }).toList();
  final assigned = company['assignedTo'];
  final current = idOf(assigned);
  if (current.isNotEmpty &&
      !list.any((s) => str(s, const ['_id', 'id']) == current)) {
    final a = assigned is Map ? asJson(assigned) : const <String, dynamic>{};
    list.insert(0, {
      '_id': current,
      'fullName': str(a, const [
        'fullName',
      ], str(company, const ['assignedToName'], 'Assigned staff')),
      'email': str(a, const ['email']),
    });
  }
  return list;
}

/// `fullName || name || email || 'Staff'` with ` (designation || email)`.
String companyAssignStaffLabel(Json s) {
  final name = str(s, const ['fullName', 'name', 'email'], 'Staff');
  final extra = str(s, const ['designation', 'email']);
  return extra.isEmpty ? name : '$name ($extra)';
}

/// Web `Gt`: customers that can be attached — not attached yet and not
/// linked to another company.
List<Json> attachableCustomers(
  List<Json> all,
  List<Json> attached,
  String companyId,
) {
  final linked = attached.map((c) => str(c, const ['_id'])).toSet();
  return all.where((c) {
    final id = str(c, const ['_id', 'id']);
    if (id.isEmpty || linked.contains(id)) return false;
    final ref = idOf(c['companyRef']);
    return ref.isEmpty || ref == companyId;
  }).toList();
}

String attachCustomerLabel(Json c) {
  final id = str(c, const ['customerId']);
  final mobile = str(c, const ['mobile']);
  return '${str(c, const ['name', 'customerName'], 'Customer')}'
      '${id.isEmpty ? '' : ' ($id)'}'
      '${mobile.isEmpty ? '' : ' • $mobile'}';
}

/// Purchase tab "Payment Status": Paid when the status says so or the paid
/// amount covers the order value.
bool companyOrderPaid(Json o) {
  final total = _n(o['totalAmount']);
  return str(o, const ['paymentStatus']).toLowerCase() == 'paid' ||
      (total > 0 && _n(o['paidAmount']) >= total);
}

bool companyOrderDelivered(Json o) => const [
  'delivered',
  'delivery',
].contains(str(o, const ['status']).toLowerCase());

/// RFQ Quotation "Total Value": `totalAmount || subtotal || 0`.
num companyRfqValue(Json rfq) {
  final t = _n(rfq['totalAmount']);
  return t != 0 ? t : _n(rfq['subtotal']);
}

/// Web "Create New Task" templates (z0): validator → default name / description.
const companyTaskTemplates = <(String, String)>[
  (
    'Online Demo Meeting',
    'Schedule an online demo meeting to:\n- Walk through product catalog and specifications\n'
        '- Present pricing and order terms\n- Address technical and delivery requirements',
  ),
  (
    'On-site Client Visit',
    'Schedule an on-site visit to:\n- Inspect site construction requirements and access\n'
        '- Verify material quantity and delivery logistics\n- Meet site engineer or purchase supervisor',
  ),
  (
    'WhatsApp Appointment Reminder',
    'Send WhatsApp confirmation and material catalog for scheduled appointment.',
  ),
  (
    'Follow-up Call',
    'Schedule a follow-up call to discuss:\n- Previous conversation outcomes\n- Next steps\n'
        '- Any questions or concerns',
  ),
  (
    'Follow-up Email',
    'Send a follow-up email summarizing:\n- Quotation details and itemized pricing\n'
        '- Payment terms and delivery timeline\n- Action items for order finalization',
  ),
];

/// POST /companies/:id/tasks body of the web task modal (company target).
Json companyTaskBody({
  required String validator,
  required String title,
  required String description,
  required DateTime due,
}) {
  final iso = due.toUtc().toIso8601String();
  final local = due.toLocal();
  return {
    'title': title.trim().isNotEmpty
        ? title.trim()
        : (validator.isNotEmpty ? validator : 'Task Reminder'),
    'taskValidator': validator.isNotEmpty ? validator : 'Follow-up Call',
    'description': description.trim(),
    'priority': 'Medium',
    'status': 'Pending',
    'date':
        '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}',
    'dueDateTime': iso,
  };
}

// ─── Record Sale (u4) ──────────────────────────────────────────────────────────

/// Unit options (FQe): value → label.
const companySaleUnits = <String, String>{
  'cu.m': 'cu.m (Cubic Meters - RMC)',
  'Tons': 'Tons (Metric Tons - Aggregates/Steel)',
  'Bags': 'Bags (50kg Bags - Cement)',
  'Kg': 'Kg (Kilograms)',
  'Nos': 'Nos (Pieces / Units)',
  'Sq.Ft': 'Sq.Ft (Square Feet)',
  'Sq.M': 'Sq.M (Square Meters)',
  'Litres': 'Litres (Chemicals / Admixtures)',
  'Loads': 'Loads (Transit Mixer / Tipper Loads)',
  'Trips': 'Trips (Transportation Trips)',
  'Hours': 'Hours (Machinery Rental Hours)',
  'Bundles': 'Bundles (TMT Steel Bundles)',
  'Units': 'Units',
};

/// Dispatch Plant options: the company's plants, then the fixed plants
/// (value → label, de-duplicated by value).
Map<String, String> companySalePlants(List<Json> plants) {
  final out = <String, String>{};
  for (final p in plants) {
    final name = str(p, const ['name']);
    out.putIfAbsent(
      name,
      () => '$name (${str(p, const ['location'], 'Company Unit')})',
    );
  }
  for (final fixed in const [
    'Main Batching Plant (Perundurai)',
    'Erode Central RMC Plant',
    'Precast Casting Yard (Salem)',
    'Coimbatore Material Depot',
    'Direct Site Dispatch',
  ]) {
    out.putIfAbsent(fixed, () => fixed);
  }
  return out;
}

/// `Math.round(q * r + q * r * tax / 100)`.
num companySaleTotal(num quantity, num rate, num taxPercent) {
  final sub = quantity * rate;
  return (sub + sub * taxPercent / 100).round();
}

String _last6(DateTime now) {
  final ms = now.millisecondsSinceEpoch.toString();
  return ms.substring(ms.length - 6);
}

/// "From Customer Orders" option label.
String saleOrderLabel(Json o) =>
    '${str(o, const ['orderNumber', 'soNumber'])} — ${str(o, const ['product'], 'Order')}';

/// The fields the web fills from a picked order.
Json saleFromOrder(Json t, String companyAddress, {DateTime? now}) {
  final first = asJsonList(t['items']).firstOrNull ?? const <String, dynamic>{};
  final qty = _n(t['quantity']) != 0
      ? _n(t['quantity'])
      : (_n(first['quantity']) != 0 ? _n(first['quantity']) : 1);
  final rate = _n(t['sellingPrice']) != 0
      ? _n(t['sellingPrice'])
      : _n(first['price']);
  final total = _n(t['totalAmount']) != 0
      ? _n(t['totalAmount'])
      : (qty * rate * 1.18).round();
  final paid = str(t, const ['paymentStatus']) == 'Paid';
  final orderNumber = str(t, const ['orderNumber']);
  final orderStatus = str(t, const ['orderStatus']);
  return {
    'soNumber': str(t, const ['soNumber', 'orderNumber']),
    'invoiceNumber': orderNumber.isNotEmpty
        ? 'INV-${orderNumber.replaceAll(RegExp('[^a-zA-Z0-9]'), '')}'
        : 'INV-${_last6(now ?? DateTime.now())}',
    'itemDescription': str(t, const [
      'product',
    ], str(first, const ['name'], 'Commercial Concrete Supply')),
    'quantity': qty,
    'unitRate': rate,
    'taxPercent': 18,
    'totalAmount': total,
    'paidAmount': paid ? total : 0,
    'paymentStatus': paid ? 'Paid' : str(t, const ['paymentStatus'], 'Pending'),
    'dispatchStatus': orderStatus == 'Delivered'
        ? 'Delivered'
        : (orderStatus.isEmpty ? 'Delivered' : orderStatus),
    'destinationAddress': str(t, const ['deliveryLocation'], companyAddress),
  };
}

/// New invoice / SO numbers: `INV-` / `SO-` + the last six digits of the clock.
String companySaleNumber(String prefix, {DateTime? now}) =>
    '$prefix-${_last6(now ?? DateTime.now())}';

// ─── Activity Logs (fn) ────────────────────────────────────────────────────────

class CompanyActivityEntry {
  const CompanyActivityEntry({
    required this.id,
    required this.action,
    required this.description,
    required this.category,
    required this.performedBy,
    required this.timestamp,
  });
  final String id;
  final String action;
  final String description;
  final String category;
  final String performedBy;
  final DateTime timestamp;
}

/// Filter buttons: key → label (the label gets the count).
const companyActivityFilters = <String, String>{
  'all': 'All',
  'task': 'Tasks',
  'transaction': 'Orders & POs',
  'product': 'Products',
  'audit': 'Notes & Audits',
};

/// A JS template-literal rendering of a raw value (`${x}`), with null as ''.
String _js(Object? v) {
  if (v == null) return '';
  if (v is double && v == v.truncateToDouble() && v.abs() < 1e15) {
    return v.toInt().toString();
  }
  return '$v';
}

String _rs(Object? v) => '₹${Fmt.number(_n(v))}';

Json _firstList(Json j, List<String> keys) {
  for (final k in keys) {
    if (j[k] is List) return {'list': j[k]};
  }
  return const {'list': <dynamic>[]};
}

/// Web `fn`: the company's activity logs merged with its tasks, orders, sales
/// invoices and catalogue products (skipping ones a log already covers),
/// de-duplicated and newest first.
List<CompanyActivityEntry> buildCompanyActivity({
  required Json company,
  List<Json> tasks = const [],
  Json purchases = const {},
  List<Json> products = const [],
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final logs = asJsonList(company['activityLogs']);
  final created = dateOrNull(company, const ['createdAt']) ?? at;
  final entries = <CompanyActivityEntry>[];
  for (var i = 0; i < logs.length; i++) {
    final t = logs[i];
    entries.add(
      CompanyActivityEntry(
        id: str(t, const ['_id'], 'act-$i'),
        action: str(t, const ['action'], 'Activity Recorded'),
        description: str(t, const ['description']),
        category: str(t, const ['category'], 'audit'),
        performedBy: str(t, const ['performedBy'], 'System'),
        timestamp: dateOrNull(t, const ['timestamp']) ?? created,
      ),
    );
  }
  Set<String> metaSet(String key) => {
    for (final l in logs)
      if (str(asJson(l['meta']), [key]).isNotEmpty)
        str(asJson(l['meta']), [key]),
  };
  final taskIds = metaSet('taskId');
  final orderIds = metaSet('orderId');
  final orderNumbers = <String>{
    for (final l in logs) ...[
      str(asJson(l['meta']), const ['orderNumber']),
      for (final n
          in (asJson(l['meta'])['orderNumbers'] is List
              ? asJson(l['meta'])['orderNumbers'] as List
              : []))
        _js(n),
    ],
  }..remove('');
  final transactionIds = metaSet('transactionId');
  final productIds = metaSet('productId');

  for (var i = 0; i < tasks.length; i++) {
    final n = tasks[i];
    if (taskIds.contains(str(n, const ['_id']))) continue;
    final title = str(n, const ['title']);
    final date = str(n, const ['date'], 'No date');
    final priority = str(n, const ['priority'], 'Medium');
    final desc = str(n, const ['description']);
    entries.add(
      CompanyActivityEntry(
        id: 'task-${str(n, const ['_id'], '$i')}',
        action: str(n, const ['status']) == 'Completed'
            ? 'Task Completed: $title'
            : 'Task Scheduled: $title',
        description: desc.isNotEmpty
            ? '$desc (Due: $date, Priority: $priority)'
            : 'Due: $date | Priority: $priority | Assigned: ${str(n, const ['assignedToName'], 'Team')}',
        category: 'task',
        performedBy: str(n, const ['assignedToName'], 'Staff'),
        timestamp:
            dateOrNull(n, const ['createdAt']) ??
            dateOrNull(n, const ['date']) ??
            at,
      ),
    );
  }

  final orders = asJsonList(
    _firstList(purchases, const [
      'allOrders',
      'currentOrders',
      'orders',
      'purchaseOrders',
    ])['list'],
  );
  for (var i = 0; i < orders.length; i++) {
    final t = orders[i];
    if (orderIds.contains(str(t, const ['_id'])) ||
        orderNumbers.contains(str(t, const ['orderNumber', 'soNumber']))) {
      continue;
    }
    final delivered = const [
      'delivered',
      'delivery',
      'completed',
    ].contains(str(t, const ['status']).toLowerCase());
    final total = _n(t['totalAmount']) != 0
        ? _n(t['totalAmount'])
        : _n(t['sellingPrice']);
    final paid = t['paidAmount'] != null
        ? _n(t['paidAmount'])
        : (_n(t['advanceAmount']) != 0
              ? _n(t['advanceAmount'])
              : _n(t['receivedAmount']));
    final balance = t['balanceAmount'] != null
        ? _n(t['balanceAmount'])
        : (total - paid < 0 ? 0 : total - paid);
    final pay = str(t, const ['paymentStatus']).toLowerCase();
    final fullyPaid =
        pay == 'paid' ||
        pay == 'completed' ||
        (total > 0 && (balance <= 0 || paid >= total));
    entries.add(
      CompanyActivityEntry(
        id: 'ord-${str(t, const ['_id'], '$i')}',
        action: 'Order #${str(t, const ['orderNumber', 'soNumber'], 'PO')}',
        description:
            'Value: ${_rs(t['totalAmount'])} | Delivery: ${_js(t['status'])} | Payment: ${_js(t['paymentStatus'])}'
            '${delivered && fullyPaid ? ' — Auto-listed in Company Products' : ''}',
        category: 'transaction',
        performedBy: str(t, const ['assignedToName'], 'Procurement'),
        timestamp: dateOrNull(t, const ['createdAt']) ?? at,
      ),
    );
  }

  final sales = asJsonList(company['salesTransactions']);
  for (var i = 0; i < sales.length; i++) {
    final t = sales[i];
    if (transactionIds.contains(str(t, const ['_id'])) ||
        orderNumbers.contains(str(t, const ['soNumber']))) {
      continue;
    }
    entries.add(
      CompanyActivityEntry(
        id: 'st-${str(t, const ['_id'], '$i')}',
        action:
            'Sales Invoice #${str(t, const ['invoiceNumber', 'soNumber'], 'SO')}',
        description:
            '${str(t, const ['itemDescription'], 'Products')} — ${_rs(t['totalAmount'])} '
            '(Payment: ${_js(t['paymentStatus'])}, Dispatch: ${_js(t['dispatchStatus'])})',
        category: 'transaction',
        performedBy: 'Sales Team',
        timestamp:
            dateOrNull(t, const ['date']) ??
            dateOrNull(t, const ['createdAt']) ??
            at,
      ),
    );
  }

  for (var i = 0; i < products.length; i++) {
    final t = products[i];
    final source = str(t, const ['sourceOrderId']);
    if (productIds.contains(str(t, const ['_id', 'productId'])) ||
        (source.isNotEmpty && orderNumbers.contains(source))) {
      continue;
    }
    final rate = t['rate'] == null || t['rate'] == 0 || t['rate'] == ''
        ? 0
        : t['rate'];
    entries.add(
      CompanyActivityEntry(
        id: 'prd-${str(t, const ['_id', 'productId'], '$i')}',
        action: 'Product in Catalog: ${str(t, const ['name'])}',
        description:
            '${str(t, const ['category'], 'Material')} [${str(t, const ['brand'], 'Standard')}] — '
            '₹${_js(rate)}/${str(t, const ['unit'], 'Nos')} (Source: ${str(t, const ['productSource'], 'Catalog')})',
        category: 'product',
        performedBy: str(t, const ['addedBy'], 'Inventory'),
        timestamp: dateOrNull(t, const ['addedAt']) ?? at,
      ),
    );
  }

  final seen = <String>{};
  final unique = <CompanyActivityEntry>[];
  for (final e in entries) {
    final key =
        '${e.action}-${e.description}-${e.timestamp.millisecondsSinceEpoch}';
    if (seen.add(key)) unique.add(e);
  }
  // Stable newest-first sort (JS Array.sort is stable).
  final indexed = unique.asMap().entries.toList()
    ..sort((a, b) {
      final c = b.value.timestamp.compareTo(a.value.timestamp);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return [for (final e in indexed) e.value];
}

/// Web `pn`: "all" or an exact category match (so "Notes & Audits" lists
/// only `audit` entries although its count includes notes).
List<CompanyActivityEntry> filterCompanyActivity(
  List<CompanyActivityEntry> entries,
  String filter,
) => filter == 'all'
    ? entries
    : entries.where((e) => e.category == filter).toList();

/// The counts shown on the filter buttons.
int companyActivityCount(List<CompanyActivityEntry> entries, String filter) =>
    switch (filter) {
      'all' => entries.length,
      'audit' =>
        entries
            .where((e) => e.category == 'audit' || e.category == 'note')
            .length,
      _ => entries.where((e) => e.category == filter).length,
    };

/// dayjs `fromNow()` (relativeTime plugin, default thresholds and rounding).
String dayjsFromNow(DateTime time, {DateTime? now}) {
  final ms = time.difference(now ?? DateTime.now()).inMilliseconds;
  final months = ms / (1000 * 60 * 60 * 24 * 365.25 / 12);
  // (label, singular label, limit, value in the label's unit)
  final steps = <(String, num?, num)>[
    ('a few seconds', 44, ms / 1000),
    ('a minute', 89, ms / 1000),
    ('%d minutes', 44, ms / 60000),
    ('an hour', 89, ms / 60000),
    ('%d hours', 21, ms / 3600000),
    ('a day', 35, ms / 3600000),
    ('%d days', 25, ms / 86400000),
    ('a month', 45, ms / 86400000),
    ('%d months', 10, months),
    ('a year', 17, months),
    ('%d years', null, months / 12),
  ];
  var out = '';
  for (var i = 0; i < steps.length; i++) {
    var step = steps[i];
    final abs = step.$3.abs().round();
    if (step.$2 == null || abs <= step.$2!) {
      if (abs <= 1 && i > 0) step = steps[i - 1];
      out = step.$1.replaceFirst('%d', '$abs');
      break;
    }
  }
  return ms > 0 ? 'in $out' : '$out ago';
}

/// dayjs `format('DD MMM YYYY, hh:mm A')`.
String dayjsDateTime(DateTime time) =>
    DateFormat('dd MMM yyyy, hh:mm a', 'en_US').format(time.toLocal());
