import 'dart:convert';

import '../../core/utils/json.dart';

/// slugify() from the web: lowercase, drop "&", non-alphanumerics → "-".
String slugify(String value) => value
    .toLowerCase()
    .replaceAll('&', '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'(^-|-$)'), '');

/// parseOptionsList() from ProductDetails.jsx — turns admin-entered option
/// data (CSV strings, arrays, `{options}` / `{value}` objects) into a list.
List<String> parseOptions(dynamic value) {
  if (value == null) return const [];
  if (value is List) {
    final out = <String>{};
    for (final item in value) {
      if (item == null) continue;
      if (item is Map) {
        final inner = item['value'] ?? item['name'] ?? item['label'] ?? item['title'];
        if (inner != null) out.addAll(parseOptions(inner));
      } else {
        out.addAll(parseOptions(item));
      }
    }
    return out.where((s) => s.trim().isNotEmpty).map((s) => s.trim()).toSet().toList();
  }
  if (value is Map) {
    if (value['options'] is List) return parseOptions(value['options']);
    if (value.containsKey('value')) return parseOptions(value['value']);
    return const [];
  }
  if (value is bool || value is num) return [value.toString()];
  if (value is String) {
    return value
        .split(RegExp(r'[,\n|/]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
  }
  return const [];
}

Json _maybeJson(dynamic value) {
  if (value is String && value.trim().startsWith('{')) {
    try {
      return asJson(jsonDecode(value));
    } catch (_) {
      return {};
    }
  }
  return asJson(value);
}

class PriceQuote {
  const PriceQuote(this.price, this.mrp, {this.label, this.images = const []});
  final num price;
  final num mrp;
  final String? label;
  final List<String> images;
}

class OptionGroup {
  OptionGroup(this.name, this.options, {this.unit = ''});
  final String name;
  List<String> options;
  final String unit;

  bool get isBrand => name.toLowerCase() == 'brand';
  bool get isGrade => name.toLowerCase() == 'grade';
}

/// A catalogue product as served by GET /products (normalised in
/// Backend/src/services/product.service.js).
class Product {
  Product(this.raw);

  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['productName', 'name'], 'Product');
  String get category => str(raw, const ['productCategory', 'category']);
  String get subCategory => str(raw, const ['subCategory']);
  String get brand => str(raw, const ['brand']);
  String get grade => str(raw, const ['grade']);
  String get sku => str(raw, const ['productCode', 'sku']);
  String get unit => str(raw, const ['unit'], 'Per Piece');
  String get description => str(raw, const ['description']);
  bool get isActive => raw['isActive'] != false;
  bool get isDeal => raw['isDeal'] == true;

  num get price => numOr(raw, const ['originalRate', 'price']);
  num get rawMrp => numOr(raw, const ['mrpRate', 'mrp']);
  num get mrp => rawMrp > price ? rawMrp : price;
  num get gstPercentage => numOr(raw, const ['gstPercentage'], 18);
  bool get isTaxExclusive =>
      raw['isTaxInclusive'] == false || raw['isTaxInclusive']?.toString() == 'false';
  num get offerPercentage => numOr(raw, const ['offerPercentage']);
  num? get stock => numOrNull(raw, const ['stock', 'stockQuantity']);

  int get discountPct {
    if (mrp > price && mrp > 0) return (((mrp - price) / mrp) * 100).round();
    return offerPercentage > 0 ? offerPercentage.round() : 0;
  }

  List<String> get images {
    final out = <String>[];
    final list = raw['images'];
    if (list is List) {
      for (final i in list) {
        if (i is String && i.isNotEmpty) out.add(i);
        if (i is Map) {
          final u = str(asJson(i), const ['url']);
          if (u.isNotEmpty) out.add(u);
        }
      }
    }
    for (final pi in asJsonList(raw['productImages'])) {
      final u = str(pi, const ['url']);
      if (u.isNotEmpty && !out.contains(u)) out.add(u);
    }
    final single = str(raw, const ['image']);
    if (single.isNotEmpty && !out.contains(single)) out.insert(0, single);
    return out;
  }

  String? get image => images.isEmpty ? null : images.first;

  String? get brochureUrl {
    final b = raw['brochureImage'] ?? raw['brochure'];
    if (b is Map) return str(asJson(b), const ['url']).ifEmptyNull;
    if (b is String) return b.ifEmptyNull;
    return null;
  }

  String? get testReportUrl {
    final t = raw['testReport'];
    if (t is Map) return str(asJson(t), const ['url']).ifEmptyNull;
    if (t is String) return t.ifEmptyNull;
    return null;
  }

  /// Name → value pairs for the specification table.
  List<MapEntry<String, String>> get specRows {
    final rows = <MapEntry<String, String>>[];
    final seen = <String>{};
    for (final f in asJsonList(raw['specificationFields'])) {
      final n = str(f, const ['name']);
      if (n.isEmpty || seen.contains(n.toLowerCase())) continue;
      final opts = parseOptions((f['options'] is List && (f['options'] as List).isNotEmpty) ? f['options'] : f['value']);
      final unit = str(f, const ['unit']);
      if (opts.isEmpty) continue;
      seen.add(n.toLowerCase());
      rows.add(MapEntry(n, '${opts.join(', ')}${unit.isNotEmpty ? ' $unit' : ''}'));
    }
    final specs = raw['specifications'] ?? raw['specs'];
    if (specs is Map) {
      specs.forEach((k, v) {
        final key = k.toString();
        if (seen.contains(key.toLowerCase())) return;
        final opts = parseOptions(v);
        if (opts.isEmpty) return;
        seen.add(key.toLowerCase());
        rows.add(MapEntry(key, opts.join(', ')));
      });
    }
    return rows;
  }

  Json get optionRates => _maybeJson(raw['optionRates']);

  Set<String> get _deleted {
    final d = optionRates['_deletedCombinations'];
    if (d is List) return d.map((e) => e.toString().toLowerCase().trim()).toSet();
    return {};
  }

  /// Selectable option groups (specificationFields, specifications, Brand,
  /// Grade) — mirrors specificationOptionGroups in ProductDetails.jsx.
  List<OptionGroup> optionGroups([List<Product> siblings = const []]) {
    final groups = <OptionGroup>[];
    final seen = <String>{};

    for (final f in asJsonList(raw['specificationFields'])) {
      final n = str(f, const ['name']);
      if (n.isEmpty || seen.contains(n.toLowerCase())) continue;
      seen.add(n.toLowerCase());
      final opts = parseOptions((f['options'] is List && (f['options'] as List).isNotEmpty) ? f['options'] : f['value']);
      if (opts.isNotEmpty) groups.add(OptionGroup(n, opts, unit: str(f, const ['unit'])));
    }
    final specs = raw['specifications'];
    if (specs is Map) {
      specs.forEach((k, v) {
        final key = k.toString();
        if (key.isEmpty || seen.contains(key.toLowerCase())) return;
        seen.add(key.toLowerCase());
        final opts = parseOptions(v);
        if (opts.isNotEmpty) groups.add(OptionGroup(key, opts));
      });
    }

    final brands = <String>{...parseOptions(raw['brand'])};
    final grades = <String>{...parseOptions(raw['grade'])};
    final deleted = _deleted;
    bool isDeleted(String b, String g) {
      final bl = b.toLowerCase(), gl = g.toLowerCase();
      return deleted.contains('$bl::$gl') || deleted.contains('$bl + $gl');
    }

    for (final c in asJsonList(optionRates['_brandGradeCombinations'])) {
      final b = str(c, const ['brand']), g = str(c, const ['grade']);
      if (isDeleted(b, g)) continue;
      if (b.isNotEmpty) brands.add(b);
      if (g.isNotEmpty) grades.add(g);
    }
    optionRates.forEach((k, _) {
      if (k.startsWith('_') || !k.contains('::') || k.endsWith('::mrp') || k.endsWith('::price')) return;
      final parts = k.split('::');
      if (parts.length != 2) return;
      final b = parts[0].trim(), g = parts[1].trim();
      if (isDeleted(b, g)) return;
      // Only brand::grade keys — skip "<spec>::<option>" quote-option rates.
      if (groups.any((gr) => gr.name.toLowerCase() == b.toLowerCase())) return;
      brands.add(b);
      grades.add(g);
    });
    // Brands / grades offered by sibling products in the same category.
    for (final p in siblings) {
      if (slugify(p.category) != slugify(category)) continue;
      if (p.brand.isNotEmpty) brands.add(p.brand);
      if (p.grade.isNotEmpty) grades.add(p.grade);
    }

    if (brands.isNotEmpty && !seen.contains('brand')) {
      groups.insert(0, OptionGroup('Brand', brands.toList()));
    }
    if (grades.isNotEmpty && !seen.contains('grade')) {
      final brandIndex = groups.indexWhere((g) => g.isBrand);
      groups.insert(brandIndex + 1, OptionGroup('Grade', grades.toList()));
    }
    return groups;
  }

  /// Rate for a Brand + Grade combination, if the admin priced one.
  PriceQuote? comboRate(String? brand, String? grade) {
    if ((brand ?? '').isEmpty && (grade ?? '').isEmpty) return null;
    final b = (brand ?? '').trim(), g = (grade ?? '').trim();
    final deleted = _deleted;
    if (deleted.contains('${b.toLowerCase()}::${g.toLowerCase()}') ||
        deleted.contains('${b.toLowerCase()} + ${g.toLowerCase()}')) {
      return null;
    }
    final rates = optionRates;
    for (final key in ['$b::$g', '$b + $g', '$b|$g']) {
      final val = rates[key] ?? rates[key.toLowerCase()];
      final q = _quoteFrom(val, rates['$key::mrp']);
      if (q != null) return q;
    }
    for (final c in asJsonList(rates['_brandGradeCombinations'])) {
      if (str(c, const ['brand']).toLowerCase() == b.toLowerCase() &&
          str(c, const ['grade']).toLowerCase() == g.toLowerCase()) {
        final q = _quoteFrom(c, null);
        if (q != null) return q;
      }
    }
    return null;
  }

  /// Rate for a selected specification option (getQuoteOptionRate).
  PriceQuote? specOptionRate(String spec, String option) {
    final opt = option.trim(), sp = spec.trim();
    final rates = optionRates;

    PriceQuote? fromNested(dynamic source) {
      final bySpec = asJson(source)[sp] ?? asJson(source)[sp.toLowerCase()];
      if (bySpec is Map) {
        final r = asJson(bySpec)[opt];
        if (r is Map) {
          final m = asJson(r);
          final price = numOr(m, const ['price']);
          final mrp = numOr(m, const ['mrp']);
          if (price > 0 || mrp > 0) return PriceQuote(price, mrp > 0 ? mrp : price);
        }
      }
      return null;
    }

    final q1 = fromNested(rates['_quoteOptionRates']) ?? fromNested(_maybeJson(raw['quoteOptionRates']));
    if (q1 != null) return q1;

    final quoteSpecs = _maybeJson(raw['quoteSpecifications'] ?? raw['quoteSpecs']);
    final specObj = quoteSpecs[sp] ?? quoteSpecs[sp.toLowerCase()];
    if (specObj is Map && specObj['rates'] is Map) {
      final r = asJson(specObj['rates'])[opt];
      if (r is Map) {
        final m = asJson(r);
        final price = numOr(m, const ['price']);
        final mrp = numOr(m, const ['mrp']);
        if (price > 0 || mrp > 0) return PriceQuote(price, mrp > 0 ? mrp : price);
      }
    }
    if (sp.isNotEmpty) {
      final key = '$sp::$opt';
      final q = _quoteFrom(rates[key] ?? rates[key.toLowerCase()], rates['$key::mrp']);
      if (q != null) return q;
    }
    return _quoteFrom(rates[opt] ?? rates[opt.toLowerCase()], rates['$opt::mrp']);
  }

  static PriceQuote? _quoteFrom(dynamic val, dynamic mrpVal) {
    if (val is num && val > 0) {
      final mrp = mrpVal is num ? mrpVal : num.tryParse('${mrpVal ?? ''}');
      return PriceQuote(val, (mrp != null && mrp > 0) ? mrp : val);
    }
    if (val is Map) {
      final m = asJson(val);
      final price = numOr(m, const ['price']);
      if (price <= 0) return null;
      final mrp = numOr(m, const ['mrp']);
      final images = (m['images'] is List)
          ? (m['images'] as List)
              .map((e) => e is Map ? str(asJson(e), const ['url']) : e.toString())
              .where((e) => e.isNotEmpty)
              .toList()
          : <String>[];
      return PriceQuote(price, mrp > 0 ? mrp : price, images: images);
    }
    return null;
  }

  /// Effective price for a selection — spec-option rate first, then the
  /// Brand + Grade combination, then the base price (same order as the web).
  PriceQuote resolvePrice(Map<String, String> selection) {
    for (final e in selection.entries) {
      final k = e.key.toLowerCase();
      if (k == 'brand' || k == 'grade') continue;
      final r = specOptionRate(e.key, e.value);
      if (r != null && r.price > 0) {
        return PriceQuote(r.price, r.mrp, label: '${e.key}: ${e.value}');
      }
    }
    final brand = selection.entries.where((e) => e.key.toLowerCase() == 'brand').map((e) => e.value).firstOrNull;
    final grade = selection.entries.where((e) => e.key.toLowerCase() == 'grade').map((e) => e.value).firstOrNull;
    final combo = comboRate(brand, grade);
    if (combo != null && combo.price > 0) {
      final label = [brand, grade].whereType<String>().where((s) => s.isNotEmpty).join(' + ');
      return PriceQuote(combo.price, combo.mrp, label: label.isEmpty ? 'Brand & Grade' : label, images: combo.images);
    }
    return PriceQuote(price, mrp);
  }

  /// Adds GST when the product's rate is tax-exclusive.
  num withTax(num value) {
    if (isTaxExclusive && gstPercentage > 0) {
      return (value * (1 + gstPercentage / 100)).round();
    }
    return value;
  }

  /// Text blob used for client-side search (same fields as Products.jsx).
  String get searchText => [
        name,
        brand,
        category,
        subCategory,
        description,
        sku,
        unit,
        ...specRows.map((e) => '${e.key} ${e.value}'),
      ].join(' ').toLowerCase();
}

class ProductCategory {
  ProductCategory(this.raw);

  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get name => str(raw, const ['name', 'title'], 'Category');
  String get slug {
    final s = str(raw, const ['slug']);
    return s.isNotEmpty ? s : slugify(name);
  }

  String get description => str(raw, const ['description']);
  bool get isActive => raw['isActive'] != false;
  num get order => numOr(raw, const ['order'], 9999);

  String? get image {
    final url = str(raw, const ['categoryImage.url', 'image.url']);
    return url.isEmpty ? null : url;
  }

  List<SubCategory> get subcategories {
    final list = asJsonList(raw['subcategories']).map(SubCategory.new).toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }
}

class SubCategory {
  SubCategory(this.raw);
  SubCategory.named(String name) : raw = {'name': name};

  final Json raw;
  String get name => str(raw, const ['name', 'title'], 'Subcategory');
  String get slug => slugify(name);
  num get order => numOr(raw, const ['order'], 9999);
  String? get image {
    final url = str(raw, const ['image.url', 'image']);
    return url.isEmpty ? null : url;
  }
}

extension on String {
  String? get ifEmptyNull => isEmpty ? null : this;
}
