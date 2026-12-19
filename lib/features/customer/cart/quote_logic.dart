import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/quote_cart.dart';

/// Logic of the website's cart (`Aye`), RFQ page (`Ibe`) and bulk quotation
/// modal (`qS`), ported from the live bundle so the app sends and shows the
/// same values.

// ── Cart (Aye / Oye) ─────────────────────────────────────────────────────────

/// `s` and `c` in Aye: subtotal = Σ price·qty, savings = Σ (mrp ? (mrp-price)·qty : 0).
({num subtotal, num savings}) cartTotals(List<CartItem> items) {
  num subtotal = 0, savings = 0;
  for (final i in items) {
    subtotal += i.price * i.quantity;
    savings += lineSavings(i);
  }
  return (subtotal: subtotal, savings: savings);
}

/// `a` in Oye: `e.mrp ? (e.mrp - e.price) * e.quantity : 0`.
num lineSavings(CartItem i) => i.mrp != 0 ? (i.mrp - i.price) * i.quantity : 0;

/// "Quote Specs:" text of a cart line: `specsSummary || entries(quoteSpecs).filter(v).map('k: v').join(' • ')`.
String quoteSpecsText(CartItem i) => i.specsSummary.isNotEmpty
    ? i.specsSummary
    : i.selection.entries.where((e) => e.value.isNotEmpty).map((e) => '${e.key}: ${e.value}').join(' • ');

/// An RFQ item's `specs` text: the line's specs object as `k: v | …`, else its
/// specsSummary, else ''.
String rfqItemSpecs(CartItem i) =>
    i.specs != null ? i.specs!.entries.map((e) => '${e.key}: ${e.value}').join(' | ') : i.specsSummary;

/// An RFQ item's `quoteSpecs`: the line's specs object, else its quote options.
Map<String, String> rfqItemQuoteSpecs(CartItem i) => i.specs ?? i.selection;

// ── RFQ page (Ibe) ───────────────────────────────────────────────────────────

/// `RS()` — maps a free-text location to a Tamil Nadu district.
String normalizeRfqLocation(String? value) {
  if (value == null || value.isEmpty) return '';
  final t = value.toLowerCase().trim();
  if (t.contains('trichy') || t.contains('tiruchi')) return 'Tiruchirappalli';
  if (t.contains('tuticorin')) return 'Thoothukudi';
  if (t.contains('ooty') || t.contains('nilgiri')) return 'Nilgiris';
  if (t.contains('trivellore')) return 'Tiruvallur';
  if (t.contains('kanyakumari') || t.contains('cape comorin')) return 'Kanyakumari';
  if (t.contains('tirupur') || t.contains('tiruppur')) return 'Tiruppur';
  if (t.contains('villupuram') || t.contains('viluppuram')) return 'Viluppuram';
  if (t.contains('nellai')) return 'Tirunelveli';
  if (t.contains('kanchi')) return 'Kanchipuram';
  if (t.contains('tanjore')) return 'Thanjavur';
  if (t.contains('tirupathur') || t.contains('tirupattur')) return 'Tirupathur';
  if (t.contains('madras')) return 'Chennai';
  for (final d in tamilNaduDistricts) {
    if (t.contains(d.toLowerCase())) return d;
  }
  return value.trim();
}

/// Initial "Location Mapping" of the RFQ form: `PS.includes(RS(loc)) ? RS(loc) : loc`.
String initialRfqLocation(String? userLocation) {
  final raw = userLocation ?? '';
  final n = normalizeRfqLocation(raw);
  return tamilNaduDistricts.contains(n) ? n : raw;
}

bool _filled(String? v) => v != null && v.trim().isNotEmpty;

/// `Pbe` rules run through `Nbe`: field → first failing message.
Map<String, String> validateRfqForm({
  required String name,
  required String phone,
  required String location,
  required String doorNo,
}) {
  final errors = <String, String>{};
  if (!_filled(name)) errors['name'] = 'This field is required';
  if (!_filled(phone)) {
    errors['phone'] = 'This field is required';
  } else if (!RegExp(r'^[+]?[\d\s-]{10,15}$').hasMatch(phone)) {
    errors['phone'] = 'Enter a valid phone number';
  }
  if (!_filled(location)) errors['locationMapping'] = 'Please select your location';
  if (!_filled(doorNo)) errors['doorNo'] = 'Delivery address / site location is required';
  return errors;
}

