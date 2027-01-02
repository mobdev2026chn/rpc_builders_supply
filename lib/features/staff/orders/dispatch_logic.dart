import 'dart:math' as math;

import '../../../core/utils/json.dart';

// Literal ports of the data rules behind the live Dispatch Manager page
// (web component F1e and its helpers h6, Gy/Uy/Ky/Wy, Bt, Ft, the vendor
// scope useMemos and the search filters). Kept free of Flutter so they can be
// unit-tested against the web behaviour.

// ─── JS-like value helpers ────────────────────────────────────────────────────

/// JavaScript truthiness of a JSON value.
bool jsTruthy(dynamic v) {
  if (v == null || v == false) return false;
  if (v is String) return v.isNotEmpty;
  if (v is num) return v != 0 && !v.isNaN;
  return true;
}

/// `String(v)` (objects become "[object Object]", missing values "").
String jsString(dynamic v) {
  if (v == null) return '';
  if (v is String) return v;
  if (v is num || v is bool) return v.toString();
  if (v is List) return v.map(jsString).join(',');
  return '[object Object]';
}

/// First truthy value among dotted [paths] (`a.x || a.y || …`), else null.
dynamic firstTruthy(Json json, List<String> paths) {
  for (final p in paths) {
    final v = pick(json, p);
    if (jsTruthy(v)) return v;
  }
  return null;
}

/// `String(a || b || … || '')`.
String orStr(Json json, List<String> paths) => jsString(firstTruthy(json, paths));

/// `Number(v)`: null → 0, '' → 0, unparsable → NaN.
double jsNumber(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final s = v.trim();
    if (s.isEmpty) return 0;
    return double.tryParse(s) ?? double.nan;
  }
  return double.nan;
}

bool _finitePositive(double v) => v.isFinite && v > 0;

/// `x.replace(/\D/g, '').slice(-10)`.
String last10Digits(String v) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

/// `YYYY-MM-DD` of [d] (dayjs().format('YYYY-MM-DD')).
String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Whole-number amounts without decimals, like `Number(x)` printed in JS.
num cleanNum(num v) => v % 1 == 0 ? v.toInt() : v;

// ─── Delivery charge (h6) ─────────────────────────────────────────────────────

/// The quotation list of an order / dispatch record
/// (`e.vendorQuotations || e.dispatchDetails?.vendorQuotations || []`).
List<Json> quotationsOf(Json e) {
  final top = e['vendorQuotations'];
  if (top is List) return asJsonList(top);
  return asJsonList(pick(e, 'dispatchDetails.vendorQuotations'));
}

/// Maximum allowed delivery charge across selected orders
/// (matches Web `DispatchModal.jsx` `maxDeliveryCharge`).
num? dispatchMaxDeliveryCharge(List<Json> selectedOrders) {
  if (selectedOrders.isEmpty) return null;
  double total = 0;
  for (final o in selectedOrders) {
    final raw = firstTruthy(o, const ['totalAmount', 'sellingPrice', 'amount', 'subtotal']);
    final v = jsNumber(raw);
    if (v.isFinite) total += v;
  }
  return cleanNum((total * 100).round() / 100);
}

/// Initial delivery charge of an order / dispatch record (web h6).
num initialDeliveryCharge(Json e) {
  for (final p in const ['deliveryCharge', 'dispatchDetails.deliveryCharge', 'dispatchDetails.charges', 'charges']) {
    final v = jsNumber(pick(e, p));
    if (_finitePositive(v)) return cleanNum(v);
  }
  for (final p in const ['transportCharge', 'dispatchDetails.transportCharge', 'negotiatedPrice', 'freightAmount']) {
    final v = jsNumber(pick(e, p));
    if (_finitePositive(v)) return cleanNum(v);
  }
  final quotes = quotationsOf(e);
  final byKey = <String, Json>{};
  for (final q in quotes) {
    if (jsTruthy(q['vendorId'])) byKey[jsString(q['vendorId'])] = q;
    if (jsTruthy(q['vendorName'])) byKey[jsString(q['vendorName']).toLowerCase().trim()] = q;
  }
  final id = orStr(e, const ['deliveryVendorId', 'vendorId', 'dispatchDetails.vendorId']);
  final name = orStr(e, const ['deliveryVendor', 'vendorName', 'dispatchDetails.vendorName']).toLowerCase().trim();
  final q = byKey[id] ?? byKey[name] ?? quotes.where((q) => q['isSelected'] == true).firstOrNull;
  if (q != null) {
    final c = jsNumber(q['amount'] ?? q['rate']);
    if (_finitePositive(c)) return cleanNum(c);
  }
  final items = asJsonList(e['items']);
  if (items.isNotEmpty) {
    final sum = items.fold<double>(0, (s, i) {
      final n = jsNumber(i['negotiatedPrice']);
      return s + (n.isNaN ? 0 : n);
    });
    if (sum > 0) return cleanNum(sum);
  }
  return 0;
}

