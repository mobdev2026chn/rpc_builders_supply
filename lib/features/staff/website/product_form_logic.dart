import 'dart:convert';

import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';

// Pure logic of the panel's product create / edit form (live web component
// `Y5`, routes /admin/products/create and /admin/products/edit/:id), ported
// literally so the mobile form sends exactly the same multipart body.

/// Units offered by the web's Unit select (`v4e`).
const productFormUnits = [
  '50kg bag', '25kg bag', 'Per Ton', 'Per Piece', 'Per Bag', 'Per Cubic Metre', 'Per Sqft', //
  'Per Running Metre', 'Per Day', 'Per Labour', 'Per Kg', 'Per Litre', '1 kg', '5 kg', '20 kg', '25 kg',
  '1 Litre', '5 Litre', '10 Litre', '20 Litre', '200 Litre', 'Per Truck',
];

/// GST Rate (%) options (`y4e`).
const productFormGstOptions = <num, String>{
  0: '0% (Exempt)',
  5: '5% (CGST 2.5% + SGST 2.5%)',
  12: '12% (CGST 6% + SGST 6%)',
  18: '18% (CGST 9% + SGST 9%) - Standard',
  28: '28% (CGST 14% + SGST 14%)',
};

// ─── JS semantics helpers ────────────────────────────────────────────────────

/// JavaScript truthiness of a JSON value.
bool jsTruthy(dynamic v) {
  if (v == null || v == false) return false;
  if (v is String) return v.isNotEmpty;
  if (v is num) return v != 0 && !v.isNaN;
  return true;
}

/// `a || b || c`: the first truthy value, else the last one.
dynamic jsOr(List<dynamic> values) {
  for (final v in values) {
    if (jsTruthy(v)) return v;
  }
  return values.isEmpty ? null : values.last;
}

/// `String(n)` for a number ("450", "381.36").
String jsNum(num v) {
  if (v is int) return v.toString();
  if (v.isNaN) return 'NaN';
  if (v.isInfinite) return v > 0 ? 'Infinity' : '-Infinity';
  if (v == v.truncateToDouble() && v.abs() < 1e21) return v.toInt().toString();
  return v.toString();
}

/// `String(value)` of a JSON value.
String jsString(dynamic v) {
  if (v == null) return 'null';
  if (v is String) return v;
  if (v is num) return jsNum(v);
  if (v is List) return v.map((e) => e == null ? '' : jsString(e)).join(',');
  if (v is Map) return '[object Object]';
  return v.toString();
}

/// `Number(value)`: NaN when it does not parse.
num jsNumber(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final s = v.trim();
    if (s.isEmpty) return 0;
    final lower = s.toLowerCase();
    if (lower.startsWith('0x')) return int.tryParse(s.substring(2), radix: 16) ?? double.nan;
    if (lower.startsWith('0o')) return int.tryParse(s.substring(2), radix: 8) ?? double.nan;
    if (lower.startsWith('0b')) return int.tryParse(s.substring(2), radix: 2) ?? double.nan;
    if (s.contains(RegExp(r'[^0-9eE+\-.]')) && s != 'Infinity' && s != '-Infinity' && s != '+Infinity') {
      return double.nan;
    }
    return double.tryParse(s) ?? double.nan;
  }
  return double.nan;
}

/// `Number(x.toFixed(2))`.
num fixed2(num v) => double.parse(v.toStringAsFixed(2));

/// JSON the way `JSON.stringify` writes it: NaN / Infinity become null and
/// whole doubles are written without ".0".
dynamic jsonSafe(dynamic v) {
  if (v is double) {
    if (!v.isFinite) return null;
    if (v == v.truncateToDouble() && v.abs() < 9007199254740992) return v.toInt();
    return v;
  }
  if (v is Map) return {for (final e in v.entries) e.key.toString(): jsonSafe(e.value)};
  if (v is List) return [for (final e in v) jsonSafe(e)];
  return v;
}

String jsStringify(dynamic v) => jsonEncode(jsonSafe(v));

/// Deep copy of decoded JSON.
dynamic _copy(dynamic v) {
  if (v is Map) return <String, dynamic>{for (final e in v.entries) e.key.toString(): _copy(e.value)};
  if (v is List) return [for (final e in v) _copy(e)];
  return v;
}

dynamic _parseIfString(dynamic v, dynamic fallback) {
  if (v is! String) return v;
  try {
    return jsonDecode(v);
  } catch (_) {
    return fallback;
  }
}

String _s(dynamic v) => v is String ? v : '';

/// `localeCompare`-like order (case-insensitive first, lowercase before uppercase).
int localeCompare(String a, String b) {
  final c = a.toLowerCase().compareTo(b.toLowerCase());
  return c != 0 ? c : b.compareTo(a);
}

// ─── Options (`q5`) ──────────────────────────────────────────────────────────

/// The web's option parser `q5`: splits strings on `,` newline `|` `/`,
/// flattens arrays / `{value|name|label|title}` objects, trims and de-dupes.
List<String> formOptions(dynamic value) {
  if (value == null) return const [];
  if (value is List) {
    final out = <String>[];
    for (final e in value) {
      if (e == null) continue;
      final List<String> parts;
      if (e is Map) {
        final t = e['value'] ?? e['name'] ?? e['label'] ?? e['title'];
        parts = t == null ? const [] : formOptions(t);
      } else {
        parts = formOptions(e);
      }
      for (final p in parts) {
        final s = p.trim();
        if (s.isNotEmpty && !out.contains(s)) out.add(s);
      }
    }
    return out;
  }
  if (value is Map) {
    if (value['options'] is List) return formOptions(value['options']);
    return value.containsKey('value') ? formOptions(value['value']) : const [];
  }
  if (value is bool || value is num) return [jsString(value)];
  if (value is String) {
    final out = <String>[];
    for (final part in value.split(RegExp(r'[,\n|/]+'))) {
      final t = part.trim();
      if (t.isNotEmpty && !out.contains(t)) out.add(t);
    }
    return out;
  }
  return const [];
}

