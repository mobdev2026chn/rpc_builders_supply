import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';

// Pure logic of the live web "Create Customer RFQ" page (bundle component
// n4 and its helpers e4 / t4 / PQe / NQe / Jt / U / qt / Ut). Items are a flat
// list grouped into carts by cartId; the vendor and the purchase rate belong
// to the cart, exactly like the web form.

/// t4(X2): the form opens with two carts of one product each.
const rfqFormDefaultCarts = 2;

/// jQe — "Inquiry channel" options.
const rfqSources = <String, String>{
  'direct lead': 'Direct Inquiry',
  'phone call': 'Phone Inquiry',
  'walk-in': 'Walk-In / Site Visit',
  'executive lead': 'Executive / Field Sales',
  'staff lead': 'Staff / Office Lead',
  'whatsapp': 'WhatsApp',
  'referral': 'Referral',
  'website': 'Website Inquiry',
};

const rfqCustomerCategories = ['Retail Buyer', 'Contractor', 'Builder', 'Company', 'Regular Buyer', 'Wholesale Buyer'];

const rfqPaymentTerms = <String, String>{
  'Pending': 'Payment Pending',
  'Partial': 'Partial Advance',
  'Paid': 'Fully Paid',
};

/// MQe — used when GET /rfqs/masters/uom returns nothing.
const rfqDefaultUnits = ['Units', 'Bags', 'Tons', 'Loads', 'Trucks', 'CFT', 'Sq.ft', 'Pieces', 'Kg', 'Meters', 'Boxes'];

/// Used when GET /rfqs/masters/gst-rates returns nothing.
const rfqDefaultGstRates = <Json>[
  {'rate': 0, 'label': '0% (Exempt)', 'isDefault': true},
  {'rate': 5, 'label': '5% GST', 'isDefault': true},
  {'rate': 12, 'label': '12% GST', 'isDefault': true},
  {'rate': 18, 'label': '18% GST (Standard)', 'isDefault': true},
  {'rate': 28, 'label': '28% GST', 'isDefault': true},
];

/// DQe — vendor statuses that can't be picked on an RFQ.
const rfqBlockedVendorStatuses = ['inactive', 'blocked', 'declined', 'pending', 'pending_approval', 'rejected'];

num rfqRound2(num v) => (v * 100).round() / 100;

/// m1 — `₹${Number(e||0).toLocaleString('en-IN')}`, '—' when empty.
String rfqMoney(num? v) => v == null ? '—' : '₹${Fmt.number(v)}';

bool _truthy(dynamic v) => v != null && v != false && v != '' && v != 0;

/// JS `String(v)`.
String _s(dynamic v) {
  if (v == null) return '';
  if (v is Map) return '[object Object]';
  if (v is List) return v.map(_s).join(',');
  if (v is double && v.isFinite && v == v.truncateToDouble()) return '${v.toInt()}';
  return '$v';
}

// ─── Items and carts ──────────────────────────────────────────────────────────

int _cartSeq = 0;
int _itemSeq = 0;

/// $2 — a new cart id.
String rfqNewCartId() => 'cart-${DateTime.now().millisecondsSinceEpoch}-${++_cartSeq}';

/// One product / material line (web e4). The vendor fields and the purchase
/// rate are copied onto every item of the cart.
class RfqFormItem {
  RfqFormItem({String? cartId})
    : id = 'item-${DateTime.now().millisecondsSinceEpoch}-${++_itemSeq}',
      cartId = cartId ?? rfqNewCartId();

  final String id;
  String cartId;
  String productId = '';
  String name = '';
  String category = '';

  /// Null while the quantity field is empty.
  num? quantity = 1;
  String unit = 'Units';
  num? price;
  num gstPercent = 18;
  num gstAmount = 0;
  num itemTotal = 0;
  num? negotiatedPrice;
  String specs = '';
  String vendorId = '';
  String vendorName = '';
  String vendorPhone = '';
  String vendorEmail = '';
  String vendorAddress = '';
  String vendorType = '';
  String vendorNotes = '';
  String vendorMode = 'registered';
  String vendorFilterMode = 'matched';
  List<Json> vendorQuotations = [];

  /// The cart's "Account Company" (copied onto every item of the cart).
  String accountCompanyId = '';
  String accountCompanyName = '';

  num get _q => quantity ?? 0;
  num get _p => price ?? 0;

  /// Line strip: "Taxable Base", "GST (x%)", "Item Total".
  num get taxableBase => _q * _p;
  num get lineGst => rfqRound2(taxableBase * gstPercent / 100);
  num get lineTotal => rfqRound2(taxableBase + lineGst);
}

/// Returns true once any order has been created from this RFQ (`CustomerRFQ.jsx` `isMovedToOrder`).
bool rfqIsMovedToOrder(Json raw) {
  final status = str(raw, const ['status'], 'Pending').toLowerCase();
  if (status == 'accepted' || status == 'partially converted') return true;
  if (str(raw, const ['orderId']).isNotEmpty) return true;
  if (asJsonList(raw['orderIds']).isNotEmpty) return true;
  return asJsonList(raw['items']).any((it) => it['movedToOrder'] == true);
}

