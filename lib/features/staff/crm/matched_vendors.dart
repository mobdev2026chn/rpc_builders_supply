import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import '../../../widgets/web_dropdown.dart';

// Matched Vendors — the vendor-matching tab shared by Lead detail ("Matched
// Vendors"), Customer detail ("Matched Vendors") and Company detail ("Match
// Vendor"). Mirrors the web: GET /vendors with the product / pincode filters
// plus the entity* params (they drive "Last Delivery"), then the client-side
// district / requirement match from the web's location-matching utils.

/// Which page hosts the view (the web has three slightly different variants).
enum VendorMatchHost { lead, customer, company }

// ═══════════════════════════════════════════════════════════════════════════
// Location / requirement matching (web: RS, zS, BS, VS, LS helpers)
// ═══════════════════════════════════════════════════════════════════════════

/// Tamil Nadu districts with their centre coordinates, in the web's order.
const vendorMatchDistricts = <String, (double, double)>{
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

String _low(Json j, String key) => str(j, [key]).toLowerCase();

/// JavaScript truthiness of a JSON value.
bool _truthy(dynamic v) =>
    v != null && v != false && v != 0 && !(v is String && v.isEmpty) && !(v is double && v.isNaN);

/// JavaScript `String(v || '')` for a JSON value.
String _text(dynamic v) {
  if (!_truthy(v)) return '';
  if (v is List) return v.map((e) => '$e').join(',');
  return '$v';
}

List<String> _words(String lower) => lower
    .split(RegExp(r'[\s,.\-]+'))
    .where((w) => w.length > 3 && w != 'tamil' && w != 'nadu' && w != 'india')
    .toList();

/// The district a free-text place belongs to (aliases such as Trichy,
/// Tuticorin, Ooty…), or the trimmed text when none matches.
String normalizeDistrict(String value) {
  if (value.isEmpty) return '';
  final t = value.toLowerCase().trim();
  if (t.contains('trichy') || t.contains('tiruchi')) return 'Tiruchirappalli';
  if (t.contains('tuticorin')) return 'Thoothukudi';
  if (t.contains('ooty') || t.contains('nilgiri')) return 'Nilgiris';
  if (t.contains('trivellore')) return 'Tiruvallur';
  if (t.contains('kanyakumari') || t.contains('cape comorin')) {
    return 'Kanyakumari';
  }
  if (t.contains('tirupur') || t.contains('tiruppur')) return 'Tiruppur';
  if (t.contains('villupuram') || t.contains('viluppuram')) {
    return 'Viluppuram';
  }
  if (t.contains('nellai')) return 'Tirunelveli';
  if (t.contains('kanchi')) return 'Kanchipuram';
  if (t.contains('tanjore')) return 'Thanjavur';
  if (t.contains('tirupathur') || t.contains('tirupattur')) {
    return 'Tirupathur';
  }
  if (t.contains('madras')) return 'Chennai';
  for (final d in vendorMatchDistricts.keys) {
    if (t.contains(d.toLowerCase())) return d;
  }
  return value.trim();
}

/// Coordinates from explicit lat / lng, a map link or a district name.
(double, double)? _coords(String text, [Json? withLatLng]) {
  if (withLatLng != null) {
    final lat = numOrNull(withLatLng, const ['latitude']);
    final lng = numOrNull(withLatLng, const ['longitude']);
    if (lat != null && lng != null) return (lat.toDouble(), lng.toDouble());
  }
  if (text.isEmpty) return null;
  final n = text.trim();
  for (final re in [
    RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'),
    RegExp(r'[?&]q=(-?\d+\.\d+),(-?\d+\.\d+)'),
    RegExp(r'[?&]ll=(-?\d+\.\d+),(-?\d+\.\d+)'),
  ]) {
    final m = re.firstMatch(n);
    if (m != null) return (double.parse(m[1]!), double.parse(m[2]!));
  }
  return vendorMatchDistricts[normalizeDistrict(n)];
}

double _km((double, double) a, (double, double) b) {
  const rad = math.pi / 180;
  final dLat = (b.$1 - a.$1) * rad;
  final dLng = (b.$2 - a.$2) * rad;
  final u =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(a.$1 * rad) * math.cos(b.$1 * rad) * math.sin(dLng / 2) * math.sin(dLng / 2);
  final d = 2 * math.atan2(math.sqrt(u), math.sqrt(1 - u));
  return (6371 * d * 10).round() / 10;
}

/// Approximate distance (km) between a place / pincode and a vendor.
num? _approxDistance(String location, String pincode, Json v) {
  final a = _coords(location);
  final b = _coords(str(v, const ['locationUrl', 'addressUrl', 'address', 'district', 'city']), v);
  if (a != null && b != null) return _km(a, b);
  final p = str(v, const ['pincode', 'postalCode']);
  if (pincode.length == 6 && p.length == 6) {
    if (pincode == p) return 0;
    if (pincode.substring(0, 4) == p.substring(0, 4)) return 10;
    if (pincode.substring(0, 3) == p.substring(0, 3)) return 30;
  }
  return null;
}

/// The vendor's stock points that serve [location] (web `zS`).
List<Json> matchingStockPoints(String location, Json v) {
  if (location.isEmpty) return const [];
  final n = normalizeDistrict(location).toLowerCase();
  final r = location.toLowerCase().trim();
  final words = _words(r);
  var points = asJsonList(v['stockPoints']);
  if (points.isEmpty && str(v, const ['stockPointDistrict', 'stockPointLocation', 'stockPointAddress']).isNotEmpty) {
    points = [
      {
        'location': str(v, const ['stockPointLocation'], 'Stock Point'),
        'address': str(v, const ['stockPointAddress']),
        'pincode': str(v, const ['stockPointPincode']),
        'taluk': str(v, const ['stockPointTaluk']),
        'district': str(v, const ['stockPointDistrict']),
        'city': str(v, const ['stockPointCity', 'stockPointDistrict']),
        'addressUrl': str(v, const ['stockPointAddressUrl']),
        'isPrimary': true,
      },
    ];
  }
  return points.where((p) {
    final t = normalizeDistrict(str(p, const ['district', 'city', 'location', 'address'])).toLowerCase();
    final a = _low(p, 'city');
    final s = _low(p, 'taluk');
    final c = _low(p, 'location');
    final l = _low(p, 'address');
    final u = str(p, const ['pincode']);
    return (n.isNotEmpty && t.isNotEmpty && n == t) ||
        (n.isNotEmpty && (a.contains(n) || s.contains(n) || c.contains(n) || l.contains(n))) ||
        (t.isNotEmpty && (r.contains(t) || r.contains(a) || r.contains(s))) ||
        (u.length == 6 && r.contains(u)) ||
        words.any(
          (w) =>
              (t.isNotEmpty && t.contains(w)) ||
              (a.isNotEmpty && a.contains(w)) ||
              (s.isNotEmpty && s.contains(w)) ||
              (c.isNotEmpty && c.contains(w)) ||
              (l.isNotEmpty && l.contains(w)),
        );
  }).toList();
}

/// Whether the vendor serves [location] / [pincode] (web `BS`): pincode,
/// service radius (default 25 km), stock points, district, city or address.
bool vendorServesLocation(String location, Json v, [String pincode = '']) {
  if (location.isEmpty && pincode.isEmpty) return false;
  final r = location.toLowerCase().trim();
  final i = (pincode.isNotEmpty ? pincode : (RegExp(r'\b\d{6}\b').firstMatch(r)?.group(0) ?? '')).trim();
  final pins = [
    str(v, const ['pincode']),
    str(v, const ['postalCode']),
    str(v, const ['stockPointPincode']),
    for (final p in asJsonList(v['stockPoints'])) str(p, const ['pincode']),
    for (final b in asJsonList(v['branchAddresses'])) str(b, const ['pincode', 'postalCode']),
    for (final a in asJsonList(v['addresses'])) str(a, const ['pincode', 'postalCode']),
  ].where((s) => s.length == 6);
  if (i.length == 6 && pins.contains(i)) return true;
  final rawRadius = v['radius'];
  final num radius = rawRadius == null || rawRadius == '' ? 25 : (num.tryParse('$rawRadius') ?? double.nan);
  if (radius > 0) {
    final d = _approxDistance(location, i, v);
    if (d != null && d <= radius) return true;
  }
  if (matchingStockPoints(location, v).isNotEmpty) return true;
  final s = normalizeDistrict(
    str(v, const ['stockPointDistrict', 'stockPointCity', 'stockPointLocation', 'stockPointAddress']),
  ).toLowerCase();
  final c = normalizeDistrict(location).toLowerCase();
  if (c.isNotEmpty && s.isNotEmpty && c == s) return true;
  final l = _low(v, 'city');
  final u = _low(v, 'location');
  final d = _low(v, 'address');
  final district = str(v, const ['district']);
  final f = normalizeDistrict(
    district.isNotEmpty ? district : (l.isNotEmpty ? l : (u.isNotEmpty ? u : d)),
  ).toLowerCase();
  if ((c.isNotEmpty && f.isNotEmpty && c == f) ||
      (l.isNotEmpty && (r.contains(l) || l.contains(r) || (c.isNotEmpty && l.contains(c)))) ||
      (u.isNotEmpty && (r.contains(u) || u.contains(r) || (c.isNotEmpty && u.contains(c)))) ||
      (c.isNotEmpty && d.contains(c))) {
    return true;
  }
  for (final w in _words(r)) {
    if (l.contains(w) || u.contains(w) || d.contains(w)) return true;
  }
  return false;
}

List<String> _lowerList(Iterable<dynamic> values) =>
    values.map((e) => _text(e).trim().toLowerCase()).where((s) => s.isNotEmpty).toList();

List<dynamic> _list(dynamic v) => v is List ? v : const [];

/// Whether the vendor supplies what [entity] needs (web `VS`): category,
/// sub-categories, product or requirement text against the vendor's
/// categories, supply details and product mappings.
bool vendorMatchesRequirement(Json entity, Json v) {
  final n = _text(entity['productCategory'] ?? entity['category']).trim().toLowerCase();
  final r = _lowerList([
    ..._list(entity['productSubCategories']),
    if (_truthy(entity['productSubCategory'])) entity['productSubCategory'],
  ]);
  final i = _text(entity['product']).trim().toLowerCase();
  final a = _text(entity['requirement']).trim().toLowerCase();
  if (n.isEmpty && r.isEmpty && i.isEmpty && a.isEmpty) return false;
  final supply = v['supplyDetails'];
  final supplyMap = supply is Map ? asJson(supply) : const <String, dynamic>{};
  final supplyList = asJsonList(supply);
  final o = str(v, const [
    'productCategory',
    'vendorCategory',
    'primaryCategory',
    'category',
  ], str(supplyMap, const ['productCategory'])).toLowerCase();
  final s = _lowerList(supplyList.map((e) => e['category']));
  final c = [
    for (final e in supplyList)
      if (e['subcategories'] is List)
        ..._lowerList(e['subcategories'] as List)
      else if (_truthy(e['subCategory']))
        _text(e['subCategory']).trim().toLowerCase(),
  ];
  final l = [o, ...s].where((x) => x.isNotEmpty).toList();
  final u = _lowerList([
    ..._list(v['productSubCategories']),
    if (_truthy(v['productSubCategory'])) v['productSubCategory'],
    ..._list(supplyMap['productSubCategories']),
    if (_truthy(supplyMap['productSubCategory'])) supplyMap['productSubCategory'],
    ...c,
  ]);
  final d = _lowerList([
    ..._list(v['productNames']),
    if (_truthy(v['productName'])) v['productName'],
    for (final e in supplyList)
      if (e['productNames'] is List)
        ...(e['productNames'] as List)
      else if (_truthy(e['productName']))
        e['productName'],
  ]);
  bool subMatch() => r.any((e) => u.any((t) => t == e || t.contains(e) || e.contains(t)));
  if (n.isNotEmpty && l.isNotEmpty && l.any((e) => n == e || e.contains(n) || n.contains(e))) {
    if (r.isNotEmpty && u.isNotEmpty) {
      if (subMatch()) return true;
    } else {
      return true;
    }
  }
  if (r.isNotEmpty && u.isNotEmpty && subMatch()) return true;
  for (final m in asJsonList(v['productMappings'])) {
    final t = _low(m, 'category');
    final sub = _low(m, 'subCategory');
    final name = _low(m, 'productName');
    if ((n.isNotEmpty && t.isNotEmpty && (n == t || t.contains(n))) ||
        (r.isNotEmpty && sub.isNotEmpty && r.any((e) => e == sub || sub.contains(e))) ||
        (i.isNotEmpty &&
            ((t.isNotEmpty && i.contains(t)) ||
                (sub.isNotEmpty && i.contains(sub)) ||
                (name.isNotEmpty && (i.contains(name) || name.contains(i)))))) {
      return true;
    }
  }
  bool both(String x, List<String> list) => list.any((e) => x.contains(e) || e.contains(x));
  return (i.isNotEmpty && (both(i, l) || both(i, u) || both(i, d))) ||
      (a.isNotEmpty && (l.any(a.contains) || u.any(a.contains) || both(a, d)));
}

/// The entity* query params the web sends with every vendor search (web `W0`).
Json vendorEntityParams(VendorMatchHost host, Json e) {
  if (e.isEmpty) return {};
  final type = host.name;
  final code = str(e, [
    switch (host) {
      VendorMatchHost.lead => 'leadId',
      VendorMatchHost.company => 'companyId',
      VendorMatchHost.customer => 'customerId',
    },
  ]);
  final id = str(e, const ['_id', 'id']);
  final leadId = host == VendorMatchHost.customer ? str(e, const ['leadId']) : '';
  final phone = str(e, const ['mobile', 'phone']);
  final email = str(e, const ['email']);
  final name = host == VendorMatchHost.company
      ? str(e, const ['companyName', 'name'])
      : str(e, const ['name', 'customerName']);
  return {
    'entityType': type,
    if (id.isNotEmpty) 'entityId': id,
    if (code.isNotEmpty) 'entityCode': code,
    if (leadId.isNotEmpty) 'entityLeadId': leadId,
    if (phone.isNotEmpty) 'entityPhone': phone,
    if (email.isNotEmpty) 'entityEmail': email,
    if (name.isNotEmpty) 'entityName': name,
  };
}

/// The place the web matches vendors against for [host].
String vendorMatchLocation(VendorMatchHost host, Json e) => switch (host) {
  // LeadDetail maps district = district || city || location and
  // address = address || deliveryAddress || street (WhatsApp fallback).
  VendorMatchHost.lead => () {
    final address = str(e, const ['address', 'deliveryAddress', 'street']);
    final district = str(e, const ['district', 'city', 'location']);
    final whatsapp = str(e, const ['source']) == 'whatsapp'
        ? (district.isNotEmpty ? '$district, Tamil Nadu' : 'WhatsApp (Address to be collected)')
        : '';
    return str(e, const ['location'], district.isNotEmpty ? district : (address.isNotEmpty ? address : whatsapp));
  }(),
  VendorMatchHost.customer => str(e, const [
    'location',
    'district',
    'city',
    'deliveryAddress',
    'siteAddress',
    'address',
  ]),
  VendorMatchHost.company => str(e, const ['location', 'city', 'address']),
};

/// The company as a requirement (its catalogue's categories / products).
Json companyRequirement(Json company, List<Json> products) => {
  ...company,
  'location': vendorMatchLocation(VendorMatchHost.company, company),
  'district': str(company, const ['city', 'district']),
  'productCategory': {
    for (final p in products) str(p, const ['category']),
  }.where((s) => s.isNotEmpty).join(', '),
  'productSubCategories': {
    for (final p in products) str(p, const ['subCategory']),
  }.where((s) => s.isNotEmpty).toList(),
  'product': products.map((p) => str(p, const ['name'])).where((s) => s.isNotEmpty).join(', '),
};

/// The default (no product / pincode) matched vendors for [host] — also the
/// web's tab count.
List<Json> defaultMatchedVendors(
  VendorMatchHost host,
  Json entity,
  List<Json> vendors, {
  List<Json> companyProducts = const [],
}) {
  final pin = str(entity, const ['pincode', 'postalCode']);
  if (host == VendorMatchHost.company) {
    final req = companyRequirement(entity, companyProducts);
    final place = str(req, const ['location', 'district']);
    return vendors.where((v) => vendorServesLocation(place, v, pin) || vendorMatchesRequirement(req, v)).toList();
  }
  final loc = vendorMatchLocation(host, entity);
  final place = loc.isNotEmpty ? loc : str(entity, const ['district']);
  return vendors.where((v) => vendorServesLocation(place, v, pin) || vendorMatchesRequirement(entity, v)).toList();
}

String _radiusText(String pin) =>
    'in pincode $pin, vendors whose service radius covers it (nearest first), and vendors already delivering orders to it';

// ═══════════════════════════════════════════════════════════════════════════
// View
// ═══════════════════════════════════════════════════════════════════════════

/// The Matched Vendors / Match Vendor tab body.
class MatchedVendorsView extends StatefulWidget {
  const MatchedVendorsView({
    super.key,
    required this.host,
    required this.entity,
    this.companyProducts = const [],
    this.assignedVendor = '',
    this.onAssign,
    this.onQuote,
    this.onSetDistrict,
    this.load,
    this.onCount,
  });

  final VendorMatchHost host;

  /// The lead / customer / company document.
  final Json entity;

  /// Company catalogue products (Company page requirement match).
  final List<Json> companyProducts;

  /// Lead: the vendor currently assigned (shown as "Assigned").
  final String assignedVendor;

  /// Lead: assigns the vendor (null hides "Assign").
  final Future<void> Function(Json vendor)? onAssign;

  /// Company: "Quote" — opens Create RFQ for the company with the vendor.
  final void Function(Json vendor)? onQuote;

  /// Customer: "Set Customer District" (opens the edit form).
  final VoidCallback? onSetDistrict;

  /// GET /vendors with the query (tests / other repositories); defaults to
  /// [CrmRecordsRepository.matchVendors].
  final Future<List<Json>> Function(Json query)? load;

  /// Reports the listed vendor count (the web's tab label "Match Vendor (n)")
  /// whenever it changes.
  final ValueChanged<int>? onCount;

  @override
  State<MatchedVendorsView> createState() => _MatchedVendorsViewState();
}

class _MatchedVendorsViewState extends State<MatchedVendorsView> {
  final _pin = TextEditingController();
  List<Json> _products = const [];
  List<String> _categories = const [];
  String _productId = '';
  String _category = 'all';
  String _search = '';
  int _searchVersion = 0;
  bool _showAll = false;

  List<Json> _vendors = const [];
  bool _loading = true;
  Object? _error;
  String? _lastKey;
  int _request = 0;

  VendorMatchHost get _host => widget.host;
  bool get _company => _host == VendorMatchHost.company;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadMasters();
      _fetch();
    });
  }

  @override
  void didUpdateWidget(covariant MatchedVendorsView old) {
    super.didUpdateWidget(old);
    if (!identical(old.entity, widget.entity)) _fetch(force: true);
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _loadMasters() async {
    final repo = CrmRecordsRepository.of(context);
    try {
      final seen = <String>{};
      final products = (await repo.products())
          .map((p) => p.raw)
          .where(
            (p) =>
                str(p, const ['_id']).isNotEmpty &&
                str(p, const ['productName']).isNotEmpty &&
                p['isActive'] != false &&
                seen.add(str(p, const ['_id'])),
          )
          .toList();
      if (mounted) setState(() => _products = products);
    } catch (_) {}
    try {
      final cats = (await repo.productCategories())
          .map((c) => str(c, const ['name', 'title']))
          .where((s) => s.isNotEmpty)
          .toList();
      if (mounted) setState(() => _categories = cats);
    } catch (_) {}
  }

  String get _pinText => _pin.text.trim();
  bool get _pinInvalid => _pinText.isNotEmpty && !RegExp(r'^\d{6}$').hasMatch(_pinText);
  bool get _pinValid => _pinText.isNotEmpty && !_pinInvalid;

  Json? get _product => _products.where((p) => str(p, const ['_id']) == _productId).firstOrNull;

  String _productLabel(Json p) => [
    str(p, [_company ? 'category' : 'productCategory']),
    str(p, const ['subCategory']),
    str(p, const ['productName']),
  ].where((s) => s.isNotEmpty).join(' / ');

  Json _query() {
    final p = _product;
    final category = p == null ? '' : str(p, [_company ? 'category' : 'productCategory']);
    final sub = p == null ? '' : str(p, const ['subCategory']);
    return {
      if (_productId.isNotEmpty) 'productId': _productId,
      if (_productId.isNotEmpty && (!_company || category.isNotEmpty)) 'productCategory': category,
      if (_productId.isNotEmpty && (!_company || sub.isNotEmpty)) 'productSubCategory': sub,
      if (_pinValid) ...{'pincode': _pinText, 'radiusRule': 'service-area'},
      ...vendorEntityParams(_host, widget.entity),
    };
  }

  Future<void> _fetch({bool force = false}) async {
    if (_pinInvalid) {
      if (_loading || _error != null) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
      return;
    }
    final query = _query();
    final key = query.entries.map((e) => '${e.key}=${e.value}').join('&');
    if (!force && key == _lastKey) return;
    _lastKey = key;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final load = widget.load ?? CrmRecordsRepository.of(context).matchVendors;
      final list = await load(query);
      if (!mounted || request != _request) return;
      setState(() {
        _vendors = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  int? _reportedCount;

  /// Tells [MatchedVendorsView.onCount] about a new count after this frame.
  void _reportCount(int count) {
    if (widget.onCount == null || count == _reportedCount) return;
    _reportedCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCount?.call(count);
    });
  }

  void _clearFilters() {
    setState(() {
      _productId = '';
      _pin.clear();
      _category = 'all';
      _search = '';
      _searchVersion++;
      if (!_company) _showAll = false;
    });
    _fetch();
  }

  Future<void> _pickProduct() async {
    final picked = await showSearchPicker<Json>(
      context,
      title: 'Category / Subcategory / Product',
      load: () async => _products,
      titleOf: (p) => str(p, const ['productName'], 'Product'),
      subtitleOf: _productLabel,
      searchOf: _productLabel,
      emptyText: 'No products found',
    );
    if (picked == null || !mounted) return;
    setState(() => _productId = str(picked, const ['_id']));
    _fetch();
  }

  // ─── Derived lists ────────────────────────────────────────────────────────

  String get _location => vendorMatchLocation(_host, widget.entity);

  List<Json> get _matched {
    if (_productId.isNotEmpty || (_company ? _pinValid : _pinText.isNotEmpty)) {
      return _vendors;
    }
    return defaultMatchedVendors(_host, widget.entity, _vendors, companyProducts: widget.companyProducts);
  }

  bool _categoryOk(Json v) {
    if (_category == 'all') return true;
    final want = _category.toLowerCase();
    if (_company) {
      final cats = v['categories'] is List && (v['categories'] as List).isNotEmpty
          ? [
              for (final c in v['categories'] as List) (c is Map ? str(asJson(c), const ['name']) : '$c').toLowerCase(),
            ]
          : [
              str(v, const ['primaryCategory', 'category', 'vendorType']).toLowerCase(),
            ];
      return cats.any((c) => c.contains(want));
    }
    return str(v, const ['primaryCategory', 'category', 'productCategory']).toLowerCase().contains(want);
  }

  bool _searchOk(Json v) {
    final q = _search.toLowerCase().trim();
    if (q.isEmpty) return true;
    final points = asJsonList(v['stockPoints']);
    if (_company) {
      final pointText = points
          .map((p) => ['location', 'district', 'city', 'taluk', 'address', 'pincode'].map((k) => str(p, [k])).join(' '))
          .join(' ');
      return [
        str(v, const ['companyName']),
        str(v, const ['vendorName']),
        str(v, const ['contactPerson']),
        str(v, const ['phone']),
        str(v, const ['mobileNumber']),
        str(v, const ['city']),
        str(v, const ['district']),
        str(v, const ['location']),
        str(v, const ['pincode']),
        str(v, const ['postalCode']),
        str(v, const ['stockPointPincode']),
        pointText,
      ].any((s) => s.toLowerCase().contains(q));
    }
    final pointText = points
        .map((p) => ['location', 'district', 'city', 'taluk', 'address'].map((k) => str(p, [k])).join(' '))
        .join(' ')
        .toLowerCase();
    return _low(v, 'companyName').contains(q) ||
        _low(v, 'contactPerson').contains(q) ||
        str(v, const ['city', 'location', 'district']).toLowerCase().contains(q) ||
        _low(v, 'phone').contains(q) ||
        pointText.contains(q);
  }

  List<Json> _visible(List<Json> matched) {
    final base = _company
        ? (_showAll || _pinValid || _productId.isNotEmpty ? _vendors : matched)
        : (_productId.isNotEmpty || _pinText.isNotEmpty || _showAll ? _vendors : matched);
    return base.where((v) => _categoryOk(v) && _searchOk(v)).toList();
  }

  // ─── Texts ──────────────────────────────────────────────────────────────────

  String _status(List<Json> matched, List<Json> visible, String district) {
    if (_pinInvalid) return 'Enter a valid six-digit pincode to filter vendors.';
    final productName = _product == null
        ? 'selected product'
        : str(_product!, const ['productName'], 'selected product');
    final hasProduct = _productId.isNotEmpty;
    if (_company) {
      final city = str(widget.entity, const ['city'], 'Tamil Nadu');
      if (hasProduct && _pinValid) {
        return 'Showing vendors matching $productName and in pincode $_pinText, vendors whose service radius covers it (${visible.length} matched)';
      }
      if (hasProduct) {
        return visible.isNotEmpty
            ? 'Showing vendors from prior orders for $productName (${visible.length} matched)'
            : 'No prior orders found for this product. Enter a 6-digit pincode to search all matching vendors.';
      }
      if (_pinValid) {
        return 'Showing vendors ${_radiusText(_pinText)} (${visible.length} matched)';
      }
      if (_showAll) {
        return 'Displaying all ${visible.length} registered vendors across Tamil Nadu.';
      }
      return 'Filtered by location ($city) and verified status.';
    }
    if (hasProduct && !_pinValid) {
      return visible.isNotEmpty
          ? 'Showing vendors from prior orders for $productName (${visible.length} matched)'
          : 'No prior orders found for this product. Enter a 6-digit pincode to search all matching vendors.';
    }
    if (hasProduct || _pinText.isNotEmpty) {
      final parts = [if (hasProduct) productName, if (_pinText.isNotEmpty) _radiusText(_pinText)];
      return 'Showing vendors matching ${parts.join(' and ')} (${matched.length} matched)';
    }
    if (_showAll) {
      return 'Showing all registered suppliers across Tamil Nadu (${_vendors.length} total)';
    }
    final loc = _location;
    final place = district.isNotEmpty ? district : loc;
    if (_host == VendorMatchHost.lead) {
      return place.isNotEmpty
          ? 'Showing suppliers matched by location ($place) (${matched.length} matched)'
          : 'Lead location not set. Set location or district in lead profile to filter vendors.';
    }
    final category = str(widget.entity, const ['productCategory']);
    if (category.isEmpty && place.isEmpty) {
      return 'Customer location or product requirement not set. Set district or product category in customer profile to filter vendors.';
    }
    final by = [
      if (category.isNotEmpty) 'category "$category"',
      if (place.isNotEmpty) 'location ($place)',
    ].join(' and ');
    return 'Showing suppliers matched by $by (${matched.length} matched)';
  }

  String _emptyText(String district) {
    final city = str(widget.entity, const ['city']);
    if (_company) {
      return _showAll
          ? 'No vendors found matching your filter criteria.'
          : 'No local suppliers found for "${city.isEmpty ? 'this region' : city}". Click "View All" to explore the statewide directory.';
    }
    if (_productId.isNotEmpty && !_pinValid) {
      return 'No prior orders found for this product. Enter a 6-digit pincode to search all matching vendors.';
    }
    if (_pinValid) {
      return "No vendors in pincode $_pinText, and no vendor's service radius covers it.";
    }
    final loc = _location;
    if (_showAll || loc.isEmpty) {
      return 'No registered vendors found matching your filter.';
    }
    return 'No vendors found with fulfillment stock points specifically servicing "${district.isNotEmpty ? district : loc}".';
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final loc = _location;
    final district = loc.isEmpty ? '' : normalizeDistrict(loc);
    final matched = _matched;
    final visible = _visible(matched);
    _reportCount(visible.length);
    final error = _error;
    return RefreshIndicator(
      onRefresh: () => _fetch(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
        children: [
          if (_company)
            Text(
              'Suppliers Matching Location & Materials (${str(widget.entity, const ['city'], 'Tamil Nadu')})',
              style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
            )
          else
            _summary(context, loc, district),
          const SizedBox(height: 6),
          Text(_status(matched, visible, district), style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          const SizedBox(height: 10),
          _filters(context, loc, district),
          if (_pinInvalid) ...[
            const SizedBox(height: 6),
            Text(
              'Enter a valid six-digit pincode to filter vendors.',
              style: AppFonts.panel(size: 12.5, color: c.danger),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 6),
            Text(
              error is ApiException && error.message.isNotEmpty
                  ? error.message
                  : (_company
                        ? 'Unable to load vendors for this pincode / distance.'
                        : 'Unable to load vendors with the selected filters.'),
              style: AppFonts.panel(size: 12.5, color: c.danger),
            ),
          ],
          if (_company && _loading && _pinValid)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Searching vendors…', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ),
          const SizedBox(height: 10),
          if (!_company && _pinInvalid)
            TabMessage(icon: Icons.pin_drop_outlined, title: 'Correct the pincode to view matching vendors.')
          else if (_loading && _vendors.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (visible.isEmpty)
            _empty(context, district)
          else ...[
            if (_loading)
              const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
            for (final v in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _company
                    ? _CompanyVendorCard(
                        vendor: v,
                        place: str(companyRequirement(widget.entity, widget.companyProducts), const [
                          'location',
                          'district',
                        ]),
                        entity: widget.entity,
                        companyProducts: widget.companyProducts,
                        productFilter: _productId.isNotEmpty,
                        onQuote: widget.onQuote,
                      )
                    : _VendorCard(
                        vendor: v,
                        host: _host,
                        location: loc,
                        productFilter: _productId.isNotEmpty,
                        assignedVendor: widget.assignedVendor,
                        onAssign: widget.onAssign,
                      ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _summary(BuildContext context, String loc, String district) {
    final e = widget.entity;
    final lead = _host == VendorMatchHost.lead;
    final requirement = str(e, const ['requirement']);
    final subs = [
      for (final s in _list(e['productSubCategories']))
        if (s is! Map && '$s'.trim().isNotEmpty) '$s'.trim(),
    ];
    final sub = subs.isNotEmpty ? subs.join(', ') : str(e, const ['productSubCategory']);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _Tag(
          '${lead ? 'Lead' : 'Customer'} Location: ${loc.isEmpty ? 'Not Specified' : loc}',
          color: const Color(0xFFEA580C),
          icon: Icons.location_on_outlined,
        ),
        if (district.isNotEmpty)
          _Tag('Matched District: $district', color: const Color(0xFF16A34A), icon: Icons.check_circle_outline_rounded),
        if (lead && widget.assignedVendor.isNotEmpty)
          _Tag(
            'Assigned Vendor: ${widget.assignedVendor}',
            color: const Color(0xFF7C3AED),
            icon: Icons.storefront_outlined,
          ),
        if (lead && requirement.isNotEmpty)
          _Tag(
            'Requirement: ${requirement.length > 40 ? '${requirement.substring(0, 40)}...' : requirement}',
            color: const Color(0xFF2563EB),
            icon: Icons.inventory_2_outlined,
          ),
        if (!lead && str(e, const ['productCategory']).isNotEmpty)
          _Tag(
            'Requirement Category: ${str(e, const ['productCategory'])}',
            color: const Color(0xFF2563EB),
            icon: Icons.inventory_2_outlined,
          ),
        if (!lead && sub.isNotEmpty) _Tag('Subcategories: $sub', color: const Color(0xFF7C3AED)),
      ],
    );
  }

  Widget _filters(BuildContext context, String loc, String district) {
    final c = context.panel;
    final product = _product;
    final categories = !_company && _host == VendorMatchHost.customer
        ? (_categories.isEmpty
              ? const [
                  'Cement',
                  'Steel & TMT Bars',
                  'Aggregates & M-Sand',
                  'Bricks & Blocks',
                  'Ready Mix Concrete',
                  'Plumbing & Pipes',
                ]
              : _categories)
        : _categories;
    final showCategory = _host != VendorMatchHost.lead || categories.isNotEmpty;
    final placeKnown = district.isNotEmpty || loc.isNotEmpty;
    final showToggle = _company ? true : _productId.isEmpty && _pinText.isEmpty && placeKnown;
    final clearDisabled =
        _productId.isEmpty && _pin.text.isEmpty && _category == 'all' && _search.isEmpty && (_company || !_showAll);
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _products.isEmpty ? null : _pickProduct,
            child: InputDecorator(
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.category_outlined, size: 20),
                suffixIcon: _productId.isEmpty
                    ? const Icon(Icons.arrow_drop_down_rounded)
                    : IconButton(
                        tooltip: 'Clear product',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          setState(() => _productId = '');
                          _fetch();
                        },
                      ),
              ),
              child: Text(
                product == null ? 'Category / Subcategory / Product' : _productLabel(product),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 13.5, color: product == null ? c.textSubtle : c.textPrimary),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _pin,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    hintText: 'Pincode',
                    isDense: true,
                    counterText: '',
                    prefixIcon: Icon(Icons.pin_drop_outlined, size: 20),
                  ),
                  onChanged: (v) {
                    if (_company) {
                      final digits = v.replaceAll(RegExp(r'\D'), '');
                      if (digits != v) {
                        _pin.value = TextEditingValue(
                          text: digits,
                          selection: TextSelection.collapsed(offset: digits.length),
                        );
                      }
                    }
                    setState(() {});
                    _fetch();
                  },
                ),
              ),
              if (showCategory) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: WebDropdownField<String>(
                    key: ValueKey('cat-$_category-${categories.length}'),
                    initialValue: _category,
                    isExpanded: true,
                    decoration: const InputDecoration(isDense: true),
                    hint: const Text('Filter Category'),
                    items: [
                      const DropdownMenuItem(value: 'all', child: Text('All Categories')),
                      for (final cat in categories)
                        DropdownMenuItem(
                          value: cat,
                          child: Text(cat, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _category = v ?? 'all'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          PanelSearchField(
            key: ValueKey('vendor-search-$_searchVersion'),
            hint: 'Search vendor / stock point...',
            debounce: const Duration(milliseconds: 200),
            onChanged: (v) => setState(() => _search = v),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 0,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (showToggle)
                _showAll
                    ? FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: c.action, visualDensity: VisualDensity.compact),
                        onPressed: () => setState(() => _showAll = false),
                        child: Text(_company ? 'Show Matched Only' : 'Show Only Matched Vendors'),
                      )
                    : OutlinedButton(
                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () => setState(() => _showAll = true),
                        child: Text('Show All Vendors (${_vendors.length})'),
                      ),
              TextButton(onPressed: clearDisabled ? null : _clearFilters, child: const Text('Clear filters')),
              if (_host == VendorMatchHost.customer &&
                  (loc.isEmpty || district.isEmpty) &&
                  widget.onSetDistrict != null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: widget.onSetDistrict,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Set Customer District'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, String district) {
    return Column(
      children: [
        TabMessage(icon: Icons.storefront_outlined, title: _emptyText(district)),
        if (!_company && !_showAll && _productId.isEmpty && _vendors.isNotEmpty)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.panel.action),
            onPressed: () => setState(() => _showAll = true),
            child: Text('View All ${_vendors.length} Registered Vendors'),
          ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Cards
// ═══════════════════════════════════════════════════════════════════════════

/// A small coloured tag (antd Tag).
class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = context.panel.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

const _orange = Color(0xFFEA580C);
const _green = Color(0xFF16A34A);
const _blue = Color(0xFF2563EB);
const _purple = Color(0xFF7C3AED);
const _cyan = Color(0xFF0891B2);
const _grey = Color(0xFF64748B);
const _red = Color(0xFFDC2626);

String _plural(num n, String word) => '$n $word${n > 1 ? 's' : ''}';

String _vendorId(Json v) => str(v, const ['_id', 'id']);

Future<void> _openMap(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) {
    showSnack(context, 'This map link is not valid.');
    return;
  }
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// "🚚 Delivers to …" tag (web `K0`).
Widget? _deliveredTag(Json v) {
  final d = asJson(v['deliveredToPincode']);
  final orders = numOr(d, const ['orders']);
  if (orders <= 0) return null;
  final pin = str(d, const ['pincode']);
  final ordersText = Fmt.number(orders);
  return _Tag(
    pin.isNotEmpty
        ? '🚚 Delivers to $pin · $ordersText order${orders > 1 ? 's' : ''}'
        : '🚚 $ordersText prior order${orders > 1 ? 's' : ''}',
    color: _green,
  );
}

/// "Last Delivery" cell (web `J0`).
Widget _lastDelivery(BuildContext context, Json v, bool productFilter) {
  final c = context.panel;
  final d = asJson(v['deliveredToPincode']);
  final orders = numOr(d, const ['orders']);
  final scoped = _truthy(d['scopedToEntity']);
  final muted = AppFonts.panel(size: 12, color: c.textMuted);
  if (d.isEmpty || orders <= 0 || (scoped && !_truthy(d['hasCustomerDelivery']))) {
    return Text('—', style: muted);
  }
  final hasProduct = scoped
      ? _truthy(d['hasCustomerProductDelivery']) || _truthy(d['hasProductDelivery'])
      : _truthy(d['hasProductDelivery']);
  if (productFilter && !hasProduct) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!scoped) _Tag('${_plural(orders, 'order')} in ${str(d, const ['pincode'])}', color: _grey),
        Text('No prior delivery for this product', style: muted),
      ],
    );
  }
  final amount = numOr(d, const ['lastDeliveryAmount']);
  final unitPrice = numOr(d, const ['lastProductUnitPrice']);
  final qty = numOrNull(d, const ['lastProductQuantity']);
  final unit = str(d, const ['lastProductUnit'], 'unit');
  final orderNo = str(d, const ['lastOrderNumber']);
  final at = dateOrNull(d, const ['lastAt']);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        amount > 0 ? '₹${Fmt.number(amount)}' : 'Delivered',
        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
      ),
      if (productFilter && unitPrice > 0)
        Text('${qty == null ? '' : Fmt.number(qty)} $unit @ ₹${Fmt.number(unitPrice)}', style: muted),
      Text(
        '${orderNo.isNotEmpty ? '$orderNo · ' : ''}${at != null ? DateFormat('dd MMM yyyy').format(at) : _plural(orders, 'order')}',
        style: muted,
      ),
    ],
  );
}

/// Distance / radius tags of a matched location (web `q0`).
List<Widget> _distanceTags(Json loc) => [
  if (loc['distanceKm'] != null)
    _Tag('${loc['distanceKm']} km away${str(loc, const ['distanceBasis']) == 'pincode' ? ' ≈' : ''}', color: _blue),
  if (loc['serviceRadiusKm'] != null) _Tag('${loc['serviceRadiusKm']} km radius', color: _orange),
];

class _Section extends StatelessWidget {
  const _Section(this.title, this.child);
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: c.textSubtle, letterSpacing: 0.4),
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}

class _MapLink extends StatelessWidget {
  const _MapLink(this.label, this.url);
  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: () => _openMap(context, url),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.map_outlined, size: 14, color: c.primary),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.primary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lead / Customer vendor card — the web table's columns stacked.
class _VendorCard extends StatelessWidget {
  const _VendorCard({
    required this.vendor,
    required this.host,
    required this.location,
    required this.productFilter,
    required this.assignedVendor,
    this.onAssign,
  });
  final Json vendor;
  final VendorMatchHost host;
  final String location;
  final bool productFilter;
  final String assignedVendor;
  final Future<void> Function(Json vendor)? onAssign;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vendor;
    final name = str(v, const ['companyName']);
    final logo = str(v, const ['logo', 'image']);
    final rating = numOr(v, const ['rating']);
    final assigned = host == VendorMatchHost.lead && name.isNotEmpty && name == assignedVendor;
    final id = _vendorId(v);
    final muted = AppFonts.panel(size: 12, color: c.textMuted);
    final body = AppFonts.panel(size: 12.5, color: c.textSecondary);
    return PanelCard(
      onTap: id.isEmpty ? null : () => context.push('/staff/vendors/$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (logo.isNotEmpty)
                ClipRRect(borderRadius: BorderRadius.circular(10), child: AppNetworkImage(logo, width: 40, height: 40))
              else
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.actionSoft, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    name.isEmpty ? 'VN' : name.substring(0, math.min(2, name.length)).toUpperCase(),
                    style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.action),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (str(v, const ['gstin']).isNotEmpty) Text('GST: ${str(v, const ['gstin'])}', style: muted),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Tag(str(v, const ['vendorType'], 'Supplier'), color: _purple),
                        ?_deliveredTag(v),
                        if (assigned) _Tag('Assigned', color: _green),
                        if (rating > 0)
                          Text(
                            '★ ${rating.toStringAsFixed(1)}',
                            style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: const Color(0xFFF59E0B)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (host == VendorMatchHost.customer)
                _Tag(
                  str(v, const ['status'], 'Active'),
                  color: switch (str(v, const ['status'])) {
                    'active' || 'accepted' => _green,
                    'warning' => _orange,
                    'blocked' => _red,
                    _ => _grey,
                  },
                ),
            ],
          ),
          _Section(
            productFilter ? 'Last Delivery (Product)' : 'Last Delivery',
            _lastDelivery(context, v, productFilter),
          ),
          _Section('Stock Point Yards (Fulfillment)', _stockPoints(context, v)),
          _Section('Company Head Office', _headOffice(context, v)),
          _Section('Pincode / Location', _pincodes(context, v)),
          _Section('Supplied Products', _products(v)),
          _Section(
            'Contact Details',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(str(v, const ['contactPerson'], '—'), style: body),
                if (str(v, const ['phone']).isNotEmpty || str(v, const ['email']).isNotEmpty)
                  Text(
                    [
                      formatPhone(str(v, const ['phone'])),
                      str(v, const ['email']),
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: muted,
                  ),
                const SizedBox(height: 6),
                ContactActions(phone: str(v, const ['phone']), email: str(v, const ['email'])),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (id.isNotEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => context.push('/staff/vendors/$id'),
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: const Text('View'),
                ),
              if (host == VendorMatchHost.lead && onAssign != null && !assigned)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: c.action, visualDensity: VisualDensity.compact),
                  onPressed: () async {
                    final yes = await confirmAction(
                      context,
                      title: 'Assign Vendor',
                      message: 'Assign "$name" to this lead?',
                      confirmLabel: 'Assign',
                    );
                    if (yes) await onAssign!(v);
                  },
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: const Text('Assign'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stockPoints(BuildContext context, Json v) {
    final c = context.panel;
    final points = asJsonList(v['stockPoints']);
    final matched = matchingStockPoints(location, v);
    final isMatched = matched.isNotEmpty;
    final a = isMatched
        ? matched.first
        : (points.where((p) => p['isPrimary'] == true).firstOrNull ?? points.firstOrNull);
    final name = str(a ?? const {}, const ['location']).isNotEmpty
        ? str(a!, const ['location'])
        : str(v, const ['stockPointLocation'], isMatched ? 'Matched Stock Point' : 'Main Stock Point');
    String pick(String key, String fallbackKey) {
      final own = a == null ? '' : str(a, [key]);
      return own.isNotEmpty ? own : str(v, [fallbackKey]);
    }

    final address = pick('address', 'stockPointAddress');
    final taluk = pick('taluk', 'stockPointTaluk');
    var districtName = a == null ? '' : str(a, const ['district']);
    if (districtName.isEmpty) districtName = str(v, const ['stockPointDistrict']);
    if (districtName.isEmpty && a != null) districtName = str(a, const ['city']);
    final pin = pick('pincode', 'stockPointPincode');
    final mapUrl = pick('addressUrl', 'stockPointAddressUrl');
    final more = points.length > 1 ? points.length - 1 : 0;
    final vendorMap = str(v, const ['locationUrl', 'addressUrl']);
    final radius = str(v, const ['radius']);
    final text = AppFonts.panel(size: 12.5, color: c.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isMatched || a != null)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              isMatched
                  ? const _Tag('Matched Stock Point', color: _green, icon: Icons.check_circle_outline_rounded)
                  : _Tag(
                      a!['isPrimary'] == true ? 'Primary Yard' : 'Stock Point',
                      color: _orange,
                      icon: Icons.warehouse_outlined,
                    ),
              Text(
                name,
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
              ),
            ],
          ),
        const SizedBox(height: 3),
        if (address.isNotEmpty) ...[
          Text(address, style: text),
          if (taluk.isNotEmpty || districtName.isNotEmpty)
            Text(
              [taluk, districtName, pin].where((s) => s.isNotEmpty).join(', '),
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
        ] else
          Text(
            'Company HQ fulfills this region (${str(v, const ['district', 'city'], 'Tamil Nadu')})',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (radius.isNotEmpty && radius != '0') _Tag('$radius km radius', color: _orange),
            if (mapUrl.isNotEmpty)
              _MapLink('Open Yard Map', mapUrl)
            else if (vendorMap.isNotEmpty)
              _MapLink('Vendor Map', vendorMap),
            if (more > 0)
              Tooltip(
                message: [
                  'All Registered Stock Points (${points.length}):',
                  for (var i = 0; i < points.length; i++)
                    '${i + 1}. ${str(points[i], const ['location'], 'Yard #${i + 1}')}'
                        '${points[i]['isPrimary'] == true ? ' ★' : ''} — '
                        '${str(points[i], const ['address', 'district'], 'Tamil Nadu')}'
                        '${str(points[i], const ['district']).isNotEmpty ? ' (${str(points[i], const ['district'])})' : ''}',
                ].join('\n'),
                triggerMode: TooltipTriggerMode.tap,
                child: _Tag('+$more more ${more == 1 ? 'yard' : 'yards'}', color: _blue),
              ),
          ],
        ),
      ],
    );
  }

  Widget _headOffice(BuildContext context, Json v) {
    final c = context.panel;
    final address = str(v, const ['address']);
    final pin = str(v, const ['pincode']);
    final url = str(v, const ['addressUrl']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Tag(str(v, const ['district', 'city'], 'Tamil Nadu'), color: _blue, icon: Icons.location_on_outlined),
            if (url.isNotEmpty) _MapLink('View on Map', url),
          ],
        ),
        if (address.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              '$address${pin.isNotEmpty ? ' - $pin' : ''}',
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
          ),
      ],
    );
  }

  Widget _pincodes(BuildContext context, Json v) {
    final c = context.panel;
    final matchedLocations = asJsonList(v['matchedLocations']);
    final source = matchedLocations.isNotEmpty
        ? matchedLocations
        : [
            ...asJsonList(v['stockPoints']),
            ...asJsonList(v['addresses']),
            ...asJsonList(v['branchAddresses']),
            {
              'location': str(v, const ['stockPointLocation'], 'Main Stock Point'),
              'pincode': str(v, const ['stockPointPincode']),
            },
            {
              'location': 'Head Office',
              'pincode': str(v, const ['pincode']),
            },
          ];
    final seen = <String>{};
    final list = source.where((e) {
      final pin = str(e, const ['pincode']);
      return pin.isNotEmpty && seen.add('$pin|${str(e, const ['location'])}');
    }).toList();
    if (list.isEmpty) {
      return Text('Not provided', style: AppFonts.panel(size: 12, color: c.textMuted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final e in list.take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Wrap(
              spacing: 6,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: str(e, const ['pincode']),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (str(e, const ['location']).isNotEmpty) TextSpan(text: ' · ${str(e, const ['location'])}'),
                    ],
                  ),
                  style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                ),
                ..._distanceTags(e),
              ],
            ),
          ),
        if (list.length > 3) Text('+${list.length - 3} more', style: AppFonts.panel(size: 12, color: c.textMuted)),
      ],
    );
  }

  Widget _products(Json v) {
    final mappings = asJsonList(v['productMappings']);
    final seen = <String>{};
    final names = [
      ...mappings.map((m) => str(m, const ['productName'])),
      for (final s in asJsonList(v['supplyDetails'])) ...[
        str(s, const ['productName']),
        ..._list(s['productNames']).map((e) => '$e'),
      ],
      ...asJsonList(v['productUserAssignments']).map((a) => str(a, const ['productName'])),
      ..._list(v['productNames']).map((e) => '$e'),
      str(v, const ['productName']),
    ].map((s) => s.trim()).where((s) => s.isNotEmpty && seen.add(s)).toList();
    final matchedProducts = _list(v['matchedProducts']).map((e) => '$e');
    if (productFilter && matchedProducts.isNotEmpty) {
      return Wrap(spacing: 4, runSpacing: 4, children: [for (final p in matchedProducts) _Tag(p, color: _green)]);
    }
    if (names.isNotEmpty) {
      return Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final p in names.take(3)) _Tag(p, color: _orange),
          if (names.length > 3)
            Tooltip(
              message: names.skip(3).join(', '),
              triggerMode: TooltipTriggerMode.tap,
              child: _Tag('+${names.length - 3} more', color: _grey),
            ),
        ],
      );
    }
    if (mappings.isNotEmpty) {
      String label(Json m) {
        final n = str(m, const ['productName']);
        if (n.isNotEmpty) return n;
        final sub = str(m, const ['subCategory']);
        return '${str(m, const ['category'])}${sub.isNotEmpty ? ' — $sub' : ''}';
      }

      return Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final m in mappings.take(2)) _Tag(label(m), color: _orange),
          if (mappings.length > 2)
            Tooltip(
              message: mappings.map(label).join(', '),
              triggerMode: TooltipTriggerMode.tap,
              child: _Tag('+${mappings.length - 2} more', color: _grey),
            ),
        ],
      );
    }
    final subs = host == VendorMatchHost.customer
        ? _list(v['productSubCategories']).map((e) => '$e').toList()
        : const <String>[];
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        _Tag(str(v, const ['productCategory', 'primaryCategory'], 'General Supplies'), color: _orange),
        for (final s in subs) _Tag(s, color: _purple),
      ],
    );
  }
}