/// Options shown by the web's option select (`J5`): every string option is
/// split with [formOptions], then the current values are appended.
List<String> pickerOptions(Iterable<String> options, Iterable<String> current) {
  final out = <String>[];
  for (final o in options) {
    for (final s in formOptions(o)) {
      if (!out.contains(s)) out.add(s);
    }
  }
  for (final v in current) {
    final t = v.trim();
    if (t.isNotEmpty && !out.any((o) => o.toLowerCase() == t.toLowerCase())) out.add(t);
  }
  return out;
}

// ─── GST (`ke`) ──────────────────────────────────────────────────────────────

class ProductFormTax {
  const ProductFormTax({
    required this.baseRate,
    required this.cgstPercent,
    required this.sgstPercent,
    required this.cgstAmount,
    required this.sgstAmount,
    required this.totalTax,
    required this.finalPrice,
  });

  final num baseRate;
  final num cgstPercent;
  final num sgstPercent;
  final num cgstAmount;
  final num sgstAmount;
  final num totalTax;
  final num finalPrice;

  /// [price] is `Number(price) || 0`, [gst] the GST rate, [inclusive] the Tax Type switch.
  static ProductFormTax compute({required num price, required num gst, required bool inclusive}) {
    final half = gst / 2;
    if (price.isNaN || price <= 0) {
      return ProductFormTax(
        baseRate: 0,
        cgstPercent: half,
        sgstPercent: half,
        cgstAmount: 0,
        sgstAmount: 0,
        totalTax: 0,
        finalPrice: 0,
      );
    }
    if (inclusive) {
      final base = fixed2(price / (1 + gst / 100));
      final tax = fixed2(price - base);
      final cgst = fixed2(tax / 2);
      return ProductFormTax(
        baseRate: base,
        cgstPercent: half,
        sgstPercent: half,
        cgstAmount: cgst,
        sgstAmount: fixed2(tax - cgst),
        totalTax: tax,
        finalPrice: price,
      );
    }
    final tax = fixed2(price * gst / 100);
    final cgst = fixed2(tax / 2);
    return ProductFormTax(
      baseRate: price,
      cgstPercent: half,
      sgstPercent: half,
      cgstAmount: cgst,
      sgstAmount: fixed2(tax - cgst),
      totalTax: tax,
      finalPrice: fixed2(price + tax),
    );
  }
}

// ─── Category data derived from the catalogue ────────────────────────────────

class OptionGroup {
  OptionGroup(this.name, this.options);
  final String name;
  final List<String> options;
}

String _productCategory(Json p) => _s(jsOr([p['productCategory'], p['category'], ''])).trim();

/// Category select options (`Le`): master names in their order, then the
/// categories only found on products, sorted.
List<String> productFormCategoryOptions(List<Json> masterCategories, List<Json> products) {
  final seen = <String>{};
  final out = <String>[];
  for (final c in masterCategories) {
    final r = _s(jsOr([c['Title'], c['title'], c['name'], ''])).trim();
    if (r.isNotEmpty && seen.add(r.toLowerCase())) out.add(r);
  }
  final extra = <String>[];
  for (final p in products) {
    final r = _productCategory(p);
    if (r.isNotEmpty && seen.add(r.toLowerCase())) extra.add(r);
  }
  extra.sort(localeCompare);
  return [...out, ...extra];
}

/// Products of [category] (`Re`), de-duplicated by name + code.
List<Json> sameCategoryProducts(List<Json> products, String? category) {
  if (category == null || category.isEmpty) return const [];
  final want = category.trim().toLowerCase();
  final seen = <String>{};
  final out = <Json>[];
  for (final r in products) {
    if (_productCategory(r).toLowerCase() != want) continue;
    final name = _s(jsOr([r['productName'], r['name'], ''])).trim();
    final key = '$name-${jsString(jsOr([r['productCode'], r['_id'], r['id']]))}';
    if (seen.add(key)) out.add(r);
  }
  return out;
}