/// Body of `createRfq` sent by Ibe's submit handler.
Json singleRfqBody({
  required List<CartItem> items,
  required String name,
  required String phone,
  required String email,
  required String location,
  required String doorNo,
  required String notes,
}) {
  return {
    'customerName': name,
    'phone': phone,
    'email': email,
    'location': location,
    'deliveryAddress': doorNo,
    'notes': notes,
    'paymentMode': 'Pending',
    'paymentStatus': 'Pending',
    'items': [
      for (final i in items)
        {
          'productId': i.id.isNotEmpty ? i.id : i.productId,
          'name': i.name,
          'price': i.price,
          'quantity': i.quantity == 0 ? 1 : i.quantity,
          'unit': i.unit.isEmpty ? 'unit' : i.unit,
          'specs': rfqItemSpecs(i),
          'quoteSpecs': rfqItemQuoteSpecs(i),
          'image': i.image ?? '',
        },
    ],
    'subtotal': cartTotals(items).subtotal,
    'quotationType': 'single',
  };
}

/// POST /rfqs and return `res.rfq || res.data || res`.
Future<Json> submitRfq(ApiClient api, Json body) async {
  final res = asJson(await api.post('/rfqs', body: body));
  if (res['rfq'] is Map) return asJson(res['rfq']);
  if (res['data'] is Map) return asJson(res['data']);
  return res;
}

// ── Bulk quotation modal (qS) ────────────────────────────────────────────────

/// `vve` — Unit of Measurement options.
const bulkUnits = ['Tons', 'Bags', 'Pieces', 'Sq.Ft', 'Loads', 'Boxes', 'Meters', 'Kg'];

const bulkCustomType = '__CUSTOM__';

/// `bve()` — matches a saved location to a district (exact, contained, containing).
String bulkLocationMatch(String? value) {
  final t = (value ?? '').trim();
  if (t.isEmpty) return '';
  final n = t.toLowerCase();
  for (final d in tamilNaduDistricts) {
    if (d.toLowerCase() == n) return d;
  }
  for (final d in tamilNaduDistricts) {
    if (n.contains(d.toLowerCase())) return d;
  }
  for (final d in tamilNaduDistricts) {
    if (d.toLowerCase().contains(n)) return d;
  }
  return t;
}

/// Initial "Delivery Location / City": `user.district || user.location`, matched by bve.
String initialBulkLocation(Json user) {
  final e = str(user, const ['district']).isNotEmpty ? str(user, const ['district']) : str(user, const ['location']);
  final t = bulkLocationMatch(e);
  return tamilNaduDistricts.contains(t) ? t : e;
}

int _localeCompare(String a, String b) {
  final c = a.toLowerCase().compareTo(b.toLowerCase());
  return c != 0 ? c : a.compareTo(b);
}

class BulkCategory {
  BulkCategory(this.name, this.subcategories);
  final String name;
  final List<String> subcategories;
}

String _productCategoryName(Json p, String fallback) {
  final pc = p['productCategory'];
  if (pc is String) return pc.trim();
  final c = p['category'];
  if (c is Map) return str(asJson(c), const ['Title', 'name']).trim();
  if (c is String) return c.trim();
  return fallback;
}

String _productSub(Json p) => str(p, const ['subCategory', 'subcategory', 'subCategoryName', 'productType']).trim();

/// `u` in qS: categories (from /product-categories, then product categories),
/// each with its sorted sub-categories, sorted by name.
List<BulkCategory> bulkCategories(List<Json> categories, List<Json> products) {
  final map = <String, (String, Set<String>)>{};
  for (final c in categories) {
    final n = str(c, const ['name', 'title', 'Title']).trim();
    if (n.isEmpty) continue;
    final entry = map.putIfAbsent(n.toLowerCase(), () => (n, <String>{}));
    final subs = c['subcategories'] ?? c['subCategories'];
    if (subs is List) {
      for (final s in subs) {
        final t = s is String ? s.trim() : (s is Map ? str(asJson(s), const ['name', 'title']).trim() : '');
        if (t.isNotEmpty) entry.$2.add(t);
      }
    }
  }
  for (final p in products) {
    final n = _productCategoryName(p, '');
    if (n.isEmpty) continue;
    final entry = map.putIfAbsent(n.toLowerCase(), () => (n, <String>{}));
    final sub = _productSub(p);
    if (sub.isNotEmpty) entry.$2.add(sub);
  }
  final out = [for (final e in map.values) BulkCategory(e.$1, e.$2.toList()..sort(_localeCompare))];
  out.sort((a, b) => _localeCompare(a.name, b.name));
  return out;
}

