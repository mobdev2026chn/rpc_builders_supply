import 'dart:convert';

import '../../../core/utils/json.dart';
import '../../../data/models/catalog.dart';

// Literal ports of the public website's product page (`Fw`, /products/:id)
// data logic: how it normalises a product, which quote-specification chips it
// offers, how a chip selection re-prices the product, the gallery, documents,
// reviews, FAQ and the "Recommended Products" rail. Kept free of widgets so it
// can be unit-tested.

/// JavaScript truthiness (`!!value`).
bool jsTruthy(dynamic v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// `a || b || …` — the first truthy value, else the last one.
dynamic jsOr(List<dynamic> values) {
  for (final v in values) {
    if (jsTruthy(v)) return v;
  }
  return values.isEmpty ? null : values.last;
}

/// `Number(v)`; null stands for NaN.
num? jsNumber(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.isNaN ? null : v;
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final t = v.trim();
    return t.isEmpty ? 0 : num.tryParse(t);
  }
  return null;
}

/// `Number(v) || 0`.
num jsNum(dynamic v) => jsNumber(v) ?? 0;

/// How JavaScript prints a number in a template string: 18 → "18", 2.5 → "2.5".
String jsNumStr(num v) {
  if (v is int) return '$v';
  if (v.isFinite && v == v.roundToDouble()) return v.toInt().toString();
  return '$v';
}

/// `String(v)` for the values a product document holds.
String jsString(dynamic v) {
  if (v == null) return '';
  if (v is String) return v;
  if (v is num) return jsNumStr(v);
  if (v is List) return v.map(jsString).join(',');
  if (v is Map) return '[object Object]';
  return '$v';
}

/// `Math.round` (halves round up).
int jsRound(num v) => (v + 0.5).floor();

/// `typeof v === 'string' ? JSON.parse(v) : v`, falling back to `{}`.
dynamic _parsed(dynamic v) {
  if (v is String) {
    try {
      return jsonDecode(v);
    } catch (_) {
      return <String, dynamic>{};
    }
  }
  return v;
}

/// `slugify` / `Dw` from the website.
String webSlug(String value) => slugify(value);

String _url(dynamic v) {
  if (v is Map) return jsString(jsOr([v['url'], v['src']]));
  if (v is String) return v;
  return '';
}

/// `typeof v === 'object' ? v.url : v` — null when that is empty.
String? _objUrl(dynamic v) {
  final out = v is Map ? jsString(v['url']) : jsString(v);
  return out.isEmpty ? null : out;
}

class QuoteSpecGroup {
  const QuoteSpecGroup(this.name, this.options);
  final String name;
  final List<String> options;
}

/// A rate for one quote option or a Brand + Grade pair.
class WebRate {
  const WebRate(this.price, this.mrp);
  final num price;
  final num? mrp;
}

/// The website's Brand + Grade combination match (`R`): its rate plus the
/// media the admin attached to that combination.
class WebComboRate {
  const WebComboRate({
    required this.price,
    this.mrp,
    this.images = const [],
    this.testReport,
    this.brochure,
    this.video,
    this.videoDescription = '',
  });

  final num price;
  final num? mrp;
  final List<dynamic> images;
  final dynamic testReport;
  final dynamic brochure;
  final dynamic video;
  final String videoDescription;
}

/// Price shown for the current selection (`effectivePrice`, `effectiveMrp`,
/// `priceOverrideOption`).
class WebPrice {
  const WebPrice(this.price, this.mrp, this.label);
  final num price;
  final num mrp;
  final String? label;
}

class GalleryView {
  const GalleryView(this.view, this.src);
  final String view;
  final String src;
}

class WebDocument {
  const WebDocument(this.title, this.url, this.type);
  final String title;
  final String url;
  final String type;

  /// The small caption under the title.
  String get caption => type == 'brochure' ? 'Official Brochure' : 'Technical Sheet';
}

class WebReview {
  const WebReview({required this.name, required this.role, required this.quote, required this.rating, this.avatar = ''});
  final String name;
  final String role;
  final String quote;
  final num rating;
  final String avatar;
}