/// Sub Category options (`ze`): master subcategories by order, then the ones
/// used by products of the category (and the edited product), sorted.
List<String> productFormSubcategoryOptions({
  required String? category,
  required List<Json> masterCategories,
  required List<Json> sameCategory,
  Json? editing,
}) {
  if (category == null || category.isEmpty) return const [];
  final want = category.trim().toLowerCase();
  Json? master;
  for (final c in masterCategories) {
    if (_s(jsOr([c['name'], c['title'], c['Title'], ''])).trim().toLowerCase() == want) {
      master = c;
      break;
    }
  }
  final subs = master == null ? null : jsOr([master['subcategories'], master['subCategories'], const []]);
  final indexed = <(dynamic, int)>[];
  if (subs is List) {
    for (var i = 0; i < subs.length; i++) {
      indexed.add((subs[i], i));
    }
  }
  num orderOf((dynamic, int) e) {
    final sc = e.$1;
    final o = sc is Map ? sc['order'] : null;
    return o is num ? o : e.$2;
  }

  indexed.sort((a, b) {
    final x = orderOf(a);
    final y = orderOf(b);
    return x == y ? a.$2 - b.$2 : x.compareTo(y);
  });
  final masterNames = [
    for (final e in indexed)
      e.$1 is String ? (e.$1 as String).trim() : (e.$1 is Map ? _s(jsOr([e.$1['name'], e.$1['title'], ''])).trim() : ''),
  ].where((s) => s.isNotEmpty);
  String subOf(Json? p) =>
      p == null ? '' : _s(jsOr([p['subCategory'], p['subCategoryName'], p['subcategory'], ''])).trim();
  final used = [...sameCategory.map(subOf), subOf(editing)].where((s) => s.isNotEmpty);

  final seen = <String>{};
  final first = <String>[];
  for (final n in masterNames) {
    if (seen.add(n.toLowerCase())) first.add(n);
  }
  final rest = <String>[];
  for (final n in used) {
    if (seen.add(n.toLowerCase())) rest.add(n);
  }
  rest.sort(localeCompare);
  return [...first, ...rest];
}

dynamic _specsOf(Json p) => _parseIfString(jsOr([p['specificationFields'], p['specifications'], p['specs']]), const []);

/// Filter names and values used by products of the category (`Ge`).
List<OptionGroup> categorySpecGroups(List<Json> sameCategory) {
  final map = <String, List<String>>{};
  void add(String name, dynamic value) {
    final list = map.putIfAbsent(name, () => []);
    if (value != null && jsString(value).trim().isNotEmpty) {
      final v = jsString(value).trim();
      if (!list.contains(v)) list.add(v);
    }
  }

  for (final r in sameCategory) {
    final n = _specsOf(r);
    if (n is List) {
      for (final t in n) {
        if (t is! Map) continue;
        final name = _s(jsOr([t['name'], t['key'], t['fieldName'], ''])).trim();
        if (name.isNotEmpty) add(name, t['value']);
      }
    } else if (n is Map) {
      for (final e in n.entries) {
        final k = e.key.toString().trim();
        if (k.isNotEmpty) add(k, e.value);
      }
    }
  }
  return [for (final e in map.entries) OptionGroup(e.key, e.value)];
}

/// Value options for a category filter named [key] (`Ke`): brands of the
/// category's products for "brand" filters, grades for "grade" / "standard",
/// plus the values other products use for a filter of the same name.
List<String> filterValueOptions(String key, List<Json> sameCategory) {
  final t = key.trim().toLowerCase();
  if (t.isEmpty) return const [];
  final out = <String>[];
  void add(String v) {
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }

  if (RegExp('brand', caseSensitive: false).hasMatch(t)) {
    for (final p in sameCategory) {
      add(_s(p['brand']).trim());
    }
  }
  if (RegExp('grade|standard', caseSensitive: false).hasMatch(t)) {
    for (final p in sameCategory) {
      add(_s(p['grade']).trim());
    }
  }
  for (final g in categorySpecGroups(sameCategory)) {
    if (g.name.trim().toLowerCase() == t) g.options.forEach(add);
  }
  return out;
}

/// Filter names pre-filled when a category is chosen (`Ye`): the first three
/// filter names products of the category use.
List<String> defaultFilterNames(List<Json> products, String category) {
  final want = category.trim().toLowerCase();
  final names = <String>[];
  for (final p in products) {
    if (_productCategory(p).toLowerCase() != want) continue;
    final t = _specsOf(p);
    if (t is List) {
      for (final e in t) {
        if (e is! Map) continue;
        final n = _s(jsOr([e['name'], e['key'], e['fieldName'], ''])).trim();
        if (n.isNotEmpty && !names.contains(n)) names.add(n);
      }
    } else if (t is Map) {
      for (final k in t.keys) {
        final n = k.toString().trim();
        if (n.isNotEmpty && !names.contains(n)) names.add(n);
      }
    }
  }
  return names.take(3).toList();
}

/// Quote specification fields of the category (`qe`).
List<OptionGroup> categoryQuoteGroups(List<Json> sameCategory) {
  final map = <String, List<String>>{};
  void add(String name, dynamic value) {
    final list = map.putIfAbsent(name, () => []);
    for (final o in formOptions(value)) {
      if (!list.contains(o)) list.add(o);
    }
  }

  for (final r in sameCategory) {
    final n = _parseIfString(jsOr([r['quoteSpecifications'], r['quoteSpecs']]), const <String, dynamic>{});
    if (n is List) {
      for (final t in n) {
        if (t is! Map) continue;
        final name = _s(jsOr([t['name'], t['key'], t['fieldName'], ''])).trim();
        if (name.isNotEmpty) add(name, t.containsKey('value') ? t['value'] : t['options']);
      }
    } else if (n is Map) {
      for (final e in n.entries) {
        final k = e.key.toString().trim();
        if (k.isNotEmpty) add(k, e.value);
      }
    }
  }
  return [for (final e in map.entries) OptionGroup(e.key, e.value)];
}

// ─── Form rows ───────────────────────────────────────────────────────────────

/// A category filter row (`customSpecifications[i]`) or a custom quote row
/// (`customQuoteSpecifications[i]`). [value] holds the selected option(s).
class SpecRowValue {
  SpecRowValue({this.key = '', List<String>? value, this.unit = ''}) : value = value ?? [];
  String key;
  List<String> value;