class BulkProduct {
  BulkProduct({
    required this.id,
    required this.name,
    required this.category,
    required this.subCategory,
    required this.brand,
    required this.grade,
    required this.unit,
    required this.price,
    required this.availableTypes,
    required this.variantRateMap,
  });

  final String id;
  final String name;
  final String category;
  final String subCategory;
  final String brand;
  final String grade;
  final String unit;
  final num price;
  final List<String> availableTypes;
  final Map<String, num> variantRateMap;

  /// Select label: `${name} ${brand ? `(${brand})` : ''} ${sub ? `[${sub}]` : ''}`.
  String get optionLabel => '$name ${brand.isNotEmpty ? '($brand)' : ''} ${subCategory.isNotEmpty ? '[$subCategory]' : ''}';
}

num _jsNumber(dynamic v) {
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  if (v == null) return 0;
  return num.tryParse(v.toString().trim()) ?? double.nan;
}

String _jsText(dynamic v) => v is List ? v.join(',') : '$v';

/// `f` in qS: one entry per product with its type/grade/variant list and rates.
List<BulkProduct> bulkProducts(List<Json> products, List<BulkCategory> categories) {
  return [
    for (final e in products) _bulkProduct(e, categories),
  ];
}

BulkProduct _bulkProduct(Json e, List<BulkCategory> categories) {
  final t = _productCategoryName(e, 'General');
  final match = categories.where((c) => c.name.toLowerCase() == t.toLowerCase()).firstOrNull;
  final category = match?.name ?? (t.isEmpty ? 'General' : t);
  final sub = _productSub(e);
  final name = str(e, const ['productName', 'name'], 'Material');
  final o = _jsNumber(e.containsKey('originalRate') ? e['originalRate'] : (e['price'] ?? 0));
  final rates = <String, num>{};
  final types = <String>{};
  final optionRates = e['optionRates'];
  if (optionRates is Map) {
    final combos = optionRates['_brandGradeCombinations'];
    if (combos is List) {
      for (final raw in combos.whereType<Map>()) {
        final c = asJson(raw);
        final b = str(c, const ['brand']).trim(), g = str(c, const ['grade']).trim();
        final label = (b.isNotEmpty && g.isNotEmpty) ? '$b - $g' : (b.isNotEmpty ? b : g);
        if (label.isEmpty) continue;
        types.add(label);
        final price = _jsNumber(c['price']);
        if (c['price'] != null && price > 0) rates[label] = price;
      }
    }
    optionRates.forEach((k, v) {
      final key = k.toString();
      if (key.startsWith('_') || key.contains('::mrp')) return;
      final n = key.replaceAll('::', ' - ').replaceAll('+', '-').trim();
      if (n.isEmpty) return;
      types.add(n);
      if (v is Map && v.containsKey('price')) {
        rates[n] = _jsNumber(v['price']);
      } else if (v is! Map && v is! List && !(v is String && v.trim().isEmpty)) {
        final num value = _jsNumber(v);
        if (!value.isNaN) rates[n] = value;
      }
    });
  }
  final grade = str(e, const ['grade']).trim();
  if (grade.isNotEmpty) types.add(grade);
  final brand = str(e, const ['brand']).trim();
  if (brand.isNotEmpty) types.add('Brand: $brand');
  if (sub.isNotEmpty) types.add(sub);
  final fields = e['specificationFields'];
  final specs = e['specifications'];
  if (fields is List) {
    for (final f in fields.whereType<Map>()) {
      final n = f['name'], v = f['value'];
      if (n != null && '$n'.isNotEmpty && v != null && _jsText(v).isNotEmpty) types.add('$n: ${_jsText(v)}');
    }
  } else if (specs is List) {
    for (final f in specs.whereType<Map>()) {
      final n = f['fieldName'] ?? f['fieldKey'] ?? f['name'];
      final v = f['value'];
      if (n != null && '$n'.isNotEmpty && v != null && _jsText(v).isNotEmpty) types.add('$n: ${_jsText(v)}');
    }
  }
  return BulkProduct(
    id: str(e, const ['_id', 'id']),
    name: name,
    category: category,
    subCategory: sub,
    brand: str(e, const ['brand']),
    grade: str(e, const ['grade']),
    unit: str(e, const ['unit'], 'Units'),
    price: o.isNaN ? 0 : o,
    availableTypes: types.toList(),
    variantRateMap: rates,
  );
}