/// The product as the product page normalises it (`l` in `Fw`).
class WebProduct {
  WebProduct(this.raw, {this.routeId = ''});

  final Json raw;

  /// The `:id` from the URL, used when the document has no id.
  final String routeId;

  String get id => jsString(jsOr([raw['_id'], raw['id'], routeId]));
  String get name => jsString(jsOr([raw['productName'], raw['name'], 'Product']));

  String get category {
    final pc = raw['productCategory'];
    if (pc is String) return pc;
    final c = raw['category'];
    if (c is Map) return jsString(jsOr([c['Title'], c['name'], '']));
    if (c == null && raw.containsKey('category')) return '';
    return jsString(jsOr([c, 'General']));
  }

  String get subCategory => jsString(raw['subCategory']);

  dynamic get _rawPrice => raw.containsKey('originalRate') ? raw['originalRate'] : jsOr([raw['price'], 0]);

  /// `price` — the base rate.
  num get price => jsNum(_rawPrice);

  /// `mrp`.
  num get mrp => jsNum(raw.containsKey('mrpRate') ? raw['mrpRate'] : jsOr([raw['mrp'], _rawPrice]));

  /// MRP used when no option rate applies: `mrpRate ?? mrp`.
  num get baseMrp => raw['mrpRate'] != null ? jsNum(raw['mrpRate']) : mrp;

  dynamic get _stock => raw.containsKey('stock')
      ? raw['stock']
      : raw.containsKey('stockQuantity')
      ? raw['stockQuantity']
      : null;

  /// `stockQuantity` — null when the product carries no stock figure.
  num? get stockQuantity => _stock == null ? null : jsNum(_stock);

  bool get inStock => _stock == null || jsNum(_stock) > 0;

  String get unit => jsString(jsOr([raw['unit'], '']));
  String get brand => jsString(jsOr([raw['brand'], '']));
  String get grade => jsString(jsOr([raw['grade'], '']));
  String get productCode => jsString(jsOr([raw['productCode'], raw['sku'], '']));
  String get description => jsString(jsOr([raw['description'], '']));
  String get offer => jsString(jsOr([raw['offer'], '']));
  num get offerPercentage => jsNum(jsOr([raw['offerPercentage'], 0]));

  /// `rating` when set (the stars next to the title).
  num? get rating => jsTruthy(raw['rating']) ? jsNum(raw['rating']) : null;

  bool get isTaxInclusive => !raw.containsKey('isTaxInclusive') || jsTruthy(raw['isTaxInclusive']);

  /// `xe` — the rate excludes GST.
  bool get isTaxExclusive => !isTaxInclusive;

  num? _percent(String key) => raw.containsKey(key) ? jsNumber(raw[key]) : null;
  num? get gstPercentage => _percent('gstPercentage');
  num? get cgstPercentage => _percent('cgstPercentage');
  num? get sgstPercentage => _percent('sgstPercentage');

  /// `u` — a positive GST percentage is set.
  bool get hasGst {
    final g = gstPercentage;
    return g != null && g.isFinite && g > 0;
  }

  Json get optionRates {
    final v = _parsed(jsOr([raw['optionRates'], <String, dynamic>{}]));
    return v is Map ? asJson(v) : <String, dynamic>{};
  }

  /// `_deletedCombinations`, lower-cased.
  Set<String> get deletedCombinations {
    final d = optionRates['_deletedCombinations'];
    if (d is! List) return {};
    return d.map((e) => jsString(e).toLowerCase().trim()).toSet();
  }

  /// `images` — productImages, else images, else [image], as URLs.
  List<String> get imageUrls {
    final pi = raw['productImages'];
    final im = raw['images'];
    final List<dynamic> list = pi is List && pi.isNotEmpty
        ? pi
        : im is List && im.isNotEmpty
        ? im
        : jsTruthy(raw['image'])
        ? [raw['image']]
        : const [];
    return list.map((e) => e is Map && jsTruthy(e['url']) ? jsString(e['url']) : jsString(e)).toList();
  }

  String? get image => imageUrls.isEmpty ? null : imageUrls.first;