  /// Unit kept from a loaded specification field.
  String unit;
}

/// Quote rate groups shown under "Quote Specification Rates" (`Ne`).
List<OptionGroup> quoteRateGroups(Map<String, List<String>> categorySelections, List<SpecRowValue> custom) {
  final out = <OptionGroup>[];
  categorySelections.forEach((name, value) {
    if (name.isEmpty) return;
    final r = formOptions(value);
    if (r.isNotEmpty) out.add(OptionGroup(name.trim(), r));
  });
  for (final t in custom) {
    final n = t.key.trim();
    if (n.isEmpty) continue;
    final r = formOptions(t.value);
    if (r.isEmpty) continue;
    final existing = out.where((e) => e.name.toLowerCase() == n.toLowerCase()).firstOrNull;
    if (existing != null) {
      for (final o in r) {
        if (!existing.options.contains(o)) existing.options.add(o);
      }
    } else {
      out.add(OptionGroup(n, [...r]));
    }
  }
  return out;
}

// ─── Loading a product into the form (`Je`) ──────────────────────────────────

class LoadedMedia {
  const LoadedMedia({required this.url, required this.name, this.key});
  final String url;
  final String name;
  final String? key;

  Json toJson() => {'url': url, 'name': name, 'key': ?key};
}

class BrandGradeCombo {
  const BrandGradeCombo({required this.id, required this.brand, required this.grade});
  final String id;
  final String brand;
  final String grade;
}

/// What the web form holds after loading a product for editing.
class ProductFormLoad {
  ProductFormLoad._(this.raw);
  final Json raw;

  late final List<SpecRowValue> customSpecs;
  late final List<SpecRowValue> customQuotes;

  /// `optionRates` after the web's normalisation (state `O`).
  late final Json optionRates;

  /// `_deletedCombinations` (state `ce`).
  late final List<String> deletedCombinations;

  /// Saved brand / grade combinations (state `se`).
  late final List<BrandGradeCombo> combos;

  /// Per-option quote rates (state `ge`): `{spec: {option: {price, mrp}}}`.
  late final Json quoteRates;

  late final List<LoadedMedia> images;
  late final LoadedMedia? testReport;
  late final LoadedMedia? brochure;
  late final LoadedMedia? video;

  num? get price {
    final c = raw.containsKey('originalRate') ? raw['originalRate'] : raw['price'];
    return c == null ? null : jsNumber(c);
  }

  num? get mrp {
    final c = raw.containsKey('originalRate') ? raw['originalRate'] : raw['price'];
    final l = raw.containsKey('mrpRate') ? raw['mrpRate'] : (raw.containsKey('mrp') ? raw['mrp'] : c);
    return l == null ? null : jsNumber(l);
  }

  num get stock {
    final u = raw.containsKey('stock') ? raw['stock'] : raw['stockQuantity'];
    return u == null ? 100000 : jsNumber(u);
  }

  num get retailStockLimit => raw['retailStockLimit'] == null ? 0 : jsNumber(raw['retailStockLimit']);
  num get wholesaleStockLimit => raw['wholesaleStockLimit'] == null ? 0 : jsNumber(raw['wholesaleStockLimit']);
  bool get isTaxInclusive => raw['isTaxInclusive'] != false;
  num get gstPercentage => raw['gstPercentage'] == null ? 18 : jsNumber(raw['gstPercentage']);
  num? get offerPercentage => raw['offerPercentage'] == null ? null : jsNumber(raw['offerPercentage']);
  String get offer => _s(jsOr([raw['offer'], '']));
  String get unit => _s(jsOr([raw['unit'], 'Per Piece']));
  String get description => _s(jsOr([raw['description'], '']));
  String get productName => _s(jsOr([raw['productName'], raw['name'], '']));
  String get productCode => _s(jsOr([raw['productCode'], raw['sku'], '']));
  String get category => _s(jsOr([raw['productCategory'], raw['category'], '']));

  /// Product Type: the saved type lower-cased, else `primary`.
  String get productType => jsTruthy(raw['productType']) ? _s(raw['productType']).toLowerCase() : 'primary';
  String get subCategory => _s(jsOr([raw['subCategory'], raw['subCategoryName'], raw['subcategory'], '']));

  String get videoDescription {
    final v = raw['video'];
    return _s(jsOr([raw['videoDescription'], v is Map ? v['description'] : '', '']));
  }

  static LoadedMedia? _single(dynamic v, String fallbackName) {
    if (!jsTruthy(v)) return null;
    final url = v is Map && jsTruthy(v['url']) ? _s(v['url']) : (v is String ? v : '');
    if (url.isEmpty) return null;
    final name = v is Map && jsTruthy(v['name']) ? jsString(v['name']) : fallbackName;
    final key = v is Map && v['key'] != null ? jsString(v['key']) : null;
    return LoadedMedia(url: url, name: name, key: key);
  }