// ─── Distance estimate (Gy / Uy / Ky / Wy) ───────────────────────────────────

/// Known Tamil Nadu towns used for the local distance estimate (web Wy).
const Map<String, (double, double)> knownPlaces = {
  'erode': (11.341, 77.7172),
  'perundurai': (11.2758, 77.5843),
  'bhavani': (11.4468, 77.6833),
  'coimbatore': (11.0168, 76.9558),
  'salem': (11.6643, 78.146),
  'tirupur': (11.1085, 77.3411),
  'tiruppur': (11.1085, 77.3411),
  'karur': (10.9601, 78.0766),
  'namakkal': (11.2189, 78.1674),
  'dindigul': (10.3673, 77.9803),
  'madurai': (9.9252, 78.1198),
  'goripalayam': (9.9288, 78.131),
  'trichy': (10.7905, 78.7047),
  'tiruchirappalli': (10.7905, 78.7047),
  'thanjavur': (10.787, 79.1378),
  'chennai': (13.0827, 80.2707),
  'vellore': (12.9165, 79.1325),
  'tirunelveli': (8.7139, 77.7567),
  'thoothukudi': (8.7642, 78.1348),
  'kanyakumari': (8.0883, 77.5385),
  'nagapattinam': (10.7656, 79.8424),
  'cuddalore': (11.748, 79.7714),
  'villupuram': (11.9401, 79.4861),
  'dharmapuri': (12.1211, 78.1582),
  'krishnagiri': (12.5186, 78.2138),
  'theni': (10.0104, 77.4768),
  'virudhunagar': (9.568, 77.9624),
  'sivaganga': (9.8433, 78.4809),
  'ramanathapuram': (9.3639, 78.8395),
  'pudukkottai': (10.3797, 78.8208),
  'ariyalur': (11.1401, 79.0786),
  'perambalur': (11.2342, 78.882),
  'nilgiris': (11.4102, 76.695),
  'ooty': (11.4102, 76.695),
  'tiruvannamalai': (12.2253, 79.0747),
  'kanchipuram': (12.8342, 79.7036),
  'tiruvallur': (13.1231, 79.912),
  'ranipet': (12.9272, 79.3331),
  'tenkasi': (8.9594, 77.3152),
  'tirupathur': (12.4965, 78.5678),
  'chengalpattu': (12.6841, 79.9836),
  'kallakurichi': (11.7383, 78.9639),
  'mayiladuthurai': (11.1075, 79.6524),
};

/// Road distance estimate in whole km (web Uy: haversine × 1.25, min 1).
int? roadEstimateKm(double lat1, double lon1, double lat2, double lon2) {
  if ([lat1, lon1, lat2, lon2].any((v) => v.isNaN)) return null;
  const rad = math.pi / 180;
  final dLat = (lat2 - lat1) * rad;
  final dLon = (lon2 - lon1) * rad;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad * lat1) * math.cos(rad * lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
  final km = 6371 * (2 * math.atan2(math.sqrt(a), math.sqrt(1 - a)));
  return math.max(1, (km * 1.25).round());
}