/// Hydrates [RfqFormItem] rows from an existing RFQ document (`CreateCustomerRFQ.jsx` edit mode).
List<RfqFormItem> rfqFormItemsFromExisting(Json rfq) {
  final rawItems = asJsonList(rfq['items']);
  if (rawItems.isEmpty) return rfqInitialItems();
  final cartKeys = <String, String>{};
  final items = <RfqFormItem>[];
  for (var i = 0; i < rawItems.length; i++) {
    final e = rawItems[i];
    final groupKey = str(e, const ['cartId']).isNotEmpty
        ? str(e, const ['cartId'])
        : (e['cartIndex'] != null
              ? 'idx-${e['cartIndex']}'
              : (e['cartNumber'] != null ? 'num-${e['cartNumber']}' : 'cart-1'));
    final cartId = cartKeys.putIfAbsent(groupKey, rfqNewCartId);
    final item = RfqFormItem(cartId: cartId);
    final prodObj = e['productId'] is Map ? asJson(e['productId']) : const <String, dynamic>{};
    item.productId = prodObj.isNotEmpty ? str(prodObj, const ['_id', 'id']) : str(e, const ['productId']);
    item.name = str(e, const ['name'], str(prodObj, const ['name']));
    item.category = str(e, const ['category'], str(prodObj, const ['category']));
    item.quantity = numOrNull(e, const ['quantity']) ?? 1;
    item.unit = str(e, const ['unit'], 'Units');
    item.price = numOrNull(e, const ['price']);
    item.gstPercent = numOrNull(e, const ['gstPercent']) ?? 18;
    final neg = numOrNull(e, const ['negotiatedPrice', 'negotiatedRate']);
    item.negotiatedPrice = neg != null && neg > 0 ? neg : null;
    item.specs = str(e, const ['specs', 'specsSummary']);
    final vendorObj = e['vendor'] is Map ? asJson(e['vendor']) : const <String, dynamic>{};
    item.vendorId = str(e, const ['vendorId'], str(vendorObj, const ['_id', 'id']));
    item.vendorName = str(e, const ['vendorName'], str(vendorObj, const ['companyName', 'name']));
    item.vendorPhone = str(e, const ['vendorPhone'], str(vendorObj, const ['phone', 'mobile']));
    item.vendorEmail = str(e, const ['vendorEmail'], str(vendorObj, const ['email']));
    item.vendorAddress = str(e, const ['vendorAddress'], str(vendorObj, const ['address', 'location']));
    item.vendorType = str(e, const ['vendorType'], str(vendorObj, const ['vendorType']));
    item.vendorNotes = str(e, const ['vendorNotes']);
    final acctObj = e['accountCompanyId'] is Map ? asJson(e['accountCompanyId']) : const <String, dynamic>{};
    item.accountCompanyId = acctObj.isNotEmpty
        ? str(acctObj, const ['_id', 'id'])
        : str(e, const ['accountCompanyId']);
    item.accountCompanyName = str(e, const ['accountCompanyName'], str(acctObj, const ['companyName', 'name']));
    item.vendorQuotations = asJsonList(e['vendorQuotations']);
    rfqRecalc(item);
    items.add(item);
  }
  return items;
}

/// t4 — the opening items: [count] carts with one blank product each.
List<RfqFormItem> rfqInitialItems([int count = rfqFormDefaultCarts]) => [for (var i = 0; i < count; i++) RfqFormItem()];

/// Jt tail — recompute the stored GST amount and item total.
void rfqRecalc(RfqFormItem a) {
  final l = rfqRound2(a._q * a._p);
  a.gstAmount = rfqRound2(l * a.gstPercent / 100);
  a.itemTotal = rfqRound2(l + a.gstAmount);
}

class RfqFormCart {
  RfqFormCart(this.cartId, this.cartIndex);
  final String cartId;
  final int cartIndex;

  /// Indexes of this cart's items in the flat list (web `_flatIdx`).
  final List<int> flat = [];
  final List<RfqFormItem> items = [];
  num totalWithGst = 0;

  RfqFormItem get first => items.first;
}

/// Lt — items grouped into carts in first-appearance order.
List<RfqFormCart> rfqCarts(List<RfqFormItem> items) {
  final carts = <RfqFormCart>[];
  final byId = <String, RfqFormCart>{};
  for (var i = 0; i < items.length; i++) {
    final n = items[i];
    final cart = byId.putIfAbsent(n.cartId, () {
      final c = RfqFormCart(n.cartId, carts.length);
      carts.add(c);
      return c;
    });
    final o = rfqRound2(n._q * n._p);
    final c = rfqRound2(o * n.gstPercent / 100);
    final l = rfqRound2(o + c);
    cart.items.add(n);
    cart.flat.add(i);
    cart.totalWithGst = rfqRound2(cart.totalWithGst + l);
  }
  return carts;
}

/// Rt — "Add another cart".
void rfqAddCart(List<RfqFormItem> items) => items.add(RfqFormItem());

/// zt — "Add product to Cart #n": a new item inserted after the cart's last
/// item, carrying the cart's vendor, filter mode, purchase rate and account
/// company.
RfqFormItem rfqAddProductToCart(List<RfqFormItem> items, String cartId) {
  final r = RfqFormItem(cartId: cartId);
  final n = items.where((t) => t.cartId == cartId).firstOrNull;
  if (n != null) {
    r
      ..vendorId = n.vendorId
      ..vendorName = n.vendorName
      ..vendorPhone = n.vendorPhone
      ..vendorEmail = n.vendorEmail
      ..vendorAddress = n.vendorAddress
      ..vendorType = n.vendorType
      ..vendorNotes = n.vendorNotes
      ..vendorMode = n.vendorMode.isEmpty ? 'registered' : n.vendorMode
      ..vendorFilterMode = n.vendorFilterMode.isEmpty ? 'matched' : n.vendorFilterMode
      ..negotiatedPrice = n.negotiatedPrice
      ..accountCompanyId = n.accountCompanyId
      ..accountCompanyName = n.accountCompanyName;
  }
  final last = items.lastIndexWhere((t) => t.cartId == cartId);
  if (last == -1) {
    items.add(r);
  } else {
    items.insert(last + 1, r);
  }
  return r;
}

/// Wt — returns the web warning when the cart can't be removed.
String? rfqRemoveCart(List<RfqFormItem> items, String cartId) {
  if (rfqCarts(items).length <= 1) return 'An RFQ requires at least one cart.';
  items.removeWhere((t) => t.cartId == cartId);
  return null;
}

/// Kt — returns the web warning when the item can't be removed.
String? rfqRemoveItem(List<RfqFormItem> items, int index) {
  if (items.length <= 1) return 'An RFQ requires at least one product / material line item.';
  items.removeAt(index);
  return null;
}

/// Bt(cartId, 'vendorFilterMode', mode).
void rfqSetCartFilter(List<RfqFormItem> items, String cartId, String mode) {
  for (final t in items.where((t) => t.cartId == cartId)) {
    t.vendorFilterMode = mode;
  }
}

/// Bt(cartId, 'negotiatedPrice', value) — the cart's "Delivery Charge ₹".
void rfqSetCartPurchaseRate(List<RfqFormItem> items, String cartId, num? value) {
  for (final t in items.where((t) => t.cartId == cartId)) {
    t.negotiatedPrice = value;
  }
}

/// Validates that no cart's delivery charge exceeds its Item Total (incl. GST).
String? rfqCartDeliveryChargeError(List<RfqFormItem> items) {
  for (final g in rfqCarts(items)) {
    final deliveryCharge = g.items.fold<num>(0, (mx, ci) {
      final v = ci.negotiatedPrice ?? 0;
      return v > mx ? v : mx;
    });
    if (deliveryCharge > g.totalWithGst) {
      return 'Delivery Charge (${rfqMoney(deliveryCharge)}) cannot be greater than '
          'Cart #${g.cartIndex + 1} Item Total (${rfqMoney(g.totalWithGst)}).';
    }
  }
  return null;
}