  factory ProductFormLoad.of(Json product) {
    final e = product;
    final load = ProductFormLoad._(e);

    // Filter fields → custom rows (the category's own field names are not
    // known yet when the web loads a product, so every field lands here).
    final custom = <SpecRowValue>[];
    final specs = _specsOf(e);
    if (specs is List) {
      for (final s in specs) {
        if (s is! Map) continue;
        final r = _s(jsOr([s['name'], s['key'], s['fieldName'], ''])).trim();
        if (r.isEmpty) continue;
        final value = s['value'] ?? jsOr([s['options'], '']);
        custom.add(SpecRowValue(key: r, value: formOptions(value), unit: _s(jsOr([s['unit'], '']))));
      }
    } else if (specs is Map) {
      specs.forEach((k, v) => custom.add(SpecRowValue(key: k.toString(), value: formOptions(v))));
    }
    final firstThree = custom.take(3).toList();
    load.customSpecs = firstThree.isNotEmpty ? firstThree : [SpecRowValue()];

    final quotes = <SpecRowValue>[];
    final qs = _parseIfString(jsOr([e['quoteSpecifications'], e['quoteSpecs']]), const <String, dynamic>{});
    if (qs is List) {
      for (final s in qs) {
        if (s is! Map) continue;
        final t = _s(jsOr([s['name'], s['key'], s['fieldName'], ''])).trim();
        if (t.isEmpty) continue;
        final value = s['value'] ?? jsOr([s['options'], '']);
        quotes.add(SpecRowValue(key: t, value: formOptions(value)));
      }
    } else if (qs is Map) {
      qs.forEach((k, v) {
        if (k.toString().isEmpty) return;
        quotes.add(SpecRowValue(key: k.toString().trim(), value: formOptions(v)));
      });
    }
    load.customQuotes = quotes.isNotEmpty ? quotes : [SpecRowValue()];

    // optionRates (`d`).
    var d = <String, dynamic>{};
    if (jsTruthy(e['optionRates'])) {
      final parsed = _parseIfString(e['optionRates'], null);
      if (parsed is Map) d = asJson(_copy(parsed));
    }
    final deleted = d['_deletedCombinations'] is List
        ? [for (final x in d['_deletedCombinations'] as List) jsString(x)]
        : <String>[];
    bool isDeleted(String b, String g) {
      final n = '${b.trim().toLowerCase()}::${g.trim().toLowerCase()}';
      final r = '${b.trim().toLowerCase()} + ${g.trim().toLowerCase()}';
      return deleted.any((x) {
        final t = x.trim().toLowerCase();
        return t == n || t == r;
      });
    }

    final combos = <BrandGradeCombo>[];
    final bg = d['_brandGradeCombinations'];
    if (bg is List) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      for (final c in bg) {
        if (c is! Map || !jsTruthy(c['brand']) || !jsTruthy(c['grade'])) continue;
        final brand = jsString(c['brand']);
        final grade = jsString(c['grade']);
        if (isDeleted(brand, grade)) continue;
        final t = '$brand::$grade';
        final n = '$brand + $grade';
        final r = '$t::mrp';
        final i = d[t] is Map ? asJson(d[t]) : <String, dynamic>{};
        final a = <String, dynamic>{
          'price': c.containsKey('price') ? jsNumber(c['price']) : (d[t] is num ? d[t] : i['price']),
          'mrp': c.containsKey('mrp') ? jsNumber(c['mrp']) : (d.containsKey(r) ? jsNumber(d[r]) : i['mrp']),
          'images': c['images'] is List ? c['images'] : (i['images'] is List ? i['images'] : []),
          'testReport': jsOr([c['testReport'], i['testReport'], null]),
          'brochure': jsOr([c['brochure'], i['brochure'], null]),
          'video': jsOr([c['video'], i['video'], null]),
          'videoDescription': jsOr([c['videoDescription'], i['videoDescription'], '']),
        };
        if (a['price'] == null) a.remove('price');
        if (a['mrp'] == null) a.remove('mrp');
        d[t] = a;
        d[n] = a;
        combos.add(BrandGradeCombo(id: 'loaded-${combos.length}-$stamp', brand: brand, grade: grade));
      }
    }
    for (final k in d.keys.toList()) {
      if (!k.endsWith('::mrp')) continue;
      final base = k.substring(0, k.length - 5);
      final r = d[base];
      if (r is num) {
        d[base] = {'price': r, 'mrp': jsNumber(d[k])};
      } else if (r is Map) {
        r['mrp'] = jsNumber(d[k]);
      }
    }
    load.optionRates = d;
    load.deletedCombinations = deleted;
    load.combos = combos;

    // Quote option rates (`m`).
    Json m = {};
    if (jsTruthy(d['_quoteOptionRates'])) {
      m = asJson(_copy(d['_quoteOptionRates']));
    } else if (jsTruthy(e['quoteOptionRates'])) {
      m = asJson(_copy(_parseIfString(e['quoteOptionRates'], const <String, dynamic>{})));
    } else if (e['quoteSpecifications'] is Map || e['quoteSpecifications'] is String) {
      final t = _parseIfString(e['quoteSpecifications'], const <String, dynamic>{});
      if (t is Map) {
        t.forEach((k, v) {
          if (v is Map && jsTruthy(v['rates'])) m[k.toString()] = _copy(v['rates']);
        });
      }
    }
    load.quoteRates = m;

    // Media.
    final imgs = jsOr([e['productImages'], e['images'], jsTruthy(e['image']) ? [e['image']] : []]);
    final productLabel = _s(jsOr([e['productName'], e['name'], 'product']));
    final images = <LoadedMedia>[];
    if (imgs is List) {
      for (var n = 0; n < imgs.length; n++) {
        final t = imgs[n];
        final url = t is Map && jsTruthy(t['url']) ? jsString(t['url']) : (t is String ? t : '');
        if (url.isEmpty) continue;
        images.add(
          LoadedMedia(
            url: url,
            name: '${productLabel}_${n + 1}.png',
            key: t is Map && t['key'] != null ? jsString(t['key']) : null,
          ),
        );
      }
    }
    load.images = images;
    load.testReport = _single(e['testReport'], 'test-report.pdf');
    load.brochure = _single(jsOr([e['brochureImage'], e['brochure']]), 'brochure.jpg');
    load.video = _single(jsOr([e['productVideo'], e['video']]), 'product-video.mp4');
    return load;
  }
}