  String? get _brochure {
    final b = raw['brochureImage'], c = raw['brochure'];
    final v = jsOr([
      b is Map ? b['url'] : null,
      c is Map ? c['url'] : null,
      b is String ? b : null,
      c is String ? c : null,
    ]);
    return jsTruthy(v) ? jsString(v) : null;
  }

  String? get _testReport {
    final t = raw['testReport'];
    final v = jsOr([t is Map ? t['url'] : null, t is String ? t : null]);
    return jsTruthy(v) ? jsString(v) : null;
  }

  String? get _video {
    final pv = raw['productVideo'], v = raw['video'];
    final out = jsOr([
      pv is Map ? pv['url'] : null,
      raw['videoUrl'],
      pv is String ? pv : null,
      v is String ? v : (v is Map ? v['url'] : null),
    ]);
    return jsTruthy(out) ? jsString(out) : null;
  }

  // ── Quote specifications (the chips) ──────────────────────────────────

  /// `ue` — quote-specification groups with their options, in order.
  List<QuoteSpecGroup> get quoteSpecGroups {
    final groups = <String, Set<String>>{};
    final t = _parsed(jsOr([raw['quoteSpecifications'], raw['quoteSpecs']]));
    if (t is List && t.isNotEmpty) {
      for (final item in t) {
        if (item is! Map) continue;
        final key = jsOr([item['name'], item['key'], item['fieldName']]);
        if (!jsTruthy(key)) continue;
        final n = jsString(key).trim();
        if (n.isEmpty) continue;
        final set = groups.putIfAbsent(n, () => <String>{});
        set.addAll(parseOptions(item.containsKey('value') ? item['value'] : item['options']).where((o) => o.isNotEmpty));
      }
    } else if (t is Map && t.isNotEmpty) {
      t.forEach((k, v) {
        final key = '$k';
        if (key.trim().isEmpty || v == null || jsString(v).trim().isEmpty) return;
        final set = groups.putIfAbsent(key.trim(), () => <String>{});
        final src = v is Map ? jsOr([v['options'], v['value'], '']) : (v is List ? '' : v);
        set.addAll(parseOptions(src).where((o) => o.isNotEmpty));
      });
    }
    return [
      for (final e in groups.entries)
        if (e.value.isNotEmpty) QuoteSpecGroup(e.key, e.value.toList()),
    ];
  }

  /// The chips selected when the page opens: the first option of each group.
  Map<String, String> get defaultSelection => {for (final g in quoteSpecGroups) g.name: g.options.first};

  /// `pe` — the brand picked among the quote specifications.
  static String selectedBrand(Map<String, String> selection) {
    for (final e in selection.entries) {
      if (RegExp('brand', caseSensitive: false).hasMatch(e.key) && e.value.isNotEmpty) return e.value.trim();
    }
    return '';
  }

  /// `L` — the grade picked among the quote specifications.
  static String selectedGrade(Map<String, String> selection) {
    final re = RegExp(r'^grade$|cement grade|steel grade', caseSensitive: false);
    for (final e in selection.entries) {
      if (re.hasMatch(e.key) && e.value.isNotEmpty) return e.value.trim();
    }
    return '';
  }

  /// Options offered in the "Quote Specifications" sheet: grade / standard /
  /// type options deleted for the picked brand are hidden.
  List<String> sheetOptions(QuoteSpecGroup group, String brand) {
    if (!RegExp('grade|standard|type', caseSensitive: false).hasMatch(group.name) || brand.isEmpty) {
      return group.options;
    }
    final b = brand.toLowerCase().trim();
    final deleted = deletedCombinations;
    return group.options.where((o) {
      final n = o.toLowerCase().trim();
      return !deleted.contains('$b::$n') && !deleted.contains('$b + $n');
    }).toList();
  }

  // ── Pricing ───────────────────────────────────────────────────────────

  static WebRate? _rateObject(dynamic t) {
    if (t is Map && (jsNum(t['price']) > 0 || jsNum(t['mrp']) > 0)) {
      return WebRate(jsNum(jsOr([t['price'], 0])), jsTruthy(t['mrp']) ? jsNum(t['mrp']) : jsNum(jsOr([t['price'], 0])));
    }
    return null;
  }

