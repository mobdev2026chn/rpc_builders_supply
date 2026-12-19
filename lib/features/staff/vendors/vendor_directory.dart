import 'dart:math' as math;

import '../../../core/utils/json.dart';

// The data rules of the deployed web Vendor Management page (Vendors
// directory, Vendor Applications) and of the vendor form's "Reachable
// Customers in Service Radius" panel, ported literally so the mobile lists
// show the same rows as the web.

String _s(dynamic v) => v == null ? '' : (v is String ? v : '$v');

/// `a || b || ''` over [keys] of [json] (the first non-empty string).
String _first(Json json, List<String> keys) => str(json, keys);

/// `String(e.status || 'active').toLowerCase().trim()` — the web's status key.
String vendorStatusKey(Json vendor) {
  final raw = _s(vendor['status']);
  return (raw.isEmpty ? 'active' : raw).toLowerCase().trim();
}

/// A vendor login's own record — the web's directory scope for vendor users:
/// its vendorId, its user id on the vendor, or the same email.
bool vendorOwnRecord(Json vendor, Json? user) {
  if (user == null) return false;
  final ownVendorId = idOf(user['vendorId']);
  final userId = str(user, const ['id', '_id']);
  final vendorId = str(vendor, const ['_id', 'id']);
  final vendorUserId = idOf(vendor['userId']);
  final email = str(user, const ['email']).toLowerCase();
  final vendorEmail = str(vendor, const ['email']).toLowerCase();
  return (ownVendorId.isNotEmpty && vendorId == ownVendorId) ||
      (userId.isNotEmpty && vendorUserId == userId) ||
      (email.isNotEmpty && vendorEmail.isNotEmpty && email == vendorEmail);
}

/// Product names the directory search looks in: `productNames`,
/// `productName` and every supply line's products.
String _productText(Json v) {
  final names = v['productNames'];
  final supply = <String>[];
  for (final d in asJsonList(v['supplyDetails'])) {
    final list = d['productNames'];
    if (list is List) {
      supply.addAll(list.map(_s));
    } else if (_s(d['productName']).isNotEmpty) {
      supply.add(_s(d['productName']));
    }
  }
  return '${names is List ? names.map(_s).join(' ') : ''} ${_s(v['productName'])} ${supply.join(' ')}'
      .toLowerCase();
}

/// Every pincode the directory search looks in.
String _pincodeText(Json v) => [
  v['pincode'],
  v['postalCode'],
  v['stockPointPincode'],
  for (final key in const ['addresses', 'branchAddresses', 'stockPoints'])
    for (final a in asJsonList(v[key])) a['pincode'],
].map(_s).where((s) => s.isNotEmpty).join(' ');

/// The directory search ("Search vendor ID, company, phone, pincode, GST…").
bool vendorDirectorySearchMatches(Json v, String query) {
  final t = query.toLowerCase().trim();
  if (t.isEmpty) return true;
  return '${_s(v['companyName'])} ${_s(v['vendorCode'])}'
          .toLowerCase()
          .contains(t) ||
      _first(v, const [
        'vendorName',
        'contactPerson',
      ]).toLowerCase().contains(t) ||
      _first(v, const ['phone', 'mobileNumber']).toLowerCase().contains(t) ||
      _first(v, const ['district', 'city']).toLowerCase().contains(t) ||
      _s(v['vendorType']).toLowerCase().contains(t) ||
      _first(v, const ['gstin', 'gstNumber']).toLowerCase().contains(t) ||
      _productText(v).contains(t) ||
      _pincodeText(v).contains(t);
}

/// The applications search ("Search applications by company, contact,
/// phone, email, district…").
bool vendorApplicationSearchMatches(Json v, String query) {
  final t = query.toLowerCase().trim();
  if (t.isEmpty) return true;
  return '${_s(v['companyName'])} ${_s(v['vendorCode'])}'
          .toLowerCase()
          .contains(t) ||
      _first(v, const [
        'vendorName',
        'contactPerson',
      ]).toLowerCase().contains(t) ||
      _first(v, const ['phone', 'mobileNumber']).toLowerCase().contains(t) ||
      _s(v['email']).toLowerCase().contains(t) ||
      _first(v, const ['district', 'city']).toLowerCase().contains(t);
}

/// True when the vendor has a GST number (`gstin || gstNumber`).
bool vendorHasGst(Json v) => _first(v, const ['gstin', 'gstNumber']).isNotEmpty;

/// The directory filters of the web page; 'all' switches a filter off.
class VendorDirectoryFilter {
  VendorDirectoryFilter({
    this.status = 'all',
    this.type = 'all',
    this.gst = 'all',
    this.category = 'all',
    this.district = 'all',
    this.search = '',
  });