/// QT — the cart's "Account Company" on every item of the cart (null clears).
void rfqSetCartAccountCompany(List<RfqFormItem> items, String cartId, Json? company) {
  for (final t in items.where((t) => t.cartId == cartId)) {
    t.accountCompanyId = company == null ? '' : rfqAccountCompanyId(company);
    t.accountCompanyName = company == null ? '' : rfqAccountCompanyLabel(company);
  }
}

/// An account company's option label: `companyName || name || 'Company'`.
String rfqAccountCompanyLabel(Json c) => str(c, const ['companyName', 'name'], 'Company');

/// An account company's option value: `String(_id || id)`.
String rfqAccountCompanyId(Json c) => str(c, const ['_id', 'id']);

/// Every cart needs an Account Company, then a Registered Vendor (checked on
/// each cart's first item, in cart order). The web runs this on submit and,
/// as live behaviour, before adding or deleting a unit or GST rate master.
String? rfqCartsError(List<RfqFormItem> items) {
  final carts = rfqCarts(items);
  final noCompany = carts.where((c) => c.first.accountCompanyId.isEmpty).firstOrNull;
  if (noCompany != null) return 'Please select an Account Company for Cart #${noCompany.cartIndex + 1}.';
  final noVendor = carts.where((c) => c.first.vendorId.isEmpty).firstOrNull;
  if (noVendor != null) return 'Please select a Registered Vendor for Cart #${noVendor.cartIndex + 1}.';
  return rfqCartDeliveryChargeError(items);
}

// ─── Vendors ──────────────────────────────────────────────────────────────────

String rfqVendorId(Json v) => str(v, const ['_id', 'id']);
String rfqVendorName(Json v) => str(v, const ['companyName', 'vendorName']);
String rfqVendorPhone(Json v) => str(v, const ['phone', 'mobileNumber']);
String rfqVendorTypeOf(Json v) => str(v, const ['vendorType', 'category'], 'Distributor');
String rfqVendorAddress(Json v) {
  final address = str(v, const ['address']);
  if (address.isNotEmpty) return address;
  final city = str(v, const ['city']);
  return city.isEmpty ? '' : '$city, ${str(v, const ['district'])}';
}

/// G2 — the vendor can be put on an RFQ.
bool rfqVendorSelectable(Json v) {
  final status = str(v, const ['status'], 'active').toLowerCase().trim();
  return !rfqBlockedVendorStatuses.contains(status);
}

/// ct — all selectable vendors plus the pincode-served ones not already listed.
List<Json> rfqMergeVendors(List<Json> all, Map<String, Json> pinVendors) {
  final ids = all.map(rfqVendorId).toSet();
  final extra = pinVendors.values.where((v) => !ids.contains(rfqVendorId(v))).toList();
  return extra.isEmpty ? all : [...all, ...extra];
}

/// PQe — the vendor serves [location] (district / city / taluk / stock points / addresses).
bool rfqVendorServesLocation(Json e, String location) {
  final n = location.toLowerCase().trim();
  if (n.isEmpty) return false;
  bool r(dynamic v) {
    if (!_truthy(v)) return false;
    final t = _s(v).toLowerCase().trim();
    return t == n || t.contains(n) || n.contains(t);
  }

  bool any(String key, List<String> fields) => asJsonList(e[key]).any((x) => fields.any((f) => r(x[f])));

  return r(e['district']) ||
      r(e['city']) ||
      r(e['location']) ||
      r(e['taluk']) ||
      r(e['address']) ||
      r(e['stockPointDistrict']) ||
      r(e['stockPointLocation']) ||
      any('stockPoints', const ['district', 'city', 'location', 'taluk']) ||
      any('addresses', const ['district', 'city', 'location', 'taluk']) ||
      any('branchAddresses', const ['district', 'city', 'taluk']);
}

/// NQe — the vendor supplies a product with this category / name.
bool rfqVendorMatchesProduct(Json e, String category, String name) {
  final r = category.trim().toLowerCase();
  final i = name.trim().toLowerCase();
  if (r.isEmpty && i.isEmpty) return true;
  bool a(dynamic v) {
    if (!_truthy(v)) return false;
    final t = _s(v).trim().toLowerCase();
    if (t.isEmpty) return false;
    final n = r.replaceFirst(RegExp(r's$'), '');
    final aa = t.replaceFirst(RegExp(r's$'), '');
    return (n.isNotEmpty && (aa.contains(n) || n.contains(aa))) || (i.isNotEmpty && (t.contains(i) || i.contains(t)));
  }

  List<dynamic> list(dynamic v) => v is List ? v : const [];
  if (a(e['productCategory']) ||
      a(e['primaryCategory']) ||
      a(e['vendorCategory']) ||
      a(e['vendorType']) ||
      a(e['companyName']) ||
      a(e['vendorName'])) {
    return true;
  }
  for (final t in asJsonList(e['supplyDetails'])) {
    if (a(t['category']) || a(t['productName']) || list(t['productNames']).any(a) || list(t['subcategories']).any(a)) {
      return true;
    }
  }
  for (final t in asJsonList(e['productMappings'])) {
    if (a(t['category']) || a(t['productName']) || a(t['subCategory'])) return true;
  }
  return list(e['productNames']).any(a);
}

/// Everything the "Vendor for this cart" block shows for one cart.
class RfqFormCartVendors {
  RfqFormCartVendors._({
    required this.cart,
    required this.all,
    required this.label,
    required this.mode,
    required this.matched,
    required this.byLocation,
    required this.byProduct,
    required this.filtered,
    required this.shown,
    required this.showNotice,
    required this.inLocation,
    required this.productMatch,
    required this.pinVendors,
  });

  final RfqFormCart cart;

  /// s — every selectable vendor (ct).
  final List<Json> all;

  /// m — `Pincode 600001` when the pincode is valid, else the district.
  final String label;

  /// E — the cart's filter mode.
  final String mode;

  /// b / x / w — location & product, location only, product only matches.
  final List<Json> matched;
  final List<Json> byLocation;
  final List<Json> byProduct;

  /// k — the list of the chosen Vendor Match mode, in API order (the
  /// calling sheet lists it unsorted).
  final List<Json> filtered;

  /// O — the filtered list (D) sorted: both matches, then location, then name.
  final List<Json> shown;
  final bool showNotice;

  /// h — served location (pincode service area, else the district).
  final bool Function(Json) inLocation;

  /// _ — supplies a product of this cart.
  final bool Function(Json) productMatch;