// ─── Brand / grade combinations and optionRates (`Fe`, submit) ───────────────

final _brandKey = RegExp('brand', caseSensitive: false);
final _gradeSpecKey = RegExp('grade|standard|type|cement grade|steel grade|strength', caseSensitive: false);
final _gradeQuoteKey = RegExp('grade|standard|type|cement grade|steel grade', caseSensitive: false);

class ComboKey {
  const ComboKey({required this.id, required this.key, required this.brand, required this.grade});
  final String id;
  final String key;
  final String brand;
  final String grade;
}

bool _comboDeleted(List<String> deleted, String b, String g) {
  final n = '${b.trim().toLowerCase()}::${g.trim().toLowerCase()}';
  final r = '${b.trim().toLowerCase()} + ${g.trim().toLowerCase()}';
  return deleted.any((x) {
    final t = x.trim().toLowerCase();
    return t == n || t == r;
  });
}

/// Brand × grade combinations derived from the filters and quote fields (`Fe`).
List<ComboKey> brandGradeCombos({
  required List<SpecRowValue> customSpecs,
  required Map<String, List<String>> quoteSelections,
  required List<SpecRowValue> customQuotes,
  required List<BrandGradeCombo> saved,
  required List<String> deleted,
}) {
  final brands = <String>[];
  final grades = <String>[];
  void addAll(List<String> into, dynamic value) {
    for (final v in formOptions(value)) {
      final t = v.trim();
      if (t.isNotEmpty && !into.contains(t)) into.add(t);
    }
  }

  for (final r in customSpecs) {
    if (r.key.isNotEmpty && _brandKey.hasMatch(r.key)) addAll(brands, r.value);
  }
  quoteSelections.forEach((k, v) {
    if (k.isNotEmpty && _brandKey.hasMatch(k)) addAll(brands, v);
  });
  for (final r in customQuotes) {
    if (r.key.isNotEmpty && _brandKey.hasMatch(r.key)) addAll(brands, r.value);
  }
  for (final r in customSpecs) {
    if (r.key.isNotEmpty && _gradeSpecKey.hasMatch(r.key)) addAll(grades, r.value);
  }
  quoteSelections.forEach((k, v) {
    if (k.isNotEmpty && _gradeQuoteKey.hasMatch(k)) addAll(grades, v);
  });
  for (final r in customQuotes) {
    if (r.key.isNotEmpty && _gradeQuoteKey.hasMatch(r.key)) addAll(grades, r.value);
  }

  final out = <ComboKey>[];
  final seen = <String>{};
  void add(String b, String g, [String? id]) {
    final s = b.trim();
    final c = g.trim();
    if (s.isEmpty || c.isEmpty || _comboDeleted(deleted, s, c)) return;
    final l = '$s::$c';
    if (seen.add(l.toLowerCase())) out.add(ComboKey(id: id ?? l, key: l, brand: s, grade: c));
  }

  if (brands.isNotEmpty && grades.isNotEmpty) {
    for (final b in brands) {
      for (final g in grades) {
        add(b, g);
      }
    }
  } else if (brands.isNotEmpty) {
    for (final b in brands) {
      add(b, 'Standard Grade');
    }
  } else if (grades.isNotEmpty) {
    for (final g in grades) {
      add('Standard Brand', g);
    }
  }
  for (final s in saved) {
    add(s.brand, s.grade, s.id);
  }
  return out;
}

bool _isNaN(dynamic v) => jsNumber(v).isNaN;

/// The `optionRates` object the web sends (`ee`).
Json buildOptionRates({
  required List<ComboKey> combos,
  required Json loaded,
  required List<String> deleted,
  required Json quoteRates,
}) {
  final ee = <String, dynamic>{};
  final m = <Json>[];
  for (final e in combos) {
    final t = e.key;
    final n = jsOr([loaded[t], loaded['${e.brand}::${e.grade}'], loaded['${e.brand} + ${e.grade}']]);
    dynamic r;
    dynamic i;
    dynamic a = [];
    dynamic o;
    dynamic s;
    dynamic c;
    dynamic l = '';
    if (n is Map) {
      r = n['price'];
      i = n['mrp'];
      a = n['images'] is List ? n['images'] : [];
      o = jsOr([n['testReport'], null]);
      s = jsOr([n['brochure'], null]);
      c = jsOr([n['video'], null]);
      l = jsOr([n['videoDescription'], '']);
    } else if (n != null && n != '') {
      r = jsNumber(n);
    }
    if (r != null && !_isNaN(r) && jsNumber(r) > 0) {
      final obj = <String, dynamic>{
        'brand': e.brand,
        'grade': e.grade,
        'price': r,
        'mrp': jsTruthy(i) ? i : r,
        'images': a,
        'testReport': o,
        'brochure': s,
        'video': c,
        'videoDescription': l,
      };
      ee['${e.brand}::${e.grade}'] = obj;
      ee['${e.brand} + ${e.grade}'] = r;
      ee['${e.brand.toLowerCase().trim()}::${e.grade.toLowerCase().trim()}'] = obj;
      if (i != null && !_isNaN(i) && jsNumber(i) > 0) ee['${e.brand}::${e.grade}::mrp'] = i;
      m.add(obj);
    }
  }
  bool removed(String key) {
    final t = key.toLowerCase().trim();
    return deleted.any((x) {
      final n = x.trim().toLowerCase();
      return t == n || t.startsWith('$n::') || t.startsWith('$n + ');
    });
  }

  loaded.forEach((k, v) {
    if (!k.startsWith('_') && !removed(k) && v is num && !v.isNaN && v > 0 && !ee.containsKey(k)) ee[k] = v;
  });
  if (m.isNotEmpty) ee['_brandGradeCombinations'] = m;
  if (deleted.isNotEmpty) ee['_deletedCombinations'] = deleted.toSet().toList();
  if (quoteRates.isNotEmpty) {
    ee['_quoteOptionRates'] = quoteRates;
    quoteRates.forEach((spec, t) {
      if (t is! Map) return;
      t.forEach((opt, n) {
        if (n is! Map || !(jsNumber(n['price']) > 0)) return;
        final r = jsNumber(n['price']);
        final i = jsTruthy(n['mrp']) ? jsNumber(n['mrp']) : r;
        final a = {'price': r, 'mrp': i};
        ee['$spec::$opt'] = a;
        ee['$spec::$opt::price'] = r;
        ee['$spec::$opt::mrp'] = i;
        ee['$opt'] = a;
        ee['$opt::price'] = r;
        ee['$opt::mrp'] = i;
      });
    });
  }
  return ee;
}