  /// `me(spec, option)` — the rate the admin set for one quote option.
  WebRate? quoteOptionRate(String spec, String option) {
    if (option.isEmpty) return null;
    final n = option.trim(), r = spec.trim();
    final f = optionRates;

    WebRate? fromTable(dynamic table) {
      if (table is! Map) return null;
      final e = jsOr([table[r], table[r.toLowerCase()]]);
      if (e is Map && jsTruthy(e[n])) return _rateObject(e[n]);
      return null;
    }

    if (jsTruthy(f['_quoteOptionRates'])) {
      final q = fromTable(f['_quoteOptionRates']);
      if (q != null) return q;
    }
    if (jsTruthy(raw['quoteOptionRates'])) {
      final q = fromTable(_parsed(raw['quoteOptionRates']));
      if (q != null) return q;
    }
    final specs = _parsed(jsOr([raw['quoteSpecifications'], raw['quoteSpecs']]));
    if (specs is Map) {
      final e = jsOr([specs[r], specs[r.toLowerCase()]]);
      if (e is Map && e['rates'] is Map && jsTruthy(e['rates'][n])) {
        final q = _rateObject(e['rates'][n]);
        if (q != null) return q;
      }
    }

    WebRate? fromKey(String key) {
      final t = jsOr([f[key], f[key.toLowerCase()]]);
      if (t is Map && jsNum(t['price']) > 0) {
        return WebRate(jsNum(t['price']), jsTruthy(t['mrp']) ? jsNum(t['mrp']) : jsNum(t['price']));
      }
      if (t is num && t > 0) {
        final m = jsOr([f['$key::mrp'], f['${key.toLowerCase()}::mrp']]);
        return WebRate(t, jsTruthy(m) ? jsNum(m) : t);
      }
      return null;
    }

    if (r.isNotEmpty) {
      final q = fromKey('$r::$n');
      if (q != null) return q;
    }
    return fromKey(n);
  }

  /// `R` — the Brand + Grade combination rate.
  WebComboRate? comboRate(String brand, String grade) {
    if (brand.isEmpty && grade.isEmpty) return null;
    final e = brand.trim(), t = grade.trim(), n = e.toLowerCase(), r = t.toLowerCase();
    final f = optionRates;
    final deleted = deletedCombinations;
    if (n.isNotEmpty && r.isNotEmpty && (deleted.contains('$n::$r') || deleted.contains('$n + $r'))) return null;

    WebComboRate fromObject(Map o, num? mrp) => WebComboRate(
      price: jsNum(jsOr([o['price'], 0])),
      mrp: mrp,
      images: o['images'] is List ? o['images'] as List : const [],
      testReport: jsTruthy(o['testReport']) ? o['testReport'] : null,
      brochure: jsTruthy(o['brochure']) ? o['brochure'] : null,
      video: jsTruthy(o['video']) ? o['video'] : null,
      videoDescription: jsString(jsOr([o['videoDescription'], ''])),
    );

    for (final key in ['$e::$t', '$e + $t', '$e|$t', '$n::$r', '$n + $r', '$n|$r']) {
      final v = f[key];
      if (v == null) continue;
      final mrpKey = '$key::mrp';
      if (v is Map) {
        final mrp = jsTruthy(v['mrp']) ? jsNum(v['mrp']) : (f.containsKey(mrpKey) ? jsNum(f[mrpKey]) : null);
        return fromObject(v, mrp);
      }
      if (v is num && v > 0) {
        return WebComboRate(price: v, mrp: f.containsKey(mrpKey) ? jsNum(f[mrpKey]) : null);
      }
    }
    final combos = f['_brandGradeCombinations'];
    if (combos is List) {
      for (final c in combos) {
        if (c is! Map) continue;
        final cb = c['brand'] is String ? (c['brand'] as String).toLowerCase().trim() : null;
        final cg = c['grade'] is String ? (c['grade'] as String).toLowerCase().trim() : null;
        if ((n.isEmpty || cb == n) && (r.isEmpty || cg == r)) {
          return fromObject(c, jsTruthy(c['mrp']) ? jsNum(c['mrp']) : null);
        }
      }
    }
    if (n.isNotEmpty && r.isNotEmpty) {
      for (final entry in f.entries) {
        if (entry.key.startsWith('_')) continue;
        final o = entry.key.toLowerCase();
        if (!o.contains(n) || !o.contains(r)) continue;
        final a = entry.value;
        if (a is Map) return fromObject(a, jsTruthy(a['mrp']) ? jsNum(a['mrp']) : null);
        if (a is num && a > 0) return WebComboRate(price: a);
      }
    }
    return null;
  }