  /// st — vendors returned for the pincode (with deliveredToPincode).
  final Map<String, Json> pinVendors;

  bool isMatched(Json v) => inLocation(v) && productMatch(v);

  /// Shown when the selected vendor is no longer in the vendor list.
  bool get vendorUnavailable {
    final id = cart.first.vendorId;
    return id.isNotEmpty && !all.any((v) => rfqVendorId(v) == id);
  }

  String get placeholder => switch (mode) {
    'matched' => 'Select matching vendor for ${label.isEmpty ? 'location' : label}',
    'location' => 'Select $label vendor',
    'product' => 'Select product matching vendor',
    _ => 'Search registered vendors',
  };

  /// The web option label (also what its search filters on):
  /// `<icon> <companyName || vendorName || 'Vendor'> - <district || city>`,
  /// the icon 🎯 location + product, 📍 location, 📦 product, 🏪 neither.
  String optionLabel(Json v) {
    final icon = isMatched(v)
        ? '🎯'
        : inLocation(v)
        ? '📍'
        : productMatch(v)
        ? '📦'
        : '🏪';
    final name = str(v, const ['companyName', 'vendorName'], 'Vendor');
    final place = str(v, const ['district', 'city']);
    return place.isEmpty ? '$icon $name' : '$icon $name - $place';
  }
}

/// The per-cart vendor computation of the web form.
RfqFormCartVendors rfqCartVendors({
  required RfqFormCart cart,
  required List<Json> vendors,
  required Map<String, Json> pinVendors,
  required String pincode,
  required String location,
}) {
  final u = RegExp(r'^\d{6}$').hasMatch(pincode);
  final c = location.trim();
  final m = u ? 'Pincode $pincode' : c;
  bool h(Json e) => u ? pinVendors.containsKey(rfqVendorId(e)) : rfqVendorServesLocation(e, c);
  bool p(Json e) => cart.items.any((t) => rfqVendorMatchesProduct(e, t.category, t.name));
  bool v(Json e) => h(e) && p(e);
  final b = vendors.where(v).toList();
  final x = m.isNotEmpty ? vendors.where(h).toList() : <Json>[];
  final s = cart.items.any((e) => e.category.isNotEmpty || e.name.isNotEmpty);
  final w = s ? vendors.where(p).toList() : <Json>[];
  final t = b.isNotEmpty
      ? 'matched'
      : x.isNotEmpty
      ? 'location'
      : w.isNotEmpty
      ? 'product'
      : 'all';
  final mode = cart.first.vendorFilterMode.isNotEmpty ? cart.first.vendorFilterMode : t;
  var d = vendors;
  if (mode == 'matched' && b.isNotEmpty) {
    d = b;
  } else if (mode == 'location' && x.isNotEmpty) {
    d = x;
  } else if (mode == 'product' && w.isNotEmpty) {
    d = w;
  }
  final sorted = [...d]
    ..sort((a, z) {
      final n = v(a), r = v(z);
      if (n && !r) return -1;
      if (!n && r) return 1;
      final i = h(a), o = h(z);
      if (i && !o) return -1;
      if (!i && o) return 1;
      return rfqVendorName(a).toLowerCase().compareTo(rfqVendorName(z).toLowerCase());
    });
  return RfqFormCartVendors._(
    cart: cart,
    all: vendors,
    label: m,
    mode: mode,
    matched: b,
    byLocation: x,
    byProduct: w,
    filtered: d,
    shown: sorted,
    showNotice: m.isNotEmpty && s && b.isEmpty,
    inLocation: h,
    productMatch: p,
    pinVendors: pinVendors,
  );
}

/// Vt — pick (or clear) the cart's vendor from the "Select Registered Vendor" list.
void rfqSelectCartVendor(List<RfqFormItem> items, String cartId, Json? n) {
  for (final r in items.where((r) => r.cartId == cartId)) {
    if (n == null) {
      r
        ..vendorId = ''
        ..vendorName = ''
        ..vendorPhone = ''
        ..vendorEmail = ''
        ..vendorAddress = ''
        ..vendorType = ''
        ..vendorMode = 'registered';
    } else {
      r
        ..vendorId = rfqVendorId(n)
        ..vendorName = str(n, const ['companyName', 'vendorName'])
        ..vendorPhone = rfqVendorPhone(n)
        ..vendorEmail = str(n, const ['email'])
        ..vendorAddress = rfqVendorAddress(n)
        ..vendorType = rfqVendorTypeOf(n)
        ..vendorMode = 'registered';
    }
  }
}

Json _quote(Json t, String id, String name, String phone, num rate, String notes, bool selected) => {
  'vendor': str(t, const ['_id', 'id']).isEmpty ? null : str(t, const ['_id', 'id']),
  'vendorId': id,
  'vendorName': name,
  'phone': phone,
  'rate': rate,
  'amount': rate,
  'notes': notes,
  'isSelected': selected,
  'quotedAt': DateTime.now().toUtc().toIso8601String(),
};

/// `Number(q.rate || q.amount)`.
num _quoteRate(Json q) {
  final rate = numOrNull(q, const ['rate']) ?? 0;
  return rate != 0 ? rate : numOr(q, const ['amount']);
}

/// U — "Choose This" in the calling sheet: the vendor goes on every item of
/// the cart; the first item takes the purchase rate and the quotations.
/// Returns the toast text.
String rfqAssignCartVendor(List<RfqFormItem> items, String cartId, Json t, num? n) {
  final r = rfqVendorId(t);
  final i = rfqVendorName(t);
  final a = rfqVendorPhone(t);
  final o = str(t, const ['email']);
  final s = rfqVendorAddress(t);
  final c = rfqVendorTypeOf(t);
  var first = true;
  for (final d in items.where((l) => l.cartId == cartId)) {
    d
      ..vendorId = r
      ..vendorName = i
      ..vendorPhone = a
      ..vendorEmail = o
      ..vendorAddress = s
      ..vendorType = c
      ..vendorMode = 'registered';
    if (!first) continue;
    first = false;
    bool same(Json e) => str(e, const ['vendorId']) == r || str(e, const ['vendorName']) == i;
    final e = [...d.vendorQuotations];
    final existing = e.where(same).firstOrNull;
    final num? rate = n ?? (existing != null ? _quoteRate(existing) : d.negotiatedPrice);
    d.negotiatedPrice = rate ?? 0;
    d.vendorQuotations = [
      for (final q in e) {...q, 'isSelected': same(q)},
    ];
    if (!d.vendorQuotations.any(same)) {
      d.vendorQuotations.add(_quote(t, r, i, a, rate ?? 0, '', true));
    }
  }
  return 'Assigned "$i" to this cart.';
}