/// Company "Match Vendor" card — the web table's columns stacked.
class _CompanyVendorCard extends StatelessWidget {
  const _CompanyVendorCard({
    required this.vendor,
    required this.place,
    required this.entity,
    required this.companyProducts,
    required this.productFilter,
    this.onQuote,
  });
  final Json vendor;
  final String place;
  final Json entity;
  final List<Json> companyProducts;
  final bool productFilter;
  final void Function(Json vendor)? onQuote;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vendor;
    final id = _vendorId(v);
    final pin = str(entity, const ['pincode', 'postalCode']);
    final locationMatched = vendorServesLocation(place, v, pin);
    final categoryMatched = vendorMatchesRequirement(companyRequirement(entity, companyProducts), v);
    final points = matchingStockPoints(place, v);
    final matchedLocations = asJsonList(v['matchedLocations']);
    final cats = v['categories'] is List && (v['categories'] as List).isNotEmpty
        ? [
            for (final x in v['categories'] as List) x is Map ? str(asJson(x), const ['name']) : '$x',
          ]
        : [
            str(v, const ['vendorType', 'category'], 'Distributor'),
          ];
    final rating = numOrNull(v, const ['rating']) ?? 0;
    final stars = rating > 0 ? rating : 4.5;
    final phone = str(v, const ['phone', 'mobileNumber']);
    final muted = AppFonts.panel(size: 12, color: c.textMuted);
    return PanelCard(
      onTap: id.isEmpty ? null : () => context.push('/staff/vendors/$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                str(v, const ['companyName', 'vendorName'], 'Supplier'),
                style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
              ?_deliveredTag(v),
              if (v['isVerified'] == true) const _Tag('Verified', color: _green),
            ],
          ),
          _Section(
            'Location & Stock Points',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  str(v, const ['city', 'district'], 'Tamil Nadu'),
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                if (matchedLocations.isNotEmpty)
                  for (final e in matchedLocations.take(3))
                    Wrap(
                      spacing: 6,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'PIN: ${str(e, const ['pincode'])}${str(e, const ['location']).isNotEmpty ? ' · ${str(e, const ['location'])}' : ''}',
                          style: muted,
                        ),
                        ..._distanceTags(e),
                      ],
                    )
                else if (str(v, const ['pincode']).isNotEmpty)
                  Text('PIN: ${str(v, const ['pincode'])}', style: muted),
                if (points.isNotEmpty) Text('${points.length} matching stock point(s)', style: muted),
              ],
            ),
          ),
          _Section(
            productFilter ? 'Last Delivery (Product)' : 'Last Delivery',
            _lastDelivery(context, v, productFilter),
          ),
          if (locationMatched || categoryMatched)
            _Section(
              'Match',
              Wrap(
                spacing: 4,
                children: [
                  if (locationMatched) const _Tag('Location', color: _blue),
                  if (categoryMatched) const _Tag('Products', color: _purple),
                ],
              ),
            ),
          _Section(
            'Categories',
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final x in cats.take(3)) _Tag(x, color: _cyan),
                if (cats.length > 3) _Tag('+${cats.length - 3}', color: _grey),
              ],
            ),
          ),
          _Section(
            'Rating',
            Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  Icon(
                    stars >= i
                        ? Icons.star_rounded
                        : (stars >= i - 0.5 ? Icons.star_half_rounded : Icons.star_border_rounded),
                    size: 18,
                    color: const Color(0xFFF59E0B),
                  ),
              ],
            ),
          ),
          _Section(
            'Contact',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  phone.isEmpty ? '—' : formatPhone(phone),
                  style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                ),
                if (str(v, const ['email']).isNotEmpty) Text(str(v, const ['email']), style: muted),
                const SizedBox(height: 6),
                ContactActions(phone: phone, email: str(v, const ['email'])),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (id.isNotEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () => context.push('/staff/vendors/$id'),
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: const Text('View'),
                ),
              if (onQuote != null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: c.action, visualDensity: VisualDensity.compact),
                  onPressed: () => onQuote!(v),
                  icon: const Icon(Icons.request_quote_outlined, size: 16),
                  label: const Text('Quote'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
