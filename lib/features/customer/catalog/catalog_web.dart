import 'dart:convert';

import '../../../core/utils/json.dart';
import '../../../data/models/catalog.dart';

/// Catalogue logic of the website's products page (`Dye`), category page
/// (`Vw`) and sub-category page (`zw`), ported from the live bundle.

/// `nc()` — slug used by the products page and its links.
String ncSlug(String value) => value
    .toLowerCase()
    .replaceAll('&', '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'(^-|-$)'), '');

/// `Bw()` / `Iw()` — slug used by the category and sub-category pages.
String iwSlug(String value) => value
    .toLowerCase()
    .trim()
    .replaceAll(RegExp(r'\s+'), '-')
    .replaceAll(RegExp(r'[^\w-]+'), '')
    .replaceAll(RegExp(r'--+'), '-');

/// `` `${slug}`.replace(/-/g,' ').replace(/\b\w/g, c => c.toUpperCase()) ``.
String titleFromSlug(String slug) => slug
    .replaceAll('-', ' ')
    .replaceAllMapped(RegExp(r'\b\w'), (m) => m[0]!.toUpperCase());

int _localeCompare(String a, String b) {
  final c = a.toLowerCase().compareTo(b.toLowerCase());
  return c != 0 ? c : a.compareTo(b);
}

num _n(dynamic v) => v is num ? v : (num.tryParse('${v ?? ''}'.trim()) ?? 0);

Json _optionRates(Json raw) {
  final r = raw['optionRates'];
  if (r is String) {
    try {
      return asJson(jsonDecode(r));
    } catch (_) {
      return {};
    }
  }
  return asJson(r);
}

/// The product's category as the products page names it.
String webCategory(Product p) {
  final pc = p.raw['productCategory'];
  if (pc is String) return pc;
  final c = p.raw['category'];
  if (c is Map) return str(asJson(c), const ['Title', 'name']);
  return c is String && c.isNotEmpty ? c : 'General';
}

String webSubCategory(Product p) => str(p.raw, const ['subCategory', 'productType']).trim();

/// `subCategory || subcategory || subCategoryName || productType` (category pages).
String pageSubCategory(Product p) =>
    str(p.raw, const ['subCategory', 'subcategory', 'subCategoryName', 'productType']).trim();

/// Price as the products page maps it: `originalRate ?? (price || 0)`.
num webPrice(Product p) => _n(p.raw.containsKey('originalRate') ? p.raw['originalRate'] : p.raw['price']);

/// MRP as the products page maps it: `mrpRate ?? (mrp || price)`.
num webMrp(Product p) {
  if (p.raw.containsKey('mrpRate')) return _n(p.raw['mrpRate']);
  final m = _n(p.raw['mrp']);
  return m != 0 ? m : webPrice(p);
}

/// The products page's spec object: specificationFields name → value, else
/// specifications (array or object), else specs.
Map<String, dynamic> webSpecs(Product p) {
  final fields = p.raw['specificationFields'];
  final specs = p.raw['specifications'];
  final out = <String, dynamic>{};
  if (fields is List) {
    for (final f in fields.whereType<Map>()) {
      final n = f['name'];
      if (n != null && '$n'.isNotEmpty) out['$n'] = f['value'];
    }
  } else if (specs is List) {
    for (final f in specs.whereType<Map>()) {
      final n = f['fieldName'] ?? f['fieldKey'] ?? f['name'];
      if (n != null && '$n'.isNotEmpty) out['$n'] = f['value'];
    }
  } else if (specs is Map) {
    out.addAll(asJson(specs));
  } else if (p.raw['specs'] is Map) {
    out.addAll(asJson(p.raw['specs']));
  }
  return out;
}

String _js(dynamic v) => v is List ? v.map(_js).join(',') : (v == null ? 'null' : '$v');

/// Search of the products page: every term must appear in name, brand,
/// category, sub-category, description, SKU, unit or a "key value" spec.
bool matchesSearch(Product p, String query) {
  final terms = query.trim().toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (terms.isEmpty) return true;
  final specs = webSpecs(p).entries.map((e) => '${e.key} ${_js(e.value)}').join(' ');
  final text = [
    str(p.raw, const ['productName', 'name'], 'Product'),
    str(p.raw, const ['brand']),
    webCategory(p),
    webSubCategory(p),
    str(p.raw, const ['description']),
    str(p.raw, const ['productCode', 'sku']),
    str(p.raw, const ['unit'], 'Per Piece'),
    specs,
  ].join(' ').toLowerCase();
  return terms.every(text.contains);
}

/// Sort options of the products page (`_ye`) and sub-category page (`Rw`).
const productsPageSorts = [
  ('relevance', 'Relevance'),
  ('price-asc', 'Price: Low to High'),
  ('price-desc', 'Price: High to Low'),
  ('name-asc', 'Product Name (A - Z)'),
];
const subCategorySorts = [...productsPageSorts, ('discount', 'Highest Discount')];

/// `vye()` / zw's switch.
List<Product> sortProducts(List<Product> list, String sort, {num Function(Product)? price, num Function(Product)? mrp}) {
  final pr = price ?? webPrice;
  final out = [...list];
  switch (sort) {
    case 'price-asc':
      out.sort((a, b) => pr(a).compareTo(pr(b)));
    case 'price-desc':
      out.sort((a, b) => pr(b).compareTo(pr(a)));
    case 'name-asc':
      out.sort((a, b) => _localeCompare(a.name, b.name));
    case 'discount':
      final m = mrp ?? webMrp;
      double off(Product p) => m(p) > pr(p) && m(p) != 0 ? ((m(p) - pr(p)) / m(p)).toDouble() : 0;
      out.sort((a, b) => off(b).compareTo(off(a)));
  }
  return out;
}

/// Base price plus every positive Brand + Grade and numeric option rate.
List<num> allPrices(Product p, {bool skipDeleted = false}) {
  final rates = _optionRates(p.raw);
  final deleted = <String>{
    if (rates['_deletedCombinations'] is List)
      for (final d in rates['_deletedCombinations'] as List) '$d'.toLowerCase().trim(),
  };
  final out = <num>[];
  final combos = rates['_brandGradeCombinations'];
  if (combos is List) {
    for (final c in combos.whereType<Map>()) {
      final b = '${c['brand'] ?? ''}'.toLowerCase().trim(), g = '${c['grade'] ?? ''}'.toLowerCase().trim();
      if (skipDeleted && (deleted.contains('$b::$g') || deleted.contains('$b + $g'))) continue;
      final price = _n(c['price']);
      if (price > 0) out.add(price);
    }
  }
  rates.forEach((k, v) {
    if (k.startsWith('_') || k.endsWith('::mrp') || v is! num || !v.isFinite || v <= 0) return;
    if (skipDeleted && deleted.contains(k.toLowerCase().trim())) return;
    out.add(v);
  });
  return out;
}

/// A product card of the products page (`Cye` fed by `w`).
class SearchCardData {
  SearchCardData(this.product, this.image, this.minPrice, this.maxPrice);
  final Product product;
  final String? image;
  final num minPrice;
  final num maxPrice;
  bool get hasRange => minPrice != maxPrice;

  /// `O ? `₹${E} – ₹${D}` : formatted(E)` — the range prints raw numbers.
  String priceLabel(String Function(num) currency) =>
      hasRange ? '₹${_plain(minPrice)} – ₹${_plain(maxPrice)}' : currency(minPrice);

  /// `mrp > price ? round((mrp - price) / mrp * 100) : 0`.
  int get discount {
    final m = webMrp(product), pr = webPrice(product);
    return m != 0 && m > pr ? ((m - pr) / m * 100).round() : 0;
  }

  String get label {
    final brand = str(product.raw, const ['brand']);
    if (brand.isNotEmpty) return brand;
    final c = webCategory(product);
    return c.isNotEmpty ? c : 'RPC Product';
  }

  /// The "Calculate" shortcut shows for cement / steel / sand / brick … products.
  bool get showCalculate {
    final c = webCategory(product).toLowerCase(), n = product.name.toLowerCase();
    return const ['cement', 'steel', 'rebar', 'metal', 'sand', 'brick', 'block', 'paint', 'chemical'].any(c.contains) ||
        const ['cement', 'tmt', 'steel', 'brick', 'block', 'sand'].any(n.contains);
  }
}

String _plain(num v) => v == v.truncate() ? v.truncate().toString() : v.toString();

/// Category image by lower-cased name and by slug, from /product-categories.
Map<String, String> categoryImages(List<ProductCategory> categories) {
  final out = <String, String>{};
  for (final c in categories) {
    final name = str(c.raw, const ['Title', 'title', 'name']).trim().toLowerCase();
    final img = _categoryImage(c.raw);
    if (name.isNotEmpty && img != null) {
      out[name] = img;
      out[ncSlug(name)] = img;
    }
  }
  return out;
}

String? _categoryImage(Json c) {
  final s = str(c, const ['categoryImage.url', 'image.url']);
  if (s.isNotEmpty) return s;
  if (c['categoryImage'] is String && (c['categoryImage'] as String).isNotEmpty) return c['categoryImage'] as String;
  if (c['image'] is String && (c['image'] as String).isNotEmpty) return c['image'] as String;
  return null;
}

/// Filtered, sorted products → one card each (the page's `w` with filters on).
List<SearchCardData> searchCards(List<Product> products, Map<String, String> catImages) {
  return [
    for (final p in products)
      () {
        final key = ncSlug(webCategory(p).isEmpty ? 'general' : webCategory(p));
        final prices = [webPrice(p), ...allPrices(p)].where((v) => v > 0).toList();
        final min = prices.isEmpty ? webPrice(p) : prices.reduce((a, b) => a < b ? a : b);
        final max = prices.isEmpty ? webPrice(p) : prices.reduce((a, b) => a > b ? a : b);
        final image = catImages[key] ?? catImages[webCategory(p).toLowerCase().trim()] ?? p.image;
        return SearchCardData(p, image, min, max);
      }(),
  ];
}

/// A card of "Browse Product Categories".
class BrowseCategory {
  BrowseCategory({required this.name, required this.slug, required this.image, required this.count, required this.min, required this.max});
  final String name;
  final String slug;
  final String? image;
  final int count;
  final num min;
  final num max;

  /// `s > 0 ? (s === c ? ₹s : From ₹s) : "N Products available"`.
  String get priceLabel {
    if (min > 0) return min == max ? '₹${_locale(min)}' : 'From ₹${_locale(min)}';
    return '$count ${count == 1 ? 'Product available' : 'Products available'}';
  }
}

String _locale(num v) {
  final s = _plain(v);
  final parts = s.split('.');
  var whole = parts[0];
  final neg = whole.startsWith('-');
  if (neg) whole = whole.substring(1);
  if (whole.length > 3) {
    final last3 = whole.substring(whole.length - 3);
    var rest = whole.substring(0, whole.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    whole = '${groups.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$whole${parts.length > 1 ? '.${parts[1]}' : ''}';
}

bool _inCategory(Product p, String slug, String name) {
  final c = webCategory(p);
  return ncSlug(c) == slug || c.toLowerCase().trim() == name.toLowerCase().trim();
}

/// `y` filtered to categories with products: /product-categories records
/// first (in API order), then categories only found on products, by name.
List<BrowseCategory> browseCategories(List<ProductCategory> categories, List<Product> products) {
  final map = <String, ({String name, String? image, bool persisted})>{};
  for (final c in categories) {
    final name = str(c.raw, const ['Title', 'title', 'name']).trim();
    if (name.isEmpty) continue;
    final slug = ncSlug(name);
    final img = _categoryImage(c.raw);
    final id = str(c.raw, const ['_id']);
    final persisted = id.isNotEmpty && !id.startsWith('prod-cat-');
    final existing = map[slug];
    if (existing == null) {
      map[slug] = (name: name, image: img, persisted: persisted);
    } else if (existing.image == null && img != null) {
      map[slug] = (name: existing.name, image: img, persisted: existing.persisted);
    }
  }
  for (final p in products) {
    final name = webCategory(p).trim();
    if (name.isEmpty) continue;
    final slug = ncSlug(name);
    final existing = map[slug];
    if (existing == null) {
      map[slug] = (name: name, image: p.image, persisted: false);
    } else if (existing.image == null && p.image != null) {
      map[slug] = (name: existing.name, image: p.image, persisted: existing.persisted);
    }
  }
  final entries = map.entries.toList();
  final ordered = [
    ...entries.where((e) => e.value.persisted),
    ...(entries.where((e) => !e.value.persisted).toList()..sort((a, b) => _localeCompare(a.value.name, b.value.name))),
  ];
  final out = <BrowseCategory>[];
  for (final e in ordered) {
    final items = products.where((p) => _inCategory(p, e.key, e.value.name)).toList();
    if (items.isEmpty) continue;
    final prices = <num>[
      for (final p in items) ...[
        if (webPrice(p) > 0) webPrice(p),
        ...allPrices(p),
      ],
    ];
    out.add(BrowseCategory(
      name: e.value.name,
      slug: e.key,
      image: e.value.image ?? items.first.image,
      count: items.length,
      min: prices.isEmpty ? 0 : prices.reduce((a, b) => a < b ? a : b),
      max: prices.isEmpty ? 0 : prices.reduce((a, b) => a > b ? a : b),
    ));
  }
  return out;
}

// ── Category (Vw) and sub-category (zw) pages ────────────────────────────────

class SubCategoryEntry {
  SubCategoryEntry(this.name, this.slug, this.image);
  final String name;
  final String slug;
  String? image;
  int count = 0;
}

/// The category record matching a slug (`slug || Iw(title)` equals it).
ProductCategory? findCategory(List<ProductCategory> categories, String slug) {
  final s = iwSlug(slug);
  for (final c in categories) {
    final t = str(c.raw, const ['Title', 'title', 'name']).trim();
    final own = str(c.raw, const ['slug']);
    if ((own.isNotEmpty ? own : iwSlug(t)) == s || iwSlug(t) == s) return c;
  }
  return null;
}

String categoryTitle(ProductCategory? c) => c == null ? '' : str(c.raw, const ['Title', 'title', 'name']).trim();

/// Active products of a category (by `Iw` slug, or the record's name on zw).
List<Product> categoryProducts(List<Product> all, String slug, ProductCategory? record, {bool matchName = false}) {
  final s = iwSlug(slug);
  final title = categoryTitle(record).toLowerCase();
  return all.where((p) {
    if (p.raw['isActive'] == false) return false;
    final c = str(p.raw, const ['category', 'productCategory']);
    return iwSlug(c) == s || (matchName && record != null && c.toLowerCase().trim() == title);
  }).toList();
}

/// Sub-categories: configured ones (by `order`), then ones found on products,
/// each with its product count.
List<SubCategoryEntry> subCategoryEntries(ProductCategory? record, List<Product> products) {
  final map = <String, SubCategoryEntry>{};
  final subs = record?.raw['subcategories'];
  if (subs is List) {
    final indexed = [for (var i = 0; i < subs.length; i++) (subs[i], i)];
    num order((dynamic, int) e) => e.$1 is Map && asJson(e.$1)['order'] is num ? asJson(e.$1)['order'] as num : e.$2;
    indexed.sort((a, b) {
      final c = order(a).compareTo(order(b));
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    for (final (s, _) in indexed) {
      final name = s is String ? s : (s is Map ? str(asJson(s), const ['name', 'title']).trim() : '');
      if (name.isEmpty) continue;
      final img = s is Map ? (str(asJson(s), const ['image.url', 'image'])) : '';
      map[iwSlug(name)] = SubCategoryEntry(name, iwSlug(name), img.isEmpty ? null : img);
    }
  }
  for (final p in products) {
    final n = pageSubCategory(p);
    if (n.isEmpty) continue;
    final slug = iwSlug(n);
    final existing = map[slug];
    if (existing == null) {
      map[slug] = SubCategoryEntry(n, slug, p.image);
    } else {
      existing.image ??= p.image;
    }
  }
  for (final e in map.values) {
    e.count = products.where((p) {
      final n = pageSubCategory(p);
      return iwSlug(n) == e.slug || n.toLowerCase() == e.name.toLowerCase();
    }).length;
  }
  return map.values.toList();
}

/// zw's brand options.
List<String> brandOptions(List<Product> products) =>
    {for (final p in products) if (str(p.raw, const ['brand']).isNotEmpty) str(p.raw, const ['brand'])}.toList()..sort();

dynamic _specSource(Product p) => p.raw['specificationFields'] ?? p.raw['specifications'] ?? p.raw['specs'];

/// zw's grade options: product grades and the values of specs named "grade".
List<String> gradeOptions(List<Product> products) {
  final out = <String>{};
  for (final p in products) {
    final g = str(p.raw, const ['grade']);
    if (g.isNotEmpty) out.add(g);
    final s = _specSource(p);
    if (s is List) {
      for (final f in s.whereType<Map>()) {
        final name = '${f['name'] ?? f['fieldName'] ?? ''}'.toLowerCase();
        final v = f['value'];
        if (name.contains('grade') && v != null && '$v'.isNotEmpty) out.add(_js(v).trim());
      }
    } else if (s is Map) {
      s.forEach((k, v) {
        if ('$k'.toLowerCase().contains('grade') && v != null && '$v'.isNotEmpty && v != false) out.add(_js(v).trim());
      });
    }
  }
  return out.toList()..sort();
}

/// zw's list: search (name, brand, code, description), brand, grade, sort.
List<Product> filterSubCategoryProducts(
  List<Product> products, {
  String search = '',
  String brand = 'all',
  String grade = 'all',
  String sort = 'relevance',
}) {
  var list = [...products];
  final q = search.toLowerCase().trim();
  if (q.isNotEmpty) {
    list = list.where((p) {
      return [
        str(p.raw, const ['name', 'productName']),
        str(p.raw, const ['brand']),
        str(p.raw, const ['productCode', 'sku']),
        str(p.raw, const ['description']),
      ].any((t) => t.toLowerCase().contains(q));
    }).toList();
  }
  if (brand != 'all') list = list.where((p) => str(p.raw, const ['brand']).toLowerCase() == brand.toLowerCase()).toList();
  if (grade != 'all') {
    final g = grade.toLowerCase();
    list = list.where((p) {
      if (str(p.raw, const ['grade']).toLowerCase() == g) return true;
      final s = _specSource(p);
      if (s is List) return s.whereType<Map>().any((f) => _js(f['value'] ?? '').toLowerCase() == g);
      if (s is Map) return s.values.any((v) => _js(v).toLowerCase() == g);
      return false;
    }).toList();
  }
  return sortProducts(list, sort, price: zwPrice, mrp: zwMrp);
}

/// zw reads the raw `price` / `mrp` fields.
num zwPrice(Product p) => _n(p.raw['price']);
num zwMrp(Product p) {
  final m = _n(p.raw['mrp']);
  return m != 0 ? m : zwPrice(p);
}

/// Product specs as the cart keeps them for the RFQ (`specifications || specs`).
Map<String, String> listingSpecs(Product p) {
  final s = p.raw['specifications'] ?? p.raw['specs'];
  if (s is! Map) return const {};
  return {for (final e in asJson(s).entries) e.key: _js(e.value)};
}