/// Ut — "Assign Lowest Rate". Returns (warning, toast).
(String?, String?) rfqAssignLowest(List<RfqFormItem> items, String cartId, List<Json> vendors) {
  final n = items.where((t) => t.cartId == cartId).firstOrNull;
  if (n == null) return (null, null);
  final r = n.vendorQuotations.where((e) => _quoteRate(e) > 0).toList();
  if (r.isEmpty) return ('Please enter at least one vendor rate first to choose the best rate.', null);
  r.sort((e, t) => _quoteRate(e).compareTo(_quoteRate(t)));
  final i = r.first;
  final a =
      vendors.where((e) => rfqVendorId(e) == str(i, const ['vendorId'])).firstOrNull ??
      {
        '_id': str(i, const ['vendorId']),
        'companyName': str(i, const ['vendorName']),
        'vendorName': str(i, const ['vendorName']),
        'phone': str(i, const ['phone']),
      };
  return (null, rfqAssignCartVendor(items, cartId, a, _quoteRate(i)));
}

/// qt — a vendor's "Quoted Rate" / "Calling Remarks" in the calling sheet,
/// stored on the cart's first item ([index]). A null [rate] keeps the old
/// rate and a null [notes] keeps the old notes, like the web.
void rfqUpdateQuote(List<RfqFormItem> items, int index, Json t, {num? rate, String? notes}) {
  final o = items[index];
  final s = [...o.vendorQuotations];
  final c = rfqVendorId(t);
  final l = rfqVendorName(t);
  final u = rfqVendorPhone(t);
  final d = s.indexWhere((e) => str(e, const ['vendorId']) == c || str(e, const ['vendorName']) == l);
  final f = o.vendorId == c;
  if (d >= 0) {
    s[d] = {...s[d], 'rate': ?rate, 'amount': ?rate, 'notes': ?notes, 'isSelected': f};
  } else {
    s.add(_quote(t, c, l, u, rate ?? 0, notes ?? '', f));
  }
  o.vendorQuotations = s;
  if (f && rate != null) o.negotiatedPrice = rate;
}

/// The quote of [v] on the cart's first item.
Json? rfqQuoteOf(RfqFormItem first, Json v) {
  final id = rfqVendorId(v);
  final name = rfqVendorName(v);
  return first.vendorQuotations
      .where((e) => str(e, const ['vendorId']) == id || str(e, const ['vendorName']) == name)
      .firstOrNull;
}

/// j — the lowest positive quote of the cart.
Json? rfqLowestQuote(RfqFormItem first) {
  final quotes = first.vendorQuotations.where((e) => _quoteRate(e) > 0).toList()
    ..sort((a, b) => _quoteRate(a).compareTo(_quoteRate(b)));
  return quotes.firstOrNull;
}

// ─── Products ─────────────────────────────────────────────────────────────────

/// lt — the catalogue product shape the form uses.
class RfqFormProduct {
  RfqFormProduct({
    required this.id,
    required this.name,
    required this.price,
    required this.unit,
    required this.category,
    required this.brand,
    required this.image,
    required this.specs,
  });

  factory RfqFormProduct.fromJson(Json e) {
    final cat = e['category'];
    final category = e.containsKey('category') && (cat == null || cat is Map)
        ? (cat is Map ? str(asJson(cat), const ['name']) : '')
        : str(e, const ['category', 'productCategory']);
    num price = 0;
    for (final k in const ['originalRate', 'price', 'sellingPrice']) {
      if (e[k] == null) continue;
      price = numOr(e, [k]);
      break;
    }
    final images = e['images'];
    final firstImage = images is List && images.isNotEmpty ? images.first : null;
    return RfqFormProduct(
      id: str(e, const ['_id', 'id']),
      name: str(e, const ['productName', 'name', 'title'], 'Product'),
      price: price,
      unit: str(e, const ['unit', 'pricingUnit'], 'Units'),
      category: category,
      brand: str(e, const ['brand']),
      image: str(e, const ['image'], firstImage is Map ? str(asJson(firstImage), const ['url']) : _s(firstImage)),
      specs: str(e, const ['specsSummary'], e['specs'] is String ? e['specs'] as String : ''),
    );
  }

  final String id;
  final String name;
  final num price;
  final String unit;
  final String category;
  final String brand;
  final String image;
  final String specs;

  /// `${name} (${brand}) — ₹price/unit`, the web option label.
  String get label => '$name ${brand.isNotEmpty ? '($brand)' : ''} — ₹${Fmt.number(price)}/$unit';
}

/// Catalogue options for item [index]: a product already used by another item
/// of the same cart is hidden.
List<RfqFormProduct> rfqProductOptions(List<RfqFormProduct> products, List<RfqFormItem> items, int index) {
  final n = items[index];
  return products.where((e) {
    if (n.productId.isNotEmpty && n.productId == e.id) return true;
    for (var r = 0; r < items.length; r++) {
      final x = items[r];
      if (r != index && x.cartId == n.cartId && x.productId.isNotEmpty && x.productId == e.id) return false;
    }
    return true;
  }).toList();
}

/// Jt(i, 'productId', value) — a catalogue product fills the line; clearing
/// the select empties the product id and name.
void rfqApplyProduct(RfqFormItem a, RfqFormProduct? e) {
  if (e != null) {
    a
      ..productId = e.id
      ..name = e.name
      ..category = e.category
      ..price = e.price
      ..unit = e.unit
      ..vendorFilterMode = 'matched';
    if (e.specs.isNotEmpty && a.specs.isEmpty) a.specs = e.specs;
  } else {
    a
      ..productId = ''
      ..name = ''
      ..vendorFilterMode = 'matched';
  }
  rfqRecalc(a);
}

/// Unit deleted from the masters: its lines fall back to "Units".
void rfqDropUnit(List<RfqFormItem> items, String unit) {
  for (final e in items.where((e) => e.unit == unit)) {
    e.unit = 'Units';
  }
}

/// GST rate deleted from the masters: its lines fall back to 18%.
void rfqDropGstRate(List<RfqFormItem> items, num rate) {
  for (final e in items.where((e) => e.gstPercent == rate)) {
    final t = e._q * e._p;
    e
      ..gstPercent = 18
      ..gstAmount = rfqRound2(t * 18 / 100)
      ..itemTotal = rfqRound2(t + e.gstAmount);
  }
}

/// The label of a GST master (`label || "${rate}% GST"`).
String rfqGstLabel(Json e) => str(e, const ['label'], '${Fmt.number(numOr(e, const ['rate']))}% GST');