  /// all | active | inactive | blocked | pending
  String status;
  String type;

  /// all | yes | no
  String gst;
  String category;
  String district;
  String search;

  /// The Reset button is enabled when anything differs from the defaults.
  bool get isDefault =>
      status == 'all' &&
      type == 'all' &&
      gst == 'all' &&
      category == 'all' &&
      district == 'all' &&
      search.isEmpty;

  bool matches(Json v) {
    if (status != 'all') {
      final key = vendorStatusKey(v);
      if (!(status == 'active'
          ? const ['active', 'accepted'].contains(key)
          : key == status)) {
        return false;
      }
    } else if (v['status'] == 'pending') {
      return false;
    }
    if (type != 'all' &&
        _s(v['vendorType']).toLowerCase() != type.toLowerCase()) {
      return false;
    }
    if (gst != 'all' && (gst == 'yes') != vendorHasGst(v)) return false;
    if (category != 'all' &&
        !_first(v, const [
          'vendorCategory',
          'primaryCategory',
          'productCategory',
        ]).toLowerCase().contains(category.toLowerCase())) {
      return false;
    }
    if (district != 'all' &&
        !_first(v, const [
          'district',
          'city',
        ]).toLowerCase().contains(district.toLowerCase())) {
      return false;
    }
    return vendorDirectorySearchMatches(v, search);
  }
}

/// The "Vendors Directory" rows: the vendor-login scope, then the filters.
List<T> vendorDirectoryRows<T>(
  List<T> vendors,
  Json Function(T) raw,
  VendorDirectoryFilter filter, {
  required bool vendorLogin,
  Json? user,
}) => [
  for (final v in vendors)
    if ((!vendorLogin || vendorOwnRecord(raw(v), user)) &&
        filter.matches(raw(v)))
      v,
];

/// The "Vendor Applications" rows: status exactly 'pending', the vendor-login
/// scope and the applications search.
List<T> vendorApplicationRows<T>(
  List<T> vendors,
  Json Function(T) raw,
  String query, {
  required bool vendorLogin,
  Json? user,
}) => [
  for (final v in vendors)
    if (raw(v)['status'] == 'pending' &&
        (!vendorLogin || vendorOwnRecord(raw(v), user)) &&
        vendorApplicationSearchMatches(raw(v), query))
      v,
];

/// The Pincode column: every distinct pincode of the vendor (head office,
/// stock point, addresses, branches, stock points), those inside the KM
/// radius search first.
List<String> vendorPincodes(Json v) {
  final out = <String>[];
  void add(dynamic p) {
    final s = _s(p).trim();
    if (s.isNotEmpty && !out.contains(s)) out.add(s);
  }

  add(_first(v, const ['pincode', 'postalCode']));
  add(v['stockPointPincode']);
  for (final key in const ['addresses', 'branchAddresses', 'stockPoints']) {
    for (final a in asJsonList(v[key])) {
      add(_first(a, const ['pincode', 'postalCode']));
    }
  }
  final matched = vendorMatchedPincodes(v);
  return [
    ...out.where(matched.containsKey),
    ...out.where((p) => !matched.containsKey(p)),
  ];
}

/// `matchedLocations` of a KM radius search: pincode → distance (km).
Map<String, String> vendorMatchedPincodes(Json v) => {
  for (final m in asJsonList(v['matchedLocations']))
    if (_s(m['pincode']).trim().isNotEmpty)
      _s(m['pincode']).trim(): _s(m['distanceKm']),
};

/// The Assigned User column: `assignedTo || assignedToUser.fullName ||
/// assignedToUser.name`.
String vendorAssignedUser(Json v) {
  final direct = _s(v['assignedTo']).trim();
  if (direct.isNotEmpty && v['assignedTo'] is! Map) return direct;
  final user = v['assignedToUser'];
  return user is Map ? str(asJson(user), const ['fullName', 'name']) : '';
}

/// Product / supply-line assignees shown under the assigned user (distinct,
/// without the assigned user).
List<String> vendorProductAssignees(Json v) {
  final primary = vendorAssignedUser(v);
  final out = <String>[];
  for (final key in const ['productUserAssignments', 'supplyDetails']) {
    for (final a in asJsonList(v[key])) {
      final name = _s(a['assignedUserName']).trim();
      if (name.isNotEmpty && name != primary && !out.contains(name)) {
        out.add(name);
      }
    }
  }
  return out;
}