/// "lat, lon" typed into an address (web Ky; not anchored, like the web).
(double, double)? parseCoordinates(String text) {
  final m = RegExp(r'([-+]?\d{1,2}(?:\.\d+)?)\s*[,/ ]\s*([-+]?\d{1,3}(?:\.\d+)?)').firstMatch(text.trim());
  if (m == null) return null;
  final lat = double.parse(m.group(1)!);
  final lon = double.parse(m.group(2)!);
  if (lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180) return (lat, lon);
  return null;
}

(double, double)? _placeIn(String text) {
  for (final e in knownPlaces.entries) {
    if (text.contains(e.key)) return e.value;
  }
  return null;
}

/// Local "from → to" distance shown before the server answers (web Gy).
String estimateKm(String from, String to) {
  if (from.isEmpty && to.isEmpty) return '20 KM';
  final f = from.toLowerCase().trim();
  final t = to.toLowerCase().trim();
  if (f.isEmpty || t.isEmpty) {
    final one = t.isNotEmpty ? t : f;
    final place = _placeIn(one);
    if (place != null) {
      final km = roadEstimateKm(11.341, 77.7172, place.$1, place.$2);
      return km == null ? '25 KM' : '$km KM';
    }
    return '25 KM';
  }
  final a = parseCoordinates(f) ?? _placeIn(f);
  final b = parseCoordinates(t) ?? _placeIn(t);
  if (a != null && b != null) {
    final km = roadEstimateKm(a.$1, a.$2, b.$1, b.$2);
    if (km != null) return km <= 2 ? '8 KM' : '$km KM';
  }
  return f == t ? '5 KM' : '25 KM';
}

// ─── Products (Bt) ───────────────────────────────────────────────────────────

/// Unique product names of the orders being dispatched (web Bt).
List<String> dispatchProducts(Iterable<Json> rows) {
  final out = <String>{};
  for (final e in rows) {
    final listed = e['noOfProducts'];
    final items = asJsonList(e['items']);
    if (listed is List && listed.isNotEmpty) {
      out.addAll(listed.map(jsString));
    } else if (items.isNotEmpty) {
      out.addAll(items.map((i) => i['name']).where(jsTruthy).map(jsString));
    } else {
      final p = firstTruthy(e, const ['product', 'material']);
      if (p != null) out.add(jsString(p));
    }
  }
  return out.toList();
}

// ─── Vendor visibility scope ─────────────────────────────────────────────────

/// Who is looking at the Dispatch Manager (the web's `c`, `s` and `u` flags).
class DispatchViewer {
  DispatchViewer({required this.user, required this.isSuperAdmin});

  /// The signed-in user's raw JSON (`_id`, `email`, `fullName`, `vendorId`,
  /// `assignedVendors`, `designation`, `roleName` / `role`).
  final Json user;

  /// `Kn().isSuperAdmin`.
  final bool isSuperAdmin;

  /// Lower-cased role name without spaces, dashes or underscores.
  String get roleKey {
    final role = user['role'];
    final raw = firstTruthy(user, const ['roleName']) ?? (role is Map ? asJson(role)['name'] : role) ?? '';
    return jsString(raw).toLowerCase().trim().replaceAll(RegExp(r'[\s\-_]'), '');
  }

  /// Full access (`c`): super admin or an "admin" role.
  bool get isAdmin => isSuperAdmin || roleKey == 'superadmin' || roleKey == 'admin';

  bool get isDispatchRole => roleKey == 'dispatchmanager' || roleKey.contains('dispatch');

  /// Vendor login (`u`) — also shows "Vendor Portal: Assigned Deliveries Only".
  bool get isVendor =>
      roleKey == 'vendor' ||
      roleKey.contains('vendor') ||
      user['designation'] == 'Vendor' ||
      jsTruthy(user['vendorId']) ||
      (user['assignedVendors'] is List && (user['assignedVendors'] as List).isNotEmpty);

  /// Sees every order / dispatch record the server returns.
  bool get seesAll => isAdmin || isDispatchRole || !isVendor;
}

/// Vendor ids and lower-cased names linked to a vendor login.
class VendorScopeKeys {
  VendorScopeKeys(this.ids, this.names);
  final List<String> ids;
  final List<String> names;