// ─── Totals, validation and the POST /rfqs body ───────────────────────────────

/// tn — taxable subtotal.
num rfqSubtotal(List<RfqFormItem> items) => items.fold<num>(0, (e, t) => e + t._q * t._p);

/// nn — total GST (the stored per-line amounts).
num rfqTotalGst(List<RfqFormItem> items) => items.fold<num>(0, (e, t) => e + t.gstAmount);

/// an — total quantity, rounded to 3 decimals.
num rfqTotalQuantity(List<RfqFormItem> items) => (items.fold<num>(0, (e, t) => e + t._q) * 1000).round() / 1000;

/// Distinct vendor names on the items ("Assigned Vendors").
List<String> rfqAssignedVendors(List<RfqFormItem> items) => {
  for (final e in items)
    if (e.vendorName.trim().isNotEmpty) e.vendorName.trim(),
}.toList();

/// The submit checks run after the form fields validate.
String? rfqItemsError(List<RfqFormItem> items) {
  if (items.any((e) => e.name.trim().isEmpty)) {
    return 'Please specify a product / material name for each row in the materials list.';
  }
  if (items.any((e) => e.quantity == null || e.quantity! <= 0)) {
    return 'Please enter a valid quantity greater than 0 for all items in the materials list.';
  }
  return rfqCartsError(items);
}

/// `items` of the POST /rfqs body.
List<Json> rfqItemsPayload(List<RfqFormItem> items) {
  final carts = {for (final c in rfqCarts(items)) c.cartId: c.cartIndex};
  return [
    for (var n = 0; n < items.length; n++)
      () {
        final e = items[n];
        final i = carts[e.cartId] ?? n;
        final a = (e.quantity ?? 0) > 0 ? e.quantity! : 1;
        final o = e.price ?? 0;
        final s = e.gstPercent;
        final c = rfqRound2(a * o);
        final l = e.gstAmount != 0 ? e.gstAmount : rfqRound2(c * s / 100);
        final u = e.itemTotal != 0 ? e.itemTotal : rfqRound2(c + l);
        return <String, dynamic>{
          'cartIndex': i,
          'cartNumber': i + 1,
          'productId': e.productId,
          'name': e.name.trim(),
          'price': o,
          'negotiatedPrice': e.negotiatedPrice ?? 0,
          'quantity': a,
          'unit': e.unit.isEmpty ? 'Units' : e.unit,
          'category': e.category.isEmpty ? 'General Material' : e.category,
          'gstPercent': s,
          'gstAmount': l,
          'itemTotal': u,
          'specs': e.specs.trim(),
          if (e.vendorId.length == 24) 'vendor': e.vendorId,
          'vendorId': e.vendorId,
          'vendorName': e.vendorName.trim(),
          'vendorPhone': e.vendorPhone.trim(),
          'vendorEmail': e.vendorEmail.trim(),
          'vendorAddress': e.vendorAddress.trim(),
          'vendorType': e.vendorType.trim(),
          'vendorNotes': e.vendorNotes.trim(),
          'vendorQuotations': e.vendorQuotations,
          if (e.accountCompanyId.length == 24) 'accountCompanyId': e.accountCompanyId,
          'accountCompanyName': e.accountCompanyName.trim(),
        };
      }(),
  ];
}

/// The form values the body reads (web `onFinish` values).
class RfqFormValues {
  const RfqFormValues({
    this.customerName = '',
    this.phone = '',
    this.email = '',
    this.location,
    this.pincode = '',
    this.permanentAddress = '',
    this.exactDeliveryAddress = '',
    this.deliveryPincode = '',
    this.quotationType = 'single',
    this.paymentMode = 'Pending',
    this.source = 'direct lead',
    this.notes = '',
    this.customerType,
    this.company = '',
    this.gst = '',
    this.password = '',
    this.assignedTo = '',
    this.assignedToUser,
  });

  final String customerName;
  final String phone;
  final String email;
  final String? location;
  final String pincode;
  final String permanentAddress;
  final String exactDeliveryAddress;
  final String deliveryPincode;
  final String quotationType;
  final String paymentMode;
  final String source;
  final String notes;
  final String? customerType;
  final String company;
  final String gst;
  final String password;
  final String assignedTo;
  final String? assignedToUser;
}

/// The POST /rfqs body. [record] is the linked customer / lead / company of
/// [intake]; [status] is that intake's "Record status" (existing / new).
Json rfqCreatePayload({
  required RfqFormValues v,
  required List<RfqFormItem> items,
  required String intake,
  required String status,
  Json? record,
}) {
  final n = rfqItemsPayload(items);
  final ge = intake == 'customer' ? record : null;
  final ve = intake == 'lead' ? record : null;
  final be = intake == 'company' ? record : null;
  final existing = status == 'existing';
  final pin = (v.deliveryPincode.isNotEmpty ? v.deliveryPincode : v.pincode).trim();
  final location = (v.location ?? '').isNotEmpty ? v.location! : 'Tamil Nadu';
  final customerType = (v.customerType ?? '').isNotEmpty
      ? v.customerType!
      : (intake == 'company' ? 'Company' : 'Retail Buyer');
  String fromRecord(List<(Json?, String)> keys) {
    for (final (rec, key) in keys) {
      if (rec == null) continue;
      final s = str(rec, [key]);
      if (s.isNotEmpty) return s;
    }
    return '';
  }

  final customerId = ge != null && existing ? str(ge, const ['customerId', '_id']) : '';
  final leadId = ve != null && existing ? str(ve, const ['leadId', '_id']) : '';
  final companyId = be != null && existing ? str(be, const ['companyId', '_id']) : '';
  final companyRef = be != null && existing ? str(be, const ['_id']) : '';
  final subtotal = rfqSubtotal(items);
  final totalGst = rfqTotalGst(items);
  return {
    'customerName': v.customerName.trim(),
    'vendorQuotations': [for (final e in n) ...asJsonList(e['vendorQuotations'])],
    'name': v.customerName.trim(),
    'phone': v.phone.trim(),
    'email': v.email.trim(),
    'location': location,
    'locationMapping': location,
    'permanentAddress': v.permanentAddress.trim(),
    'deliveryAddress': v.exactDeliveryAddress.trim(),
    'pincode': pin,
    'deliveryPincode': pin,
    'doorNo': v.exactDeliveryAddress.trim(),
    'quotationType': v.quotationType.isNotEmpty ? v.quotationType : (items.length > 1 ? 'bulk' : 'single'),
    'paymentMode': v.paymentMode.isNotEmpty ? v.paymentMode : 'Pending',
    'paymentStatus': v.paymentMode.isNotEmpty ? v.paymentMode : 'Pending',
    'source': v.source.isNotEmpty ? v.source : 'direct lead',
    'notes': v.notes.trim(),
    'sourceType': intake,
    'isManual': true,
    'customerType': customerType,
    'company': v.company.isNotEmpty ? v.company.trim() : fromRecord([(be, 'name'), (ge, 'company'), (ve, 'company')]),
    'gst': v.gst.isNotEmpty ? v.gst.trim().toUpperCase() : fromRecord([(be, 'gstin'), (ge, 'gst'), (ve, 'gst')]),
    if (v.password.trim().isNotEmpty) 'password': v.password.trim(),
    if (customerId.isNotEmpty) 'customerId': customerId,
    if (leadId.isNotEmpty) 'leadId': leadId,
    if (companyId.isNotEmpty) 'companyId': companyId,
    if (companyRef.isNotEmpty) 'companyRef': companyRef,
    if (intake == 'company')
      'companyName': [
        v.company,
        v.customerName,
        if (be != null) str(be, const ['name']),
      ].firstWhere((s) => s.isNotEmpty, orElse: () => '').trim(),
    'assignedTo': v.assignedTo,
    if (v.assignedToUser != null && v.assignedToUser!.isNotEmpty) 'assignedToUser': v.assignedToUser,
    'items': n,
    'subtotal': subtotal,
    'totalGst': totalGst,
    'totalAmount': subtotal + totalGst,
    'grandTotal': subtotal + totalGst,
  };
}