  /// `effectivePrice` / `effectiveMrp` / `priceOverrideOption`: a quote
  /// option rate first, then the Brand + Grade rate, then the base rate.
  WebPrice effectivePrice(Map<String, String> selection) {
    for (final e in selection.entries) {
      if (e.value.isEmpty) continue;
      final r = quoteOptionRate(e.key, e.value);
      if (r != null && r.price > 0) {
        final mrp = r.mrp ?? 0;
        return WebPrice(r.price, mrp != 0 ? mrp : r.price, '${e.key}: ${e.value}');
      }
    }
    final brand = selectedBrand(selection), grade = selectedGrade(selection);
    final combo = comboRate(brand, grade);
    if (combo != null && combo.price > 0) {
      final mrp = combo.mrp ?? 0;
      final parts = [brand, grade].where((s) => s.isNotEmpty).toList();
      return WebPrice(combo.price, mrp != 0 ? mrp : combo.price, parts.isEmpty ? 'Brand & Grade' : parts.join(' + '));
    }
    return WebPrice(price, baseMrp, null);
  }

  /// `be` — the rate shown (and added to the cart): GST is added on top when
  /// the rate excludes tax.
  num displayPrice(num effective) =>
      hasGst && isTaxExclusive ? jsRound(effective * (1 + gstPercentage! / 100)) : effective;

  /// `ye` — the "-N% OFF" badge.
  num? discountPercent(WebPrice p) {
    if (p.mrp != 0 && p.mrp > p.price) return jsRound((p.mrp - p.price) / p.mrp * 100);
    return offerPercentage > 0 ? offerPercentage : null;
  }

  /// The GST note under the price.
  String get gstNote {
    final g = jsNumStr(gstPercentage ?? 0);
    return isTaxExclusive ? 'Base Rate (GST $g% Included Above)' : 'Inclusive of all taxes';
  }

  String get gstSplit {
    final g = jsNumStr(gstPercentage ?? 0);
    final c = cgstPercentage, s = sgstPercentage;
    final split = jsTruthy(c) && jsTruthy(s) ? ' (CGST ${jsNumStr(c!)}% + SGST ${jsNumStr(s!)}%)' : '';
    return 'GST $g%$split';
  }

  // ── Gallery, documents, video ─────────────────────────────────────────

  /// `Se` — combination images, product images, then the category image.
  /// An empty list means "no image" (the site shows a placeholder).
  List<GalleryView> gallery({WebComboRate? combo, String? categoryImage}) {
    final out = <GalleryView>[];
    void addAll(dynamic list, {bool useView = false}) {
      if (list is! List) return;
      for (var i = 0; i < list.length; i++) {
        final t = list[i];
        final src = _url(t);
        if (src.isEmpty) continue;
        final view = t is Map
            ? jsString(jsOr([if (useView) t['view'], t['name'], 'View ${i + 1}']))
            : 'View ${i + 1}';
        out.add(GalleryView(view, src));
      }
    }

    addAll(combo?.images);
    addAll(raw['productImages']);
    final images = imageUrls;
    if (images.isNotEmpty) {
      addAll(images, useView: true);
    }
    if (out.isEmpty && categoryImage != null && categoryImage.isNotEmpty) {
      out.add(GalleryView('${category.isEmpty ? 'Category' : category} Image', categoryImage));
    }
    final seen = <String>{};
    return out.where((g) => seen.add(g.src)).toList();
  }