/// The Distance column of a KM radius search: "N km" (+ " ≈" when the
/// distance is pincode-based), "Same pincode", and the first two matched
/// locations.
class VendorDistance {
  VendorDistance(Json v)
    : nearestKm = numOrNull(v, const ['nearestDistanceKm']) ?? 0,
      _matched = asJsonList(v['matchedLocations']);

  final num nearestKm;
  final List<Json> _matched;

  bool get approximate =>
      _matched.isNotEmpty && _s(_matched.first['distanceBasis']) == 'pincode';
  bool get samePincode =>
      _matched.isNotEmpty && _matched.first['samePincode'] == true;
  String get label => '${_num(nearestKm)} km${approximate ? ' ≈' : ''}';

  /// "PIN 638001 · Erode — 2.4 km" for the first two matches.
  List<String> get lines => [
    for (final m in _matched.take(2))
      'PIN ${_s(m['pincode']).isEmpty ? '—' : _s(m['pincode'])}'
          '${_s(m['location']).isEmpty ? '' : ' · ${_s(m['location'])}'} — ${_s(m['distanceKm'])} km',
  ];

  /// "+N more location(s)" when more than two matched.
  String? get more =>
      _matched.length > 2 ? '+${_matched.length - 2} more location(s)' : null;
}

String _num(num n) => n == n.roundToDouble() ? '${n.toInt()}' : '$n';

// ─── Distance (the vendor form's reachable customers) ───────────────────────

/// Tamil Nadu district centres used when a record has no coordinates.
const vendorDistrictCentres = <String, (double, double)>{
  'Ariyalur': (11.1401, 79.0786),
  'Chengalpattu': (12.6841, 79.9836),
  'Chennai': (13.0827, 80.2707),
  'Coimbatore': (11.0168, 76.9558),
  'Cuddalore': (11.748, 79.7714),
  'Dharmapuri': (12.1211, 78.1582),
  'Dindigul': (10.3673, 77.9803),
  'Erode': (11.341, 77.7172),
  'Kallakurichi': (11.7384, 78.9639),
  'Kanchipuram': (12.8342, 79.7036),
  'Kanyakumari': (8.0883, 77.5385),
  'Karur': (10.9601, 78.0766),
  'Krishnagiri': (12.5186, 78.2137),
  'Madurai': (9.9252, 78.1198),
  'Mayiladuthurai': (11.1075, 79.6524),
  'Nagapattinam': (10.7672, 79.8449),
  'Namakkal': (11.2189, 78.1674),
  'Nilgiris': (11.4102, 76.695),
  'Perambalur': (11.2342, 78.882),
  'Pudukkottai': (10.3797, 78.8208),
  'Ramanathapuram': (9.3639, 78.8395),
  'Ranipet': (12.9229, 79.3327),
  'Salem': (11.6643, 78.146),
  'Sivaganga': (9.8433, 78.4809),
  'Tenkasi': (8.9594, 77.3152),
  'Thanjavur': (10.787, 79.1378),
  'Theni': (10.0104, 77.4768),
  'Thoothukudi': (8.7642, 78.1348),
  'Tiruchirappalli': (10.7905, 78.7047),
  'Tirunelveli': (8.7139, 77.7567),
  'Tirupathur': (12.4926, 78.5678),
  'Tiruppur': (11.1085, 77.3411),
  'Tiruvallur': (13.1432, 79.9074),
  'Tiruvannamalai': (12.2253, 79.0747),
  'Tiruvarur': (10.7661, 79.637),
  'Vellore': (12.9165, 79.1325),
  'Viluppuram': (11.9401, 79.4861),
  'Virudhunagar': (9.5872, 77.9514),
};

/// A free-text place → a Tamil Nadu district name (the web's aliases first).
String vendorDistrictOf(String text) {
  final t = text.toLowerCase().trim();
  if (t.isEmpty) return '';
  const aliases = [
    (['trichy', 'tiruchi'], 'Tiruchirappalli'),
    (['tuticorin'], 'Thoothukudi'),
    (['ooty', 'nilgiri'], 'Nilgiris'),
    (['trivellore'], 'Tiruvallur'),
    (['kanyakumari', 'cape comorin'], 'Kanyakumari'),
    (['tirupur', 'tiruppur'], 'Tiruppur'),
    (['villupuram', 'viluppuram'], 'Viluppuram'),
    (['nellai'], 'Tirunelveli'),
    (['kanchi'], 'Kanchipuram'),
    (['tanjore'], 'Thanjavur'),
    (['tirupathur', 'tirupattur'], 'Tirupathur'),
    (['madras'], 'Chennai'),
  ];
  for (final (keys, name) in aliases) {
    if (keys.any(t.contains)) return name;
  }
  for (final d in vendorDistrictCentres.keys) {
    if (t.contains(d.toLowerCase())) return d;
  }
  return text.trim();
}