/// `ce` in qS: products of the chosen category (and sub-category, when set).
List<BulkProduct> bulkProductsFor(List<BulkProduct> all, String category, String subCategory) {
  if (category.isEmpty) return all;
  return all.where((p) {
    if (p.category.toLowerCase() != category.toLowerCase()) return false;
    return subCategory.isEmpty ? true : p.subCategory.toLowerCase() == subCategory.toLowerCase();
  }).toList();
}

/// `ue` in qS: the variant's rate when it has one, else the product price.
num bulkUnitRate(BulkProduct? p, String type) {
  if (p == null) return 0;
  final r = p.variantRateMap[type];
  if (type.isNotEmpty && r != null && r != 0 && !r.isNaN) return r;
  return p.price;
}

/// `R()` in qS — field → message.
Map<String, String> validateBulkForm({
  required String category,
  required String productId,
  required String quantity,
  required String name,
  required String phone,
  required String location,
  required String doorNo,
}) {
  final errors = <String, String>{};
  if (category.isEmpty) errors['selectedCategory'] = 'Please select a product category';
  if (productId.isEmpty) errors['selectedProductId'] = 'Please select a product';
  final q = num.tryParse(quantity.trim());
  if (quantity.trim().isEmpty || q == null || q <= 0) errors['quantity'] = 'Please enter a valid bulk quantity';
  if (name.trim().isEmpty) errors['customerName'] = 'Full name is required';
  final digits = phone.trim().replaceAll(RegExp(r'\D'), '');
  final last10 = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  if (phone.trim().isEmpty) {
    errors['phone'] = 'Phone number is required';
  } else if (!RegExp(r'^[6-9]\d{9}$').hasMatch(last10)) {
    errors['phone'] = 'Please enter a valid 10-digit mobile number';
  }
  if (location.isEmpty) errors['locationMapping'] = 'Please select your location / city';
  if (doorNo.trim().isEmpty) errors['doorNo'] = 'Delivery address or site location is required';
  return errors;
}

/// The specs text sent for the bulk line.
String bulkSpecs(String type, String custom, BulkProduct? p) {
  if (type == bulkCustomType) return custom.trim().isEmpty ? 'Custom Specification' : custom.trim();
  if (type.isNotEmpty) return type;
  return (p != null && p.grade.isNotEmpty) ? 'Grade: ${p.grade}' : 'Standard Bulk Specification';
}

/// Body of `createRfq` sent by the bulk quotation modal.
Json bulkRfqBody({
  required BulkProduct? product,
  required String category,
  required String subCategory,
  required String type,
  required String custom,
  required num quantity,
  required String unit,
  required String name,
  required String phone,
  required String email,
  required String location,
  required String doorNo,
  required String notes,
}) {
  final rate = bulkUnitRate(product, type);
  final sub = subCategory.isNotEmpty ? subCategory : (product?.subCategory ?? '');
  final unitText = unit.isNotEmpty ? unit : (product?.unit ?? 'Units');
  return {
    'customerName': name.trim(),
    'phone': phone.trim(),
    'email': email.trim(),
    'location': location,
    'district': location,
    'deliveryDistrict': location,
    'deliveryAddress': doorNo.trim(),
    'notes': notes.trim().isNotEmpty ? '[Bulk Quotation Request] ${notes.trim()}' : '[Bulk Quotation Request]',
    'items': [
      {
        'name': product?.name ?? 'Bulk Order Material',
        'category': category,
        if (sub.isNotEmpty) 'subCategory': sub,
        'specs': bulkSpecs(type, custom, product),
        'quantity': quantity,
        'unit': unitText,
        'price': rate,
        if (product != null && product.id.isNotEmpty) 'productId': product.id,
      },
    ],
    'subtotal': rate * quantity,
    'quotationType': 'bulk',
    'paymentMode': 'Pending',
    'paymentStatus': 'Pending',
  };
}