  bool get isEmpty => ids.isEmpty && names.isEmpty;

  bool nameMatches(String name) =>
      name.isNotEmpty && names.any((n) => n.isNotEmpty && (name == n || name.contains(n) || n.contains(name)));

  factory VendorScopeKeys.of(Json user, List<Json> vendors) {
    final ids = <String>[];
    final names = <String>[];
    void addName(dynamic v) {
      if (jsTruthy(v)) names.add(jsString(v).toLowerCase().trim());
    }

    void addId(dynamic v) {
      if (jsTruthy(v)) ids.add(jsString(v));
    }

    final email = jsString(user['email']).toLowerCase();
    final fullName = jsString(user['fullName']).toLowerCase();
    final own = vendors.where((e) {
      if (jsTruthy(e['userId']) &&
          (jsString(e['userId']) == jsString(user['_id']) || jsString(e['userId']) == jsString(user['id']))) {
        return true;
      }
      if (jsTruthy(e['email']) && email.isNotEmpty && jsString(e['email']).toLowerCase() == email) return true;
      return jsTruthy(e['companyName']) && fullName.isNotEmpty && jsString(e['companyName']).toLowerCase() == fullName;
    }).firstOrNull;
    if (own != null) {
      addId(own['_id']);
      addId(own['id']);
      addName(own['companyName']);
      addName(own['vendorName']);
      addName(own['contactPerson']);
    }
    addName(user['fullName']);
    addName(user['name']);
    addId(user['vendorId']);
    final assigned = user['assignedVendors'];
    if (assigned is List) {
      for (final a in assigned) {
        if (a is Map) {
          final m = asJson(a);
          addId(m['_id']);
          addId(m['id']);
          addName(m['companyName']);
          addName(m['name']);
        } else if (a is String) {
          ids.add(a);
        }
      }
    }
    final me = jsString(firstTruthy(user, const ['_id', 'id']));
    if (me.isNotEmpty) {
      for (final e in vendors) {
        final users = e['assignedUsers'];
        final mine = (jsTruthy(e['assignedToUser']) && jsString(e['assignedToUser']) == me) ||
            (users is List &&
                users.any((u) => jsString(u is Map ? firstTruthy(asJson(u), const ['_id', 'id']) ?? u : u) == me));
        if (mine) {
          addId(e['_id']);
          addId(e['id']);
          addName(e['companyName']);
          addName(e['contactPerson']);
        }
      }
    }
    return VendorScopeKeys(ids, names);
  }

  bool _quoteMatches(Json q) =>
      q['isSelected'] == true &&
      (ids.contains(jsString(q['vendorId'])) ||
          (q['vendorName'] != null && names.contains(jsString(q['vendorName']).toLowerCase().trim())));

  /// Orders filter of the web (`Ct`).
  bool orderVisible(Json e) {
    final id = orStr(e, const [
      'deliveryVendorId',
      'dispatchDetails.vendorId',
      'assignedVendorId',
      'assignedVendor',
      'vendorId',
    ]).trim();
    final name = orStr(e, const [
      'deliveryVendor',
      'dispatchDetails.vendorName',
      'assignedVendorName',
      'vendorName',
      'vendor',
    ]).toLowerCase().trim();
    if (id.isNotEmpty && ids.contains(id)) return true;
    if (nameMatches(name)) return true;
    if (e['vendorQuotations'] is List && asJsonList(e['vendorQuotations']).any(_quoteMatches)) return true;
    if (e['items'] is List &&
        asJsonList(e['items']).any(
          (i) =>
              (jsTruthy(i['vendorId']) && ids.contains(jsString(i['vendorId']))) ||
              (jsTruthy(i['vendorName']) && names.contains(jsString(i['vendorName']).toLowerCase().trim())),
        )) {
      return true;
    }
    return isEmpty;
  }

  /// Dispatch records filter of the web (`Tt`).
  bool dispatchVisible(Json e) {
    final id = orStr(e, const ['vendorId', 'deliveryVendorId']).trim();
    final name = orStr(e, const ['vendorName', 'deliveryVendor']).toLowerCase().trim();
    if (id.isNotEmpty && ids.contains(id)) return true;
    if (nameMatches(name)) return true;
    if (e['vendorQuotations'] is List && asJsonList(e['vendorQuotations']).any(_quoteMatches)) return true;
    return isEmpty;
  }
}