// ─── Linked customer / lead / company ─────────────────────────────────────────

/// "Customer" / "Company" / "Lead" for messages.
String rfqIntakeTitle(String intake) => switch (intake) {
  'company' => 'Company',
  'lead' => 'Lead',
  _ => 'Customer',
};

/// The select option label of a record (also what the web search matches).
String rfqRecordOptionLabel(String intake, Json e) => switch (intake) {
  'company' =>
    '${str(e, const ['name', 'companyName'])} (${str(e, const ['companyId'], 'CMP')}) — '
        '${str(e, const ['phone', 'contactPhone'], 'No Phone')}',
  'lead' =>
    '${str(e, const ['customerName', 'name'])} (${str(e, const ['mobile'], 'No Mobile')}) — '
        '${str(e, const ['leadId'], 'LEAD')}',
  _ =>
    '${str(e, const ['name', 'customerName'])} (${str(e, const ['mobile'], 'No Mobile')}) — '
        '${str(e, const ['customerId'], 'CUST')}',
};

/// The "Linked customer: …" tag.
String rfqLinkedLabel(String intake, Json e) => switch (intake) {
  'company' => 'Linked Company: ${str(e, const ['name', 'companyName'])} (${str(e, const ['companyId'], 'CMP')})',
  'lead' => 'Linked lead: ${str(e, const ['customerName', 'name'])} (${str(e, const ['leadId'], 'LEAD')})',
  _ => 'Linked customer: ${str(e, const ['name', 'customerName'])} (${str(e, const ['customerId'], 'CUST')})',
};

/// yt — a 6-digit pincode field, else one found in the address.
String rfqRecordPincode(Json e) {
  final t = str(e, const ['pincode']);
  if (RegExp(r'^\d{6}$').hasMatch(t)) return t;
  final n = RegExp(r'(?<!\d)[1-9]\d{5}(?!\d)').firstMatch(str(e, const ['address', 'siteAddress']));
  return n?.group(0) ?? '';
}

/// bt — the first candidate that is a Tamil Nadu district ('' when none).
String rfqMatchDistrict(List<String> candidates) {
  for (final t in candidates) {
    final e = t.trim().toLowerCase();
    if (e.isEmpty || e == '—') continue;
    final n = tamilNaduDistricts.where((d) => d.toLowerCase() == e).firstOrNull;
    if (n != null) return n;
  }
  return '';
}

/// xt — `<street>, <District>, <State> - <Pincode>`.
String rfqFormatAddress(String street, String district, String state, String pincode) {
  final i = street.trim();
  if (i.isEmpty || i == '—') return '';
  final a = RegExp(r'(?:^|[\s,-])(\d{6})\s*$').firstMatch(i)?.group(1) ?? '';
  final o = i.replaceAll(RegExp(r'[\s,-]*\d{6}\s*$'), '').replaceAll(RegExp(r'[,\s-]+$'), '').trim();
  if (o.isEmpty) return '';
  final s = o.toLowerCase();
  final c = [o];
  if (district.isNotEmpty && !s.contains(district.toLowerCase())) c.add(district);
  final l = (state.isEmpty ? 'Tamil Nadu' : state).trim();
  if (l.isNotEmpty && !s.contains(l.toLowerCase())) c.add(l);
  final u = RegExp(r'^\d{6}$').hasMatch(pincode) ? pincode : a;
  final d = u.isNotEmpty && !o.contains(u) ? ' - $u' : '';
  return '${c.join(', ')}$d';
}

/// The fields locked from a record (web `dt`).
const rfqLockableFields = [
  'customerName',
  'phone',
  'email',
  'location',
  'pincode',
  'customerType',
  'company',
  'gst',
  'permanentAddress',
];

/// Ot / kt / At — the values a selected record puts in the form (`c`).
Map<String, String> rfqRecordFields(String intake, Json n) {
  if (intake == 'company') {
    final t = str(n, const ['name', 'companyName']);
    final a = rfqMatchDistrict([
      str(n, const ['city']),
      str(n, const ['district']),
      str(n, const ['location']),
    ]);
    final o = rfqRecordPincode(n);
    return {
      'customerName': t,
      'phone': str(n, const ['phone', 'contactPhone', 'mobile']),
      'email': str(n, const ['email', 'contactEmail']),
      'location': a,
      'pincode': o,
      'permanentAddress': rfqFormatAddress(str(n, const ['address']), a, str(n, const ['state']), o),
      'company': t,
      'gst': str(n, const ['gstin']),
      'customerType': 'Company',
    };
  }
  final a = rfqMatchDistrict([
    str(n, const ['district']),
    str(n, const ['location']),
    str(n, const ['city']),
  ]);
  final o = rfqRecordPincode(n);
  return {
    'customerName': str(n, intake == 'lead' ? const ['customerName', 'name'] : const ['name', 'customerName']),
    'phone': str(n, const ['mobile', 'phone']),
    'email': str(n, const ['email']),
    'location': a,
    'pincode': o,
    'permanentAddress': rfqFormatAddress(str(n, const ['address', 'siteAddress']), a, str(n, const ['state']), o),
    'company': str(n, const ['company']),
    'gst': str(n, const ['gst']),
    'customerType': str(n, const ['customerType']),
  };
}