// ─── Submit body (`it`) ──────────────────────────────────────────────────────

/// One product image slot: a stored image or a newly picked file.
class ProductImageSlot {
  ProductImageSlot.existing(LoadedMedia this.existing) : file = null;
  ProductImageSlot.picked(PickedUpload this.file) : existing = null;
  final LoadedMedia? existing;
  final PickedUpload? file;
}

/// A single stored file (test report, brochure, video): kept or replaced.
class SingleMediaValue {
  SingleMediaValue(this.existing);
  LoadedMedia? existing;
  PickedUpload? picked;
}

/// Everything the form holds when it is submitted.
class ProductFormValues {
  ProductFormValues({
    this.productType = 'primary',
    required this.category,
    required this.subCategory,
    required this.name,
    required this.productCode,
    required this.price,
    required this.mrp,
    required this.stockQuantity,
    required this.retailStockLimit,
    required this.wholesaleStockLimit,
    required this.unit,
    required this.isTaxInclusive,
    required this.gstPercentage,
    required this.videoDescription,
    required this.description,
    required this.offer,
    required this.offerPercentage,
    required this.customSpecs,
    required this.quoteSelections,
    required this.customQuotes,
    required this.quoteRates,
    required this.loadedOptionRates,
    required this.deletedCombinations,
    required this.savedCombos,
    required this.images,
    required this.testReport,
    required this.brochure,
    required this.video,
  });

  /// `primary` / `secondary`.
  final String productType;
  final String category;
  final String subCategory;
  final String name;
  final String productCode;
  final String price;
  final String mrp;
  final String stockQuantity;
  final String retailStockLimit;
  final String wholesaleStockLimit;
  final String unit;
  final bool isTaxInclusive;
  final num gstPercentage;
  final String videoDescription;
  final String description;
  final String offer;
  final String offerPercentage;
  final List<SpecRowValue> customSpecs;

  /// Category quote field selections (only the fields currently shown).
  final Map<String, List<String>> quoteSelections;
  final List<SpecRowValue> customQuotes;
  final Json quoteRates;
  final Json loadedOptionRates;
  final List<String> deletedCombinations;
  final List<BrandGradeCombo> savedCombos;
  final List<ProductImageSlot> images;
  final SingleMediaValue testReport;
  final SingleMediaValue brochure;
  final SingleMediaValue video;

  /// `Number(price) || 0`.
  num get priceValue {
    final n = jsNumber(price.trim().isEmpty ? null : price.replaceAll(',', ''));
    return n.isNaN ? 0 : n;
  }

  ProductFormTax get tax =>
      ProductFormTax.compute(price: priceValue, gst: gstPercentage, inclusive: isTaxInclusive);
}

String _firstValue(List<String> v) => v.isEmpty ? '' : v.first.trim();

num _numOrZero(String text) {
  final n = jsNumber(text.trim().isEmpty ? null : text.replaceAll(',', ''));
  return n.isNaN ? 0 : n;
}

/// `specificationFields` sent by the web.
List<Json> buildSpecificationFields(List<SpecRowValue> rows) {
  final out = <Json>[];
  for (final e in rows) {
    if (e.key.isEmpty || e.value.isEmpty) continue;
    final t = e.value;
    final n = t.join(', ');
    final r = jsNumber(n);
    final i = t.length == 1 && n.isNotEmpty && r.isFinite;
    out.add({
      'name': e.key.trim(),
      'value': i ? r : n,
      'type': i ? 'number' : 'text',
      'unit': e.unit.isNotEmpty ? e.unit.trim() : null,
      'isCalculatable': i,
      'options': t,
    });
  }
  return out;
}