/// Orders the viewer may see on the Dispatch Manager.
List<Json> scopeDispatchOrders(List<Json> orders, DispatchViewer viewer, List<Json> vendors) {
  if (viewer.seesAll) return orders;
  final keys = VendorScopeKeys.of(viewer.user, vendors);
  return orders.where(keys.orderVisible).toList();
}

/// Dispatch records the viewer may see on the Dispatch Manager.
List<Json> scopeDispatchRecords(List<Json> records, DispatchViewer viewer, List<Json> vendors) {
  if (viewer.seesAll) return records;
  final keys = VendorScopeKeys.of(viewer.user, vendors);
  return records.where(keys.dispatchVisible).toList();
}

// ─── Lists, search and status rules ──────────────────────────────────────────

/// Orders waiting in the dispatch queue (web `Et`).
bool isPendingDispatch(Json o) {
  final s = jsString(o['status']).toLowerCase();
  return s == 'move to dispatch' || s == 'moved to dispatch' || s == 'moved to dispatch queue';
}

String _statusKey(Json d) => jsString(d['status']).toLowerCase().trim();

bool isDeliveredRecord(Json d) {
  final s = _statusKey(d);
  return s == 'delivered' || s == 'delivery';
}

/// The order number shown for an order row (`orderNumber||soNumber||orderNo`).
String orderNumberOf(Json o) => orStr(o, const ['orderNumber', 'soNumber', 'orderNo']);

bool _has(dynamic v, String q) => v is String && v.toLowerCase().contains(q);

/// Pending tab search (web `Jt`): order number, customer, customer name,
/// product, delivery location.
bool pendingMatches(Json o, String query) {
  final q = query.toLowerCase().trim();
  if (q.isEmpty) return true;
  return orderNumberOf(o).toLowerCase().contains(q) ||
      _has(o['customer'], q) ||
      _has(o['customerName'], q) ||
      _has(o['product'], q) ||
      _has(o['deliveryLocation'], q);
}

/// Dispatched / delivered tab search (web `Gt`).
bool recordMatches(Json d, String query) {
  final q = query.toLowerCase().trim();
  if (q.isEmpty) return true;
  return const [
    'customer',
    'material',
    'orderNumber',
    'vehicle',
    'vehicleNumber',
    'vendorName',
    'deliveryVendor',
    'location',
    'status',
  ].any((k) => _has(d[k], q));
}

/// Dispatch Manager KPI counts (web `en`), from the unsearched scoped lists.
class DispatchCounts {
  DispatchCounts(List<Json> pendingOrders, List<Json> records)
    : pending = pendingOrders.length,
      dispatched = records.where((d) => !isDeliveredRecord(d)).length,
      outForDelivery = records.where((d) => _statusKey(d) == 'out for delivery').length,
      delivered = records.where(isDeliveredRecord).length,
      total = records.length;

  final int pending;
  final int dispatched;
  final int outForDelivery;
  final int delivered;
  final int total;
}

/// Row-menu flags of a dispatch record (web `Zt` actions column).
class RecordActions {
  RecordActions(Json d, {required this.canUpdate, required this.canDelete})
    : _s = jsString(firstTruthy(d, const ['status']) ?? 'Dispatched').toLowerCase().trim();

  final String _s;
  final bool canUpdate;
  final bool canDelete;

  bool get delivered => _s == 'delivered' || _s == 'delivery';
  bool get outForDelivery => canUpdate && (_s == 'dispatched' || _s == 'in transit');
  bool get markDelivered => canUpdate && _s == 'out for delivery';
  bool get edit => !delivered && canUpdate;
  bool get delete => canDelete;
  bool get viewOnly => !canUpdate && !canDelete;

  /// Options of the inline status select (the record is not delivered).
  List<String> get statusOptions => _s == 'dispatched' || _s == 'in transit'
      ? const ['Dispatched', 'Out for Delivery']
      : _s == 'out for delivery'
      ? const ['Out for Delivery', 'Delivered']
      : const ['Dispatched', 'Out for Delivery'];
}