/// Se — the GET /rfqs/delivery-addresses params (null = no query).
Json? rfqSavedAddressQuery(String intake, Json? record, String phone) {
  if (record != null && intake == 'customer') {
    return {
      'sourceType': 'customer',
      'customerId': str(record, const ['customerId', '_id', 'id']),
      'phone': str(record, const ['mobile', 'phone']),
    };
  }
  if (record != null && intake == 'lead') {
    return {
      'sourceType': 'lead',
      'leadId': str(record, const ['leadId', '_id', 'id']),
      'phone': str(record, const ['mobile', 'phone']),
    };
  }
  if (record != null && intake == 'company') {
    return {
      'sourceType': 'company',
      'companyId': str(record, const ['companyId', '_id', 'id']),
      'companyRef': str(record, const ['_id', 'id']),
      'phone': str(record, const ['phone', 'contactPhone', 'mobile']),
    };
  }
  final u = phone.trim();
  return u.replaceAll(RegExp(r'\D'), '').length >= 7 ? {'sourceType': intake, 'phone': u} : null;
}

/// The saved delivery address option label.
String rfqSavedAddressLabel(Json e) {
  final pin = str(e, const ['pincode']);
  return '${str(e, const ['address'])}${pin.isEmpty ? '' : ' ($pin)'}';
}

// ─── Staff ────────────────────────────────────────────────────────────────────

/// F — staff-options, or (Super Admin, empty) /users; active non-vendor users.
List<Json> rfqStaffList(List<Json> staffOptions, List<Json> users) => (staffOptions.isNotEmpty ? staffOptions : users)
    .where((e) => e['isActive'] != false && e['userType'] != 'vendor')
    .toList();

/// `Name (District) • 2 Vendor(s)`.
String rfqStaffLabel(Json e) {
  final t = str(e, const ['location', 'district']);
  final v = e['assignedVendors'];
  final n = v is List ? v.length : 0;
  return '${str(e, const ['fullName', 'name'])}${t.isEmpty ? '' : ' ($t)'}${n > 0 ? ' • $n Vendor(s)' : ''}';
}

/// ut — the record's assigned staff resolved against [staff]: (id, name).
(String, String)? rfqResolveAssignee(
  Json e,
  List<Json> staff, {
  String idField = 'assignedToUser',
  List<String> nameFields = const ['assignedTo'],
}) {
  final a = idOf(e[idField]).trim();
  var s = '';
  for (final f in nameFields) {
    final o = e[f];
    if (!_truthy(o)) continue;
    s = (o is Map ? str(asJson(o), const ['fullName', 'name', 'email']) : _s(o)).trim();
    break;
  }
  final c = RegExp(r'^agent:', caseSensitive: false).hasMatch(s) ? '' : s;
  Json? l = a.isEmpty ? null : staff.where((t) => str(t, const ['_id', 'id']) == a).firstOrNull;
  if (l == null && c.isNotEmpty) {
    final low = c.toLowerCase();
    l = staff
        .where((t) => [t['fullName'], t['name'], t['email']].any((x) => _truthy(x) && _s(x).toLowerCase() == low))
        .firstOrNull;
  }
  final u = l != null ? str(l, const ['_id', 'id']) : (RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(a) ? a : '');
  final d = l != null ? str(l, const ['fullName', 'name'], c) : c;
  if (u.isEmpty && d.isEmpty) return null;
  return (u, d);
}

// ─── Success modal ────────────────────────────────────────────────────────────

/// The toast after POST /rfqs.
String rfqCreatedToast(Json res) {
  final rfq = asJson(res['rfq'] ?? res['data'] ?? res);
  final number = str(rfq, const ['rfqNumber'], 'Created');
  if (res['companyCreated'] == true) return 'Company profile registered & RFQ #$number created!';
  if (res['customerCreated'] == true) {
    return res['userCreated'] == true
        ? 'Customer profile & portal account created! RFQ #$number registered.'
        : 'Customer profile established & RFQ #$number registered!';
  }
  if (res['leadCreated'] == true) return 'Lead profile established in CRM & RFQ #$number registered!';
  return 'RFQ #$number successfully registered!';
}

String rfqSuccessTitle(String intake) => switch (intake) {
  'customer' => 'Customer RFQ registered successfully!',
  'company' => 'Company RFQ registered successfully!',
  _ => 'Lead RFQ registered successfully!',
};

String rfqSuccessText(String intake) => switch (intake) {
  'customer' =>
    'Customer profile is registered in CRM & Sales. The quotation is linked directly to this customer and their '
        'portal login account is ready.',
  'company' =>
    'Company RFQ is registered in CRM & Sales. The quotation is linked directly to this company and is ready to '
        'convert to sales orders with commercial credit.',
  _ =>
    'Lead inquiry is registered in CRM & Sales. The quotation is attached to the lead for salesperson follow-up '
        'and order conversion.',
};

/// `RFQ: RFQ-0001 · Customer: CUST-0001` line of the success modal.
String rfqSuccessRefs(String intake, Json res, Json? record) {
  final rfq = asJson(res['rfq'] ?? res['data'] ?? res);
  final parts = [
    'RFQ: ${str(rfq, const ['rfqNumber'], 'RFQ-PENDING')}',
  ];
  final company = asJson(res['company']);
  final customer = asJson(res['customer']);
  final lead = asJson(res['lead']);
  if (intake == 'company' && (company.isNotEmpty || str(rfq, const ['companyId']).isNotEmpty || record != null)) {
    final id = str(company, const ['companyId']).isNotEmpty
        ? str(company, const ['companyId'])
        : str(rfq, const ['companyId']).isNotEmpty
        ? str(rfq, const ['companyId'])
        : str(record ?? const {}, const ['companyId'], 'CMP');
    parts.add('Company: $id');
  }
  if (intake == 'customer' && (customer.isNotEmpty || str(rfq, const ['customerId']).isNotEmpty)) {
    parts.add('Customer: ${str(customer, const ['customerId'], str(rfq, const ['customerId'], 'CUST'))}');
  }
  if (intake == 'lead' && (lead.isNotEmpty || str(rfq, const ['leadId']).isNotEmpty)) {
    parts.add('Lead: ${str(lead, const ['leadId'], str(rfq, const ['leadId'], 'LEAD'))}');
  }
  return parts.join(' · ');
}