/// `quoteSpecifications` sent by the web.
Json buildQuoteSpecifications(Map<String, List<String>> selections, List<SpecRowValue> custom, Json rates) {
  final j = <String, dynamic>{};
  selections.forEach((k, v) {
    if (v.isEmpty) return;
    final r = k.trim();
    j[r] = {'options': v, 'value': v.join(', '), 'rates': rates[r] ?? <String, dynamic>{}};
  });
  for (final e in custom) {
    if (e.key.isEmpty || e.value.isEmpty) continue;
    final n = e.key.trim();
    j[n] = {'options': e.value, 'value': e.value.join(', '), 'rates': rates[n] ?? <String, dynamic>{}};
  }
  return j;
}

/// The multipart text fields of POST /products and PUT /products/:id, in
/// the web's order and string form. Files go under `productImages` (in
/// [ProductFormValues.images] order), `testReport`, `brochureImage`,
/// `productVideo`.
Map<String, String> buildProductFormFields(ProductFormValues v) {
  var brand = '';
  var grade = '';
  for (final e in v.customSpecs) {
    if (e.key.isEmpty) continue;
    final t = e.key.trim().toLowerCase();
    final n = _firstValue(e.value);
    if (brand.isEmpty && t == 'brand') brand = n;
    if (grade.isEmpty && t == 'grade') grade = n;
  }
  final category = v.category.trim().isEmpty ? 'General' : v.category.trim();
  final price = v.priceValue;
  final mrp = v.mrp.trim().isEmpty ? price : jsNumber(v.mrp.replaceAll(',', ''));
  final stock = _numOrZero(v.stockQuantity);
  final gst = v.gstPercentage;
  final tax = v.tax;
  final code = v.productCode.trim();

  final combos = brandGradeCombos(
    customSpecs: v.customSpecs,
    quoteSelections: v.quoteSelections,
    customQuotes: v.customQuotes,
    saved: v.savedCombos,
    deleted: v.deletedCombinations,
  );

  final order = <Json>[];
  var fileIndex = 0;
  for (final s in v.images.take(5)) {
    if (s.file != null) {
      order.add({'type': 'new', 'fileIndex': fileIndex});
      fileIndex += 1;
    } else if (s.existing != null) {
      order.add({'type': 'existing', ...s.existing!.toJson()});
    }
  }

  final out = <String, String>{
    'productType': (v.productType.trim().isEmpty ? 'primary' : v.productType.trim()).toLowerCase(),
    'productCategory': category,
    'subCategory': v.subCategory.trim(),
    'productName': v.name.trim(),
    'brand': brand,
    'grade': grade,
    // The web always sends productCode; the API fails on an empty code
    // (`(body.productCode || body.sku).trim()`), so a blank one is left out.
    if (code.isNotEmpty) 'productCode': code,
    'originalRate': jsNum(price),
    'price': jsNum(price),
    'mrpRate': jsNum(mrp),
    'mrp': jsNum(mrp),
    'isTaxInclusive': '${v.isTaxInclusive}',
    'gstPercentage': jsNum(gst),
    'cgstPercentage': jsNum(gst / 2),
    'sgstPercentage': jsNum(gst / 2),
    'taxAmount': jsNum(tax.totalTax),
    'baseRateExclTax': jsNum(tax.baseRate),
    'stock': jsNum(stock),
    'stockQuantity': jsNum(stock),
    'retailStockLimit': jsNum(_numOrZero(v.retailStockLimit)),
    'wholesaleStockLimit': jsNum(_numOrZero(v.wholesaleStockLimit)),
    'unit': v.unit.trim().isEmpty ? 'Per Piece' : v.unit.trim(),
    'videoDescription': v.videoDescription.trim(),
    if (v.description.isNotEmpty) 'description': v.description.trim(),
    'specificationFields': jsStringify(buildSpecificationFields(v.customSpecs)),
    'quoteSpecifications': jsStringify(buildQuoteSpecifications(v.quoteSelections, v.customQuotes, v.quoteRates)),
    'quoteOptionRates': jsStringify(v.quoteRates),
    'optionRates': jsStringify(
      buildOptionRates(
        combos: combos,
        loaded: v.loadedOptionRates,
        deleted: v.deletedCombinations,
        quoteRates: v.quoteRates,
      ),
    ),
    'existingProductImages': jsStringify([
      for (final s in v.images)
        if (s.existing != null) s.existing!.toJson(),
    ]),
    'productImagesOrder': jsStringify(order),
  };
  void single(SingleMediaValue m, String fileField, String existingField, String deleteField) {
    if (m.picked != null) return;
    if (m.existing != null) {
      out[existingField] = jsStringify(m.existing!.toJson());
    } else {
      out[deleteField] = 'true';
    }
  }

  single(v.testReport, 'testReport', 'existingTestReport', 'deleteTestReport');
  single(v.brochure, 'brochureImage', 'existingBrochureImage', 'deleteBrochureImage');
  single(v.video, 'productVideo', 'existingProductVideo', 'deleteProductVideo');
  out['offer'] = v.offer.trim();
  final pct = v.offerPercentage.trim();
  if (pct.isNotEmpty) {
    final n = jsNumber(pct);
    out['offerPercentage'] = n.isNaN ? pct : jsNum(n);
  }
  return out;
}

/// The files of the multipart body, in the web's order.
Map<String, List<PickedUpload>> buildProductFormFiles(ProductFormValues v) => {
  'productImages': [
    for (final s in v.images.take(5))
      if (s.file != null) s.file!,
  ],
  'testReport': [?v.testReport.picked],
  'brochureImage': [?v.brochure.picked],
  'productVideo': [?v.video.picked],
}..removeWhere((_, files) => files.isEmpty);