/// What a status change on a dispatch record does (web `Ut`).
enum DispatchMove { sealed, notYetDispatched, openDispatchForm, uploadProof, update }

DispatchMove dispatchMoveFor(Json record, String target) {
  final cur = _statusKey(record);
  final t = target.toLowerCase().trim();
  if (cur == 'delivered' || cur == 'delivery') return DispatchMove.sealed;
  if (t == 'out for delivery' && cur != 'dispatched') return DispatchMove.notYetDispatched;
  if (target == 'Dispatched') return DispatchMove.openDispatchForm;
  if (t == 'delivered' || t == 'delivery') return DispatchMove.uploadProof;
  return DispatchMove.update;
}

/// The order behind a dispatch record, merged for the details view (web `wt`).
Json orderForDetails(Json row, List<Json> orders) {
  final key = jsString(firstTruthy(row, const ['orderId', '_id', 'id'])).trim();
  Json? order = key.isEmpty
      ? null
      : orders.where((o) => jsString(firstTruthy(o, const ['_id', 'id'])).trim() == key).firstOrNull;
  final numbers = [
    row['orderNumber'],
    row['soNumber'],
    row['orderNo'],
  ].where(jsTruthy).map((v) => jsString(v).trim().toLowerCase()).toList();
  order ??= orders
      .where(
        (o) => [
          o['orderNumber'],
          o['soNumber'],
          o['orderNo'],
        ].where(jsTruthy).any((v) => numbers.contains(jsString(v).trim().toLowerCase())),
      )
      .firstOrNull;
  if (order == null) return row;
  return {
    ...order,
    ...row,
    for (final k in const [
      'items',
      'products',
      'subtotal',
      'totalGst',
      'sellingPrice',
      'totalAmount',
      'paidAmount',
      'balanceAmount',
      'paymentStatus',
      'paymentMode',
      'payments',
    ])
      k: order[k],
  };
}

// ─── Vendors, negotiation list and quotations (Ft / zt / Pt) ─────────────────

/// web G2 + the extra pending_approval / rejected filter of the dispatch form.
bool isSelectableVendor(Json v) {
  final s = (jsTruthy(v['status']) ? jsString(v['status']) : 'active').toLowerCase().trim();
  return !const ['inactive', 'blocked', 'declined', 'pending', 'pending_approval', 'rejected'].contains(s);
}

/// `companyName || name`.
String vendorDisplayName(Json v) => orStr(v, const ['companyName', 'name']);

/// Vendor select label: Dispatch Manager "Name (district||city||Vendor)",
/// Orders page "Name (city||primaryCategory||Vendor)".
String vendorOptionLabel(Json v, {bool ordersPage = false}) {
  final where = orStr(v, ordersPage ? const ['city', 'primaryCategory'] : const ['district', 'city']);
  return '${vendorDisplayName(v)} (${where.isEmpty ? 'Vendor' : where})';
}

/// The vendor whose `companyName || name` equals [name] (case-insensitive).
Json? vendorByName(List<Json> vendors, String name) {
  final n = name.toLowerCase();
  if (n.isEmpty) return null;
  return vendors.where((v) => vendorDisplayName(v).toLowerCase() == n).firstOrNull;
}

/// Pickup address filled from the chosen vendor. Dispatch Manager (Pt):
/// address, district||city, state, pincode||zipCode. Orders page (dt):
/// address, city||district, pincode.
String vendorPickupAddress(Json v, {bool ordersPage = false}) => (ordersPage
        ? [
            orStr(v, const ['address']),
            orStr(v, const ['city', 'district']),
            orStr(v, const ['pincode']),
          ]
        : [
            orStr(v, const ['address']),
            orStr(v, const ['district', 'city']),
            orStr(v, const ['state']),
            orStr(v, const ['pincode', 'zipCode']),
          ])
    .where((s) => s.isNotEmpty)
    .join(', ');