/// Coordinates from explicit lat/lng, a Google Maps link (`@lat,lng`,
/// `?q=lat,lng`, `?ll=lat,lng`) or a district name.
(double, double)? vendorCoordinates(
  String text, {
  dynamic latitude,
  dynamic longitude,
}) {
  final lat = double.tryParse(_s(latitude));
  final lng = double.tryParse(_s(longitude));
  if (latitude != null && longitude != null && lat != null && lng != null) {
    return (lat, lng);
  }
  final s = text.trim();
  if (s.isEmpty) return null;
  for (final re in [
    RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'),
    RegExp(r'[?&]q=(-?\d+\.\d+),(-?\d+\.\d+)'),
    RegExp(r'[?&]ll=(-?\d+\.\d+),(-?\d+\.\d+)'),
  ]) {
    final m = re.firstMatch(s);
    if (m != null) return (double.parse(m[1]!), double.parse(m[2]!));
  }
  return vendorDistrictCentres[vendorDistrictOf(s)];
}

/// Great-circle distance in km, one decimal.
double vendorHaversineKm((double, double) a, (double, double) b) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.$1 - a.$1);
  final dLng = rad(b.$2 - a.$2);
  final h =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(a.$1)) *
          math.cos(rad(b.$1)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  final d = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  return (r * d * 10).round() / 10;
}

/// The web's distance between a customer and the vendor location: by
/// coordinates (map links, lat/lng, district centres), else by pincode
/// prefix (same 0 km, same first four digits 10 km, first three 30 km).
num? vendorCustomerDistance(Json customer, Json vendor) {
  final a = vendorCoordinates(
    _first(customer, const [
      'locationUrl',
      'deliveryAddress',
      'siteAddress',
      'address',
      'district',
      'location',
    ]),
    latitude: customer['latitude'],
    longitude: customer['longitude'],
  );
  final b = vendorCoordinates(
    _first(vendor, const [
      'locationUrl',
      'addressUrl',
      'address',
      'district',
      'city',
    ]),
    latitude: vendor['latitude'],
    longitude: vendor['longitude'],
  );
  if (a != null && b != null) return vendorHaversineKm(a, b);
  final i = _first(customer, const ['pincode', 'postalCode']);
  final j = _first(vendor, const ['pincode', 'postalCode']);
  if (i.length == 6 && j.length == 6) {
    if (i == j) return 0;
    if (i.substring(0, 4) == j.substring(0, 4)) return 10;
    if (i.substring(0, 3) == j.substring(0, 3)) return 30;
  }
  return null;
}

/// A customer inside the vendor's service radius.
class ReachableCustomer {
  ReachableCustomer(this.raw, this.distanceKm, this.exactPin);
  final Json raw;
  final num? distanceKm;
  final bool exactPin;

  String get name => str(raw, const ['name'], 'Unknown Customer');
  String get company => str(raw, const ['company']);
  String get contact => str(raw, const ['mobile', 'phone'], '—');
  String get area =>
      str(raw, const ['district', 'location', 'city'], 'Tamil Nadu');
  String get pincode => str(raw, const ['pincode', 'postalCode'], '—');
}

/// "Reachable Customers in Service Radius": customers with the same pincode
/// or within [radiusKm], same-pincode first, then nearest first.
List<ReachableCustomer> reachableCustomers(
  List<Json> customers, {
  required String pincode,
  required String district,
  required String locationUrl,
  num? latitude,
  num? longitude,
  required num radiusKm,
}) {
  final pin = pincode.trim();
  final vendor = <String, dynamic>{
    'pincode': pin,
    'postalCode': pin,
    'district': district,
    'city': district,
    'latitude': latitude,
    'longitude': longitude,
    'locationUrl': locationUrl,
  };
  final rows = <ReachableCustomer>[];
  for (final c in customers) {
    final d = vendorCustomerDistance(c, vendor);
    final cp = _first(c, const ['pincode', 'postalCode']);
    final exact = pin.isNotEmpty && cp.isNotEmpty && pin == cp;
    if (exact || (d != null && d <= radiusKm)) {
      rows.add(ReachableCustomer(c, d, exact));
    }
  }
  rows.sort((a, b) {
    if (a.exactPin != b.exactPin) return a.exactPin ? -1 : 1;
    return (a.distanceKm ?? 9999).compareTo(b.distanceKm ?? 9999);
  });
  return rows;
}