  String? brochureUrl(WebComboRate? combo) {
    if (jsTruthy(combo?.brochure)) return _objUrl(combo!.brochure);
    final v = jsOr([_brochure, raw['brochureUrl']]);
    return jsTruthy(v) ? jsString(v) : null;
  }

  String brochureTitle(WebComboRate? combo, String? rateLabel) {
    final b = combo?.brochure;
    if (jsTruthy(b)) {
      if (b is Map && jsTruthy(b['name'])) return jsString(b['name']);
      if (rateLabel != null) return '$name ($rateLabel) Brochure';
    }
    return jsString(jsOr([raw['brochureName'], '$name Official Brochure']));
  }

  String? testReportUrl(WebComboRate? combo) {
    if (jsTruthy(combo?.testReport)) return _objUrl(combo!.testReport);
    final v = jsOr([_testReport, raw['testReportUrl'], raw['pdfUrl']]);
    return jsTruthy(v) ? jsString(v) : null;
  }

  String testReportTitle(WebComboRate? combo, String? rateLabel) {
    final t = combo?.testReport;
    if (jsTruthy(t)) {
      if (t is Map && jsTruthy(t['name'])) return jsString(t['name']);
      if (rateLabel != null) return '$name ($rateLabel) Test Report';
    }
    return jsString(jsOr([raw['testReportName'], '$name Technical Test Report']));
  }

  /// `We` — the Documents tab.
  List<WebDocument> documents(WebComboRate? combo, String? rateLabel) {
    final docs = raw['documents'];
    if (docs is List && docs.isNotEmpty) {
      return [
        for (final d in docs)
          if (d is Map && jsTruthy(d['url']))
            WebDocument(jsString(jsOr([d['title'], 'Download PDF'])), jsString(d['url']), jsString(d['type'])),
      ];
    }
    final b = brochureUrl(combo), t = testReportUrl(combo);
    return [
      if (b != null) WebDocument(brochureTitle(combo, rateLabel), b, 'brochure'),
      if (t != null) WebDocument(testReportTitle(combo, rateLabel), t, 'testReport'),
    ];
  }

  String? videoUrl(WebComboRate? combo) {
    if (jsTruthy(combo?.video)) return _objUrl(combo!.video);
    return _video;
  }

  String videoTitle(WebComboRate? combo, String? rateLabel) {
    if (jsTruthy(combo?.video) && rateLabel != null) return '$name ($rateLabel) Video Demo';
    return jsString(jsOr([raw['videoTitle'], '$name Video Demo']));
  }

  String videoDescription(WebComboRate? combo) {
    if (combo != null && combo.videoDescription.isNotEmpty) return combo.videoDescription;
    final v = raw['video'];
    return jsString(jsOr([raw['videoDescription'], v is Map ? v['description'] : null, raw['videoDesc'], '']));
  }

  // ── Specifications ────────────────────────────────────────────────────

  Map<String, dynamic> get _specMap {
    final out = <String, dynamic>{};
    final fields = raw['specificationFields'];
    final specs = raw['specifications'];
    if (fields is List) {
      for (final e in fields) {
        if (e is Map && jsTruthy(e['name'])) out[jsString(e['name'])] = e['value'];
      }
    } else if (specs is List) {
      for (final e in specs) {
        if (e is! Map) continue;
        final k = jsOr([e['fieldName'], e['fieldKey'], e['name']]);
        if (jsTruthy(k)) out[jsString(k)] = e['value'];
      }
    } else if (specs is Map) {
      out.addAll(asJson(specs));
    } else if (raw['specs'] is Map) {
      out.addAll(asJson(raw['specs']));
    }
    return out;
  }

  static String _display(dynamic v) => v is List ? v.map(jsString).join(', ') : jsString(v);