/// One vendor row of the rate negotiation (web `vendorNegotiationList`).
class NegotiationRow {
  NegotiationRow({
    required this.vendorId,
    required this.vendorName,
    required this.phone,
    required this.contactPerson,
    required this.district,
    required this.category,
    required this.amount,
    required this.isSelected,
  });

  final String vendorId;
  final String vendorName;
  final String phone;
  final String contactPerson;
  final String district;
  final String category;

  /// Quoted rate; null = not entered yet (the web's '').
  num? amount;
  bool isSelected;
}

/// Builds the negotiation list for [e] (order or dispatch record) — web Ft
/// (Dispatch Manager) / ot (Orders page).
List<NegotiationRow> buildNegotiationRows(
  Json e,
  List<Json> vendors, {
  String formVendor = '',
  bool ordersPage = false,
}) {
  final quotes = quotationsOf(e);
  final byKey = <String, Json>{};
  for (final q in quotes) {
    if (jsTruthy(q['vendorId'])) byKey[jsString(q['vendorId'])] = q;
    if (jsTruthy(q['vendorName'])) byKey[jsString(q['vendorName']).toLowerCase().trim()] = q;
  }
  var assigned = orStr(e, ordersPage ? const ['deliveryVendor', 'vendorName'] : const ['vendorName', 'deliveryVendor']);
  if (assigned.isEmpty) assigned = formVendor;
  final charge = initialDeliveryCharge(e);
  return [
    for (final v in vendors.where(isSelectableVendor))
      () {
        final id = orStr(v, const ['_id', 'id']);
        final name = vendorDisplayName(v).isEmpty ? 'Vendor' : vendorDisplayName(v);
        final q = byKey[id] ?? byKey[name.toLowerCase().trim()];
        final selected =
            q?['isSelected'] == true || (assigned.isNotEmpty && assigned.toLowerCase() == name.toLowerCase());
        final raw = q?['amount'];
        final quoted = raw == null || raw == '' ? null : jsNumber(raw);
        final num? amount = quoted != null && quoted > 0
            ? cleanNum(quoted)
            : (selected && charge > 0 ? charge : (quoted == null ? null : (quoted.isNaN ? null : cleanNum(quoted))));
        final phone = orStr(v, const ['phone', 'mobile']);
        return NegotiationRow(
          vendorId: id,
          vendorName: name,
          phone: phone.isEmpty ? '—' : phone,
          contactPerson: orStr(v, const ['contactPerson']),
          district: orStr(v, const ['district', 'city']),
          category: orStr(v, const ['primaryCategory']),
          amount: amount,
          isSelected: selected,
        );
      }(),
  ];
}

/// Vendor rows matching the negotiation search (name, phone, district, category).
bool negotiationMatches(NegotiationRow r, String query) {
  if (query.isEmpty) return true;
  final t = query.toLowerCase();
  return r.vendorName.toLowerCase().contains(t) ||
      (r.phone.isNotEmpty && r.phone.contains(t)) ||
      (r.district.isNotEmpty && r.district.toLowerCase().contains(t)) ||
      (r.category.isNotEmpty && r.category.toLowerCase().contains(t));
}

/// Quotations saved with the dispatch after "Assign" (web zt): every vendor
/// with a rate, the chosen one marked, plus the chosen one if it had none.
List<Json> quotationsFromRows(List<NegotiationRow> rows, NegotiationRow chosen, {DateTime? at}) {
  final when = (at ?? DateTime.now()).toUtc().toIso8601String();
  final out = [
    for (final r in rows.where((r) => r.amount != null))
      {
        'vendorId': r.vendorId,
        'vendorName': r.vendorName,
        'phone': r.phone,
        'amount': r.amount,
        'isSelected': r.vendorId == chosen.vendorId,
        'quotedAt': when,
      },
  ];
  if (!out.any((q) => q['vendorId'] == chosen.vendorId)) {
    out.add({
      'vendorId': chosen.vendorId,
      'vendorName': chosen.vendorName,
      'phone': chosen.phone,
      'amount': chosen.amount ?? 0,
      'isSelected': true,
      'quotedAt': when,
    });
  }
  return out;
}