  /// `de` — rows of the Specifications tab.
  List<MapEntry<String, String>> get specRows {
    final rows = <MapEntry<String, String>>[];
    _specMap.forEach((k, v) {
      if (k.isNotEmpty && v != null && jsString(v).trim().isNotEmpty) rows.add(MapEntry(k, _display(v)));
    });
    final fields = raw['specificationFields'];
    if (fields is List) {
      for (final e in fields) {
        if (e is! Map || !jsTruthy(e['name'])) continue;
        final n = jsString(e['name']);
        if (rows.any((r) => r.key.toLowerCase() == n.toLowerCase())) continue;
        final value = jsTruthy(e['value'])
            ? _display(e['value'])
            : (e['options'] is List ? (e['options'] as List).map(jsString).join(', ') : '');
        rows.add(MapEntry(n, value));
      }
    }
    return rows;
  }

  // ── Cart ──────────────────────────────────────────────────────────────

  /// The cart line id the site builds, so the same product with another
  /// selection or picture stays on its own line.
  String cartLineId(Map<String, String> selection, {String? rateLabel, int imageIndex = 0}) {
    final picked = selection.entries.where((e) => e.value.isNotEmpty).map((e) => '${e.key}_${e.value}').join('__');
    return '$id::combo_${rateLabel ?? 'std'}::quote_${picked.isEmpty ? 'std' : picked}::img_$imageIndex::std::std';
  }

  /// The "Quote Specs" a cart line shows: the picked quote options, else the
  /// first four specification rows (`specsSummary`).
  Map<String, String> cartSpecs(Map<String, String> selection) {
    final picked = {for (final e in selection.entries) if (e.value.isNotEmpty) e.key: e.value};
    if (picked.isNotEmpty) return picked;
    return {for (final r in specRows.take(4)) r.key: r.value};
  }

  /// The cart line's `specsSummary`: [cartSpecs] as `k: v • …`.
  String cartSpecsSummary(Map<String, String> selection) =>
      cartSpecs(selection).entries.map((e) => '${e.key}: ${e.value}').join(' • ');

  /// The cart line's `specs` (`specifications || specs`), sent with the RFQ;
  /// null when the product has neither.
  Map<String, String>? get cartLineSpecs {
    final s = jsTruthy(raw['specifications']) ? raw['specifications'] : raw['specs'];
    return s is Map ? {for (final e in asJson(s).entries) e.key: jsString(e.value)} : null;
  }

  /// Highest quantity the stepper allows.
  int get maxQuantity {
    final s = stockQuantity;
    return s != null && s != 0 ? s.toInt() : 999999;
  }

  // ── Reviews / FAQ ─────────────────────────────────────────────────────

  /// `Ge` — up to eight reviews: the product's own, else reviews from
  /// GET /reviews that name this product.
  List<WebReview> reviews(List<Json> allReviews) {
    final own = raw['customerReviews'] is List
        ? raw['customerReviews'] as List
        : raw['reviewsData'] is List
        ? raw['reviewsData'] as List
        : const [];
    final linked = allReviews.where((e) {
      final p = e['product'];
      final pid = jsOr([e['productId'], p is Map ? p['_id'] : null, p is Map ? p['id'] : null, p is Map ? null : p]);
      return jsTruthy(pid) && jsString(pid) == id;
    }).toList();
    final source = own.isNotEmpty ? own : linked;
    return source
        .whereType<Map>()
        .where((e) => jsTruthy(jsOr([e['reviewText'], e['quote'], e['text'], e['comment']])))
        .take(8)
        .map((e) => WebReview(
              name: jsString(jsOr([e['customerName'], e['name'], 'RPC Customer'])),
              role: jsString(jsOr([e['roleorlocation'], e['role'], e['location'], 'Verified customer'])),
              quote: jsString(jsOr([e['reviewText'], e['quote'], e['text'], e['comment']])),
              rating: jsNum(jsOr([e['rating'], e['avgRating'], 5])),
              avatar: jsString(jsOr([e['avatar'], ''])),
            ))
        .toList();
  }

  /// `Ke` — the FAQ.
  List<MapEntry<String, String>> faqs({required bool hasDocuments}) => [
    MapEntry(
      'How do I request a quote for $name?',
      'Choose the quantity and required specifications, then add the material to your Quote Cart. Our team will '
          'confirm live pricing, availability, and the final quote.',
    ),
    const MapEntry(
      'Can I order this material in bulk?',
      'Yes. Add the required quantity to your quote request. Bulk availability, vehicle capacity, and delivery '
          'scheduling are confirmed before the order is processed.',
    ),
    MapEntry(
      'Can I review specifications before ordering?',
      hasDocuments
          ? 'Yes. Use the brochure or technical report above to review the available material information. You can '
                'also include specific requirements in your quote request.'
          : 'Yes. Add your technical requirements in the quote request and our team will share the applicable '
                'product information before finalising the order.',
    ),
    if (hasGst)
      MapEntry(
        'Is GST included in the listed price?',
        isTaxExclusive
            ? 'GST is added as applicable. The final GST breakdown is shown with your confirmed quote.'
            : 'The listed rate is marked as inclusive of tax. The final GST breakdown is shown with your confirmed '
                  'quote.',
      ),
  ];

  // ── Recommended products ──────────────────────────────────────────────

  /// `Ue` — every other active product: same brand and grade first, then the
  /// same category or brand, then the rest.
  List<Product> related(List<Product> all, {String brand = '', String grade = ''}) {
    final b = (brand.isNotEmpty ? brand : this.brand).toLowerCase().trim();
    final g = (grade.isNotEmpty ? grade : this.grade).toLowerCase().trim();
    final own = category.toLowerCase().trim();
    final first = <Product>[], second = <Product>[], rest = <Product>[];
    for (final p in all) {
      if (p.raw['isActive'] == false || p.id == id) continue;
      final w = WebProduct(p.raw);
      final sameBrand = b.isNotEmpty && w.brand.toLowerCase().trim() == b;
      if (sameBrand && g.isNotEmpty && w.grade.toLowerCase().trim() == g) {
        first.add(p);
      } else if (w.category.toLowerCase().trim() == own || sameBrand) {
        second.add(p);
      } else {
        rest.add(p);
      }
    }
    return [...first, ...second, ...rest];
  }

  static String relatedTitle(String brand, String grade) {
    if (brand.isNotEmpty && grade.isNotEmpty) return 'Products matching $brand • $grade';
    if (brand.isNotEmpty) return 'More Products from $brand';
    return 'Related Products & Building Materials';
  }
}

/// Price / MRP / picture of a card in the "Recommended Products" rail.
class RelatedCardData {
  RelatedCardData(Product p)
    : price = jsNum(p.raw.containsKey('originalRate') ? p.raw['originalRate'] : jsOr([p.raw['price'], 0])),
      mrp = (() {
        final rawMrp = p.raw.containsKey('mrpRate') ? p.raw['mrpRate'] : p.raw['mrp'];
        return jsTruthy(rawMrp) ? jsNum(rawMrp) : null;
      })(),
      image = _firstImage(p.raw);

  final num price;
  final num? mrp;
  final String? image;

  int? get discount => mrp != null && mrp! > price ? jsRound((mrp! - price) / mrp! * 100) : null;

  static String? _firstImage(Json raw) {
    String first(dynamic list) {
      if (list is! List || list.isEmpty) return '';
      return _url(list.first);
    }

    final v = jsOr([first(raw['productImages']), first(raw['images']), _url(raw['image'])]);
    return jsTruthy(v) ? jsString(v) : null;
  }
}

/// The category picture used when a product has no images (`f`).
String? categoryImageFor(String category, List<Json> categories) {
  if (category.isEmpty) return null;
  final slug = webSlug(category);
  for (final c in categories) {
    final name = jsString(jsOr([c['Title'], c['title'], c['name'], ''])).trim();
    if (webSlug(name) != slug && name.toLowerCase() != category.toLowerCase()) continue;
    final ci = c['categoryImage'], im = c['image'];
    final url = jsOr([
      ci is Map ? ci['url'] : null,
      im is Map ? im['url'] : null,
      ci is String ? ci : null,
      im is String ? im : null,
    ]);
    return jsTruthy(url) ? jsString(url) : null;
  }
  return null;
}
