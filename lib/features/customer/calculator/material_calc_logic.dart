import '../../../core/utils/json.dart';
import '../widgets/web_format.dart';

/// Material Calculator logic, ported line by line from the public website
/// (/material-calculator → `HC`, /material-calculator/calc → `ow`). Every
/// number is a double so the JavaScript arithmetic, rounding and string
/// output (`${n}`, `toFixed`, `toLocaleString('en-IN')`) come out the same.

// ── JavaScript value helpers ────────────────────────────────────────────────

/// `Number(value)` for a text field: blank → 0, junk → NaN.
double jsNumber(String value) {
  final t = value.trim();
  if (t.isEmpty) return 0;
  return double.tryParse(t) ?? double.nan;
}

/// `Number(value)` for a JSON value.
double jsNumberOf(dynamic value) {
  if (value == null) return 0; // Number(null) === 0
  if (value is num) return value.toDouble();
  if (value is bool) return value ? 1 : 0;
  if (value is String) return jsNumber(value);
  return double.nan;
}

/// `x || 0` for a number (NaN and 0 are falsy).
double orZero(double v) => v.isNaN ? 0 : v;

/// `Number(text) || 0`.
double numOrZero(String text) => orZero(jsNumber(text));

/// JavaScript truthiness of a JSON value.
bool jsTruthy(dynamic v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// `${n}` for a number: 10 → "10", 1.25 → "1.25".
String jsNum(num n) {
  final d = n.toDouble();
  if (d.isNaN) return 'NaN';
  if (d.isInfinite) return d > 0 ? 'Infinity' : '-Infinity';
  if (d == d.truncateToDouble() && d.abs() < 1e21) return d.toInt().toString();
  return d.toString();
}

/// `` `${value}` `` for a JSON value (arrays print comma-joined).
String jsString(dynamic v) {
  if (v == null) return '';
  if (v is num) return jsNum(v);
  if (v is List) return v.map(jsString).join(',');
  return v.toString();
}

/// `n.toFixed(digits)`.
String toFixed(double n, int digits) {
  if (n.isNaN) return 'NaN';
  if (n.isInfinite) return n > 0 ? 'Infinity' : '-Infinity';
  return n.toStringAsFixed(digits);
}

/// `Math.ceil` / `Math.round` keeping Infinity and NaN like JavaScript.
double jsCeil(double v) => v.isFinite ? v.ceilToDouble() : v;
double jsRound(double v) => v.isFinite ? (v + 0.5).floorToDouble() : v;

/// `n.toLocaleString('en-IN')`.
String locale(double n) => n.isFinite ? WebFmt.locale(n) : jsNum(n);

/// IC: lower-case, "&" → "and", letters and digits only.
String calcKey(String? value) =>
    (value ?? '').toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^a-z0-9]'), '');

/// LC: loose category match (equal, or one key contains the other).
bool looseMatch(String? a, String? b) {
  final n = calcKey(a), r = calcKey(b);
  if (n.isEmpty || r.isEmpty) return false;
  return n == r || n.contains(r) || r.contains(n);
}

/// JC: case-insensitive, trimmed equality.
bool sameName(String? a, String? b) => (a ?? '').toLowerCase().trim() == (b ?? '').toLowerCase().trim();

/// RC / YC: an image value (URL string or `{url|src|secure_url}`).
String imageUrlOf(dynamic v) {
  if (v == null || v == false || v == '') return '';
  if (v is String) return v.trim();
  if (v is Map) {
    final m = asJson(v);
    for (final k in const ['url', 'src', 'secure_url']) {
      final u = m[k];
      if (jsTruthy(u)) return u.toString().trim();
    }
  }
  return '';
}

/// zC / XC: first product image (productImages, images, image, categoryImage).
String productImageOf(Json raw) {
  for (final key in const ['productImages', 'images']) {
    final list = raw[key];
    if (list is List) {
      for (final i in list) {
        final u = imageUrlOf(i);
        if (u.isNotEmpty) return u;
      }
    }
  }
  final single = imageUrlOf(raw['image']);
  return single.isNotEmpty ? single : imageUrlOf(raw['categoryImage']);
}

/// The product's category name as the calculator reads it.
String productCategoryOf(Json raw) {
  final pc = raw['productCategory'];
  if (pc is String && pc.trim().isNotEmpty) return pc.trim();
  final c = raw['category'];
  if (c is Map) {
    final m = asJson(c);
    final n = (jsTruthy(m['Title']) ? m['Title'] : (jsTruthy(m['name']) ? m['name'] : '')).toString().trim();
    if (n.isNotEmpty) return n;
  }
  if (c is String && c.trim().isNotEmpty) return c.trim();
  return 'General';
}

// ── Category picker (HC) ────────────────────────────────────────────────────

/// VC / ZC: stock photos for the six built-in calculators.
const calculatorStockImages = <String, String>{
  'Blue Metal': 'https://images.unsplash.com/photo-1578844251758-2f71da64c96f?w=800&auto=format&fit=crop&q=80',
  'Cement': 'https://images.unsplash.com/photo-1589939705384-5185137a7f0f?w=800&auto=format&fit=crop&q=80',
  'Steel & Rebar': 'https://images.unsplash.com/photo-1535813547-99c456a41d4a?w=800&auto=format&fit=crop&q=80',
  'Bricks': 'https://images.unsplash.com/photo-1590069261209-f8e9b8642343?w=800&auto=format&fit=crop&q=80',
  'Blocks': 'https://images.unsplash.com/photo-1584463699043-421b44615a1a?w=800&auto=format&fit=crop&q=80',
  'Construction Chemicals': 'https://images.unsplash.com/photo-1562259949-e8e7689d7828?w=800&auto=format&fit=crop&q=80',
};

/// QC: stock photo for a category (Blue Metal when nothing matches).
String stockImageFor(String? category) {
  final key = calculatorStockImages.keys.where((k) => looseMatch(k, category)).firstOrNull;
  return calculatorStockImages[key ?? 'Blue Metal']!;
}

const _calculatorDescriptions = <String, String>{
  'Blue Metal': 'Estimate sand, aggregate, and gravel quantities for concrete and plaster.',
  'Cement': 'Calculate cement bags, sand, and aggregate for columns, slabs, and plaster.',
  'Steel & Rebar': 'Compute TMT steel weight using the D2/162 formula for your BOM.',
  'Bricks': 'Number of bricks and mortar needed for walls of any thickness.',
  'Blocks': 'AAC / concrete block calculator with adhesive and mortar quantities.',
  'Construction Chemicals': 'Estimate waterproofing, sealant, and admixture quantity by coverage area.',
};

String calculatorDescription(String name) {
  final key = _calculatorDescriptions.keys.where((k) => looseMatch(k, name)).firstOrNull;
  return key == null ? 'Calculate quantities for this category.' : _calculatorDescriptions[key]!;
}

/// One card on the Material Calculators page.
class CalcCategory {
  const CalcCategory({required this.name, required this.image, required this.productCount});
  final String name;
  final String image;
  final int productCount;
}

/// HC's category list: catalogue categories (else the products' categories,
/// else six defaults), keeping only those with products when any have some.
List<CalcCategory> calculatorCategories(List<Json> rawCategories, List<Json> rawProducts) {
  final products = [for (final p in rawProducts) (category: productCategoryOf(p), image: productImageOf(p))];
  var cats = <({String name, String image})>[];
  for (final c in rawCategories) {
    final name = jsString(c['Title'] ?? c['title'] ?? c['name']).trim();
    if (name.isEmpty) continue;
    cats.add((
      name: name,
      image: imageUrlOf(c['categoryImage']).isNotEmpty ? imageUrlOf(c['categoryImage']) : imageUrlOf(c['image']),
    ));
  }
  if (cats.isEmpty) {
    final names = <String>{
      for (final p in products)
        if (p.category.isNotEmpty) p.category,
    };
    cats = names.isNotEmpty
        ? [for (final n in names) (name: n, image: '')]
        : [
            for (final n in const [
              'Cement',
              'Steel & Rebar',
              'Blue Metal',
              'Bricks',
              'Blocks',
              'Construction Chemicals',
            ])
              (name: n, image: ''),
          ];
  }
  List<({String category, String image})> inCategory(String name) =>
      products.where((p) => looseMatch(p.category, name)).toList();
  String imageFor(String name) {
    final cat = cats.where((c) => looseMatch(c.name, name)).firstOrNull;
    if (cat != null && cat.image.isNotEmpty) return cat.image;
    final prod = inCategory(name).where((p) => p.image.isNotEmpty).firstOrNull;
    if (prod != null) return prod.image;
    return stockImageFor(name);
  }

  final withProducts = cats.where((c) => inCategory(c.name).isNotEmpty).toList();
  final shown = withProducts.isNotEmpty ? withProducts : cats;
  return [
    for (final c in shown) CalcCategory(name: c.name, image: imageFor(c.name), productCount: inCategory(c.name).length),
  ];
}

// ── Calculator (ow) ─────────────────────────────────────────────────────────

/// A catalogue product as the calculator maps it (`at`).
class CalcProduct {
  CalcProduct._(this.raw);

  factory CalcProduct.fromRaw(Json raw) => CalcProduct._(raw);

  final Json raw;

  String get id => jsString(raw['_id'] ?? raw['id']);
  String get name {
    final n = jsTruthy(raw['productName']) ? raw['productName'] : raw['name'];
    return jsTruthy(n) ? jsString(n) : 'Product';
  }

  String get category => productCategoryOf(raw);
  String get subCategory => jsString(raw['subCategory'] ?? raw['subcategory'] ?? raw['subCategoryName'] ?? '').trim();
  String get brand => jsTruthy(raw['brand']) ? jsString(raw['brand']) : 'RPC Standard';
  double get price => orZero(jsNumberOf(raw.containsKey('originalRate') ? raw['originalRate'] : raw['price']));
  double get mrp {
    final source = raw.containsKey('mrpRate') ? raw['mrpRate'] : (jsTruthy(raw['mrp']) ? raw['mrp'] : raw['price']);
    return orZero(jsNumberOf(source));
  }

  String get unit => (jsTruthy(raw['unit']) ? jsString(raw['unit']) : 'Piece').trim();

  /// Product image, else the category's stock photo.
  String get image {
    final i = productImageOf(raw);
    return i.isNotEmpty ? i : stockImageFor(category);
  }

  /// `specificationFields` / `specifications` flattened to name → value.
  Map<String, dynamic> get specifications {
    final out = <String, dynamic>{};
    final fields = raw['specificationFields'];
    final specs = raw['specifications'];
    if (fields is List) {
      for (final f in fields) {
        if (f is Map && jsTruthy(f['name'])) out[jsString(f['name'])] = f['value'];
      }
    } else if (specs is List) {
      for (final f in specs) {
        if (f is! Map) continue;
        if (jsTruthy(f['fieldKey']) || jsTruthy(f['fieldName'])) {
          out[jsString(jsTruthy(f['fieldName']) ? f['fieldName'] : f['fieldKey'])] = f['value'];
        }
      }
    } else if (specs is Map) {
      out.addAll(asJson(specs));
    }
    return out;
  }

  /// nw: coverage per unit (sq ft) when the product has a numeric one.
  /// The web maps `coverage: e.coverage || 100`, so it is 100 by default.
  double? get coverage {
    final c = jsTruthy(raw['coverage']) ? raw['coverage'] : 100;
    return (c is num && c > 0) ? c.toDouble() : null;
  }
}

/// Unique sub-categories of a category's products, sorted (`ot`).
List<String> subCategoriesFor(String category, List<CalcProduct> products) {
  if (category.isEmpty) return const [];
  final set = <String>{};
  for (final p in products) {
    if (sameName(p.category, category) && p.subCategory.isNotEmpty) set.add(p.subCategory);
  }
  return set.toList()..sort();
}

/// Products for the chosen category / sub-category (`V`).
List<CalcProduct> productsFor(String category, String subCategory, List<CalcProduct> products) {
  final e = category.toLowerCase().trim(), t = subCategory.toLowerCase().trim();
  final n = products.where((p) {
    final r = e.isEmpty || p.category.toLowerCase().trim() == e;
    final i = t.isEmpty || t == 'all' || p.subCategory.toLowerCase().trim() == t;
    return r && i;
  }).toList();
  if (n.isNotEmpty) return n;
  return e.isNotEmpty ? products.where((p) => p.category.toLowerCase().trim() == e).toList() : products;
}

/// Which calculator a category opens. Cement is matched case-insensitively;
/// the others need the exact name, as on the web — anything else gets the
/// coverage-area calculator.
enum CalcKind { cement, steel, bricks, blocks, blueMetal, generic }

CalcKind calcKindFor(String category) {
  if (sameName(category, 'Cement')) return CalcKind.cement;
  switch (category) {
    case 'Steel & Rebar':
      return CalcKind.steel;
    case 'Bricks':
      return CalcKind.bricks;
    case 'Blocks':
      return CalcKind.blocks;
    case 'Blue Metal':
      return CalcKind.blueMetal;
  }
  return CalcKind.generic;
}

/// Option lists (value → label) shown by the web's selects.
const concreteMixOptions = <String, String>{
  'M20 (1:1.5:3)': 'M20 (1:1.5:3) - Standard Slab',
  'M15 (1:2:4)': 'M15 (1:2:4) - Footing/Foundation',
  'M10 (1:3:6)': 'M10 (1:3:6) - PCC Base',
  'M7.5 (1:4:8)': 'M7.5 (1:4:8) - Lean Concrete',
};
const plasterThicknessOptions = <String, String>{
  '6': '6 mm - Ceiling Plaster',
  '12': '12 mm - Internal Wall Plaster',
  '15': '15 mm - Rough Wall Plaster',
  '20': '20 mm - External Wall Plaster',
};
const plasterMixOptions = <String, String>{
  '1:3': '1:3 (Rich Mix - ceiling/repair)',
  '1:4': '1:4 (Standard Internal Plaster)',
  '1:5': '1:5 (Outer Wall Plaster)',
  '1:6': '1:6 (Rough Undercoat)',
};
const rebarDiameters = ['8', '10', '12', '16', '20', '25', '32'];
const brickThicknessOptions = <String, String>{
  '4.5': '4.5 inches (Half Brick Wall)',
  '9': '9 inches (Single Brick Wall)',
  '13.5': '13.5 inches (1.5 Brick Wall)',
  '18': '18 inches (Double Brick Wall)',
};
const brickTypeOptions = <String, String>{
  'Chamber': 'Standard Chamber Brick (9″×4.5″×3″)',
  'Fly Ash': 'Fly Ash Brick (9″×4″×3″)',
  'Porotherm': 'Porotherm Clay Block (16″×8″×8″)',
  'Custom': 'Custom Dimensions...',
};
const blockTypeOptions = <String, String>{
  'Standard AAC': 'Standard AAC Block (600×200 mm)',
  'Concrete Block': 'Concrete block (400×200 mm)',
};
const blockThicknessOptions = <String, String>{'4': '4 inches', '6': '6 inches', '8': '8 inches', '9': '9 inches'};

/// Every input on the calculator, as text, with the web's defaults.
class CalcInputs {
  String componentType = 'concrete';
  String concreteLength = '10', concreteWidth = '10', concreteThickness = '4', concreteMix = 'M20 (1:1.5:3)';
  String plasterLength = '10', plasterHeight = '10', plasterThickness = '12', plasterMix = '1:4', plasterWalls = '1';
  String steelDia = '12', steelBarLength = '40', steelLengthUnit = 'ft', steelQuantity = '10';
  String brickWallLength = '10', brickWallHeight = '10', brickWallThickness = '9', brickType = 'Chamber';
  String customBrickL = '9', customBrickW = '4.5', customBrickH = '3', mortarJoint = '0.5', brickWastage = '5';
  String blockWallLength = '10', blockWallHeight = '10', blockType = 'Standard AAC', blockThickness = '6';
  String blockWastage = '5';
  String aggMethod = 'volume', aggLength = '10', aggWidth = '10', aggDepthFt = '0', aggDepthIn = '4';
  String aggDirectQty = '1';
  String genericArea = '500', genericCoats = '2', manualCoverage = '';

  /// `ut`: aggregate depth in inches (feet × 12 + inches).
  double get aggDepthInches => numOrZero(aggDepthFt) * 12 + numOrZero(aggDepthIn);
}

bool _bad(String v) => v.isEmpty || jsNumber(v) <= 0;

/// `dt`: validation messages keyed like the web (only failing keys).
Map<String, String> validateCalc({
  required String category,
  required String subCategory,
  required int subCategoryCount,
  required bool hasProduct,
  required CalcInputs i,
}) {
  final e = <String, String>{};
  if (category.isEmpty) e['category'] = 'Select a category';
  if (subCategoryCount > 0 && subCategory.isEmpty) e['subCategory'] = 'Select a sub‑category';
  if (!hasProduct) e['product'] = 'Select a product';
  switch (calcKindFor(category)) {
    case CalcKind.cement:
      if (i.componentType == 'concrete') {
        if (_bad(i.concreteLength)) e['concreteLength'] = 'Enter valid length';
        if (_bad(i.concreteWidth)) e['concreteWidth'] = 'Enter valid width';
        if (_bad(i.concreteThickness)) e['concreteThickness'] = 'Enter valid thickness';
      } else {
        if (_bad(i.plasterLength)) e['plasterLength'] = 'Enter valid length';
        if (_bad(i.plasterHeight)) e['plasterHeight'] = 'Enter valid height';
        if (_bad(i.plasterWalls)) e['plasterWalls'] = 'Enter valid wall count';
      }
    case CalcKind.steel:
      if (_bad(i.steelBarLength)) e['steelBarLength'] = 'Enter valid length';
      if (_bad(i.steelQuantity)) e['steelQuantity'] = 'Enter valid quantity';
    case CalcKind.bricks:
      if (_bad(i.brickWallLength)) e['brickWallLength'] = 'Enter valid wall length';
      if (_bad(i.brickWallHeight)) e['brickWallHeight'] = 'Enter valid wall height';
      if (_bad(i.brickWallThickness)) e['brickWallThickness'] = 'Enter valid thickness';
      if (i.brickType == 'Custom') {
        if (_bad(i.customBrickL)) e['customBrickL'] = 'L must be > 0';
        if (_bad(i.customBrickW)) e['customBrickW'] = 'W must be > 0';
        if (_bad(i.customBrickH)) e['customBrickH'] = 'H must be > 0';
      }
    case CalcKind.blocks:
      if (_bad(i.blockWallLength)) e['blockWallLength'] = 'Enter valid wall length';
      if (_bad(i.blockWallHeight)) e['blockWallHeight'] = 'Enter valid wall height';
    case CalcKind.blueMetal:
      if (i.aggMethod == 'volume') {
        if (_bad(i.aggLength)) e['aggLength'] = 'Enter valid length';
        if (_bad(i.aggWidth)) e['aggWidth'] = 'Enter valid width';
        if (i.aggDepthInches <= 0) e['aggDepth'] = 'Enter valid depth (feet and/or inches)';
      } else if (_bad(i.aggDirectQty)) {
        e['aggDirectQty'] = 'Enter valid quantity';
      }
    case CalcKind.generic:
      if (_bad(i.genericArea)) e['genericArea'] = 'Enter valid area';
      if (_bad(i.genericCoats)) e['genericCoats'] = 'Enter valid coats';
  }
  return e;
}

class CoMaterial {
  const CoMaterial(this.name, this.qtyText);
  final String name;
  final String qtyText;
}

/// `pt`: the estimate for the selected product.
class CalcResult {
  const CalcResult({
    required this.orderQuantity,
    required this.orderUnit,
    required this.displayQuantity,
    required this.quantityRounded,
    required this.totalCost,
    required this.details,
    required this.coMaterials,
    required this.unitPrice,
  });

  final double orderQuantity;
  final String orderUnit;
  final String displayQuantity;
  final double quantityRounded;
  final double totalCost;
  final Map<String, Object> details;
  final List<CoMaterial> coMaterials;
  final double unitPrice;

  double d(String key) => (details[key] as num?)?.toDouble() ?? double.nan;
}

/// Coverage (sq ft per unit / coat) used by the coverage-area calculator.
double coverageFor(CalcProduct product, String manualCoverage) =>
    manualCoverage == '' ? (product.coverage ?? 100) : jsNumber(manualCoverage);

/// Runs the formulas for [category] (call only when [validateCalc] is empty).
CalcResult computeEstimate(String category, CalcProduct product, CalcInputs inp) {
  final e = product.price;
  final t = (product.unit.isEmpty ? 'Piece' : product.unit).trim();
  final n = t.toLowerCase();
  String unitOr(String fallback) => t.isNotEmpty ? t : fallback;
  var r = '';
  var i = 0.0;
  var a = t;
  var o = 0.0;
  var s = 0.0;
  var c = <String, Object>{};
  var u = <CoMaterial>[];

  switch (calcKindFor(category)) {
    case CalcKind.cement:
      var l = 0.0;
      if (inp.componentType == 'concrete') {
        final le = numOrZero(inp.concreteLength),
            w = numOrZero(inp.concreteWidth),
            th = numOrZero(inp.concreteThickness);
        final p = le * w * (th / 12), m = p * 1.54;
        const mixes = {
          'M20 (1:1.5:3)': [1.0, 1.5, 3.0],
          'M15 (1:2:4)': [1.0, 2.0, 4.0],
          'M10 (1:3:6)': [1.0, 3.0, 6.0],
          'M7.5 (1:4:8)': [1.0, 4.0, 8.0],
        };
        final mix = mixes[inp.concreteMix] ?? mixes['M20 (1:1.5:3)']!;
        final sum = mix[0] + mix[1] + mix[2];
        l = m * (mix[0] / sum) / 1.25;
        final d = m * (mix[1] / sum), f = m * (mix[2] / sum);
        c = {
          'volumeCft': p,
          'dryVolume': m,
          'cementBags': jsCeil(l),
          'sandCft': d,
          'sandTonnes': d / 22,
          'aggregateCft': f,
          'aggregateTonnes': f / 20,
          'mix': inp.concreteMix,
          'dimensions': '${jsNum(le)} ft × ${jsNum(w)} ft × ${jsNum(th)} in',
        };
        u = [
          CoMaterial('Sand (River / M-Sand)', '~${toFixed(d, 1)} cft (${toFixed(d / 22, 2)} Tonnes)'),
          CoMaterial('Aggregates (20mm Blue Metal)', '~${toFixed(f, 1)} cft (${toFixed(f / 20, 2)} Tonnes)'),
        ];
      } else {
        final le = numOrZero(inp.plasterLength), h = numOrZero(inp.plasterHeight);
        final mm = numOrZero(inp.plasterThickness), walls = numOrZero(inp.plasterWalls);
        final ft = mm / 304.8, area = le * h * walls;
        final p = area * ft, m = p * 1.33;
        const mixes = {
          '1:3': [1.0, 3.0],
          '1:4': [1.0, 4.0],
          '1:5': [1.0, 5.0],
          '1:6': [1.0, 6.0],
        };
        final mix = mixes[inp.plasterMix] ?? mixes['1:4']!;
        final sum = mix[0] + mix[1];
        l = m * (mix[0] / sum) / 1.25;
        final d = m * (mix[1] / sum);
        c = {
          'area': area,
          'volumeCft': p,
          'dryVolume': m,
          'cementBags': jsCeil(l),
          'sandCft': d,
          'sandTonnes': d / 22,
          'mix': inp.plasterMix,
          'dimensions': '${jsNum(le)} ft × ${jsNum(h)} ft (${jsNum(mm)}mm thickness, ${jsNum(walls)} wall/s)',
        };
        u = [CoMaterial('Plastering Sand (P-Sand)', '~${toFixed(d, 1)} cft (${toFixed(d / 22, 2)} Tonnes)')];
      }
      final g = jsCeil(l);
      r = '${jsNum(g)} Bag${g > 1 ? 's' : ''} (${locale(g * 50)} kg)';
      if (n.contains('ton') || n.contains('mt')) {
        i = jsCeil(g / 20 * 100) / 100;
        a = unitOr('Tons');
        o = i;
      } else if (n.contains('kg')) {
        i = g * 50;
        a = unitOr('Kg');
        o = i;
      } else {
        i = g;
        a = unitOr('Bags');
        o = g;
      }
      s = jsRound(i * e);
    case CalcKind.steel:
      final dia = numOrZero(inp.steelDia), len = numOrZero(inp.steelBarLength), qty = numOrZero(inp.steelQuantity);
      final f = inp.steelLengthUnit == 'ft' ? len * .3048 : len;
      final p = dia * dia / 162, m = p * f, h = m * qty, g = h / 1000;
      c = {
        'dia': dia,
        'length': '${jsNum(len)} ${inp.steelLengthUnit}',
        'qty': qty,
        'weightPerMeter': p,
        'singleBarWeight': m,
        'totalWeightKg': h,
        'totalWeightTonnes': g,
      };
      r = '${jsNum(qty)} Bar${qty > 1 ? 's' : ''} • ${toFixed(h, 1)} kg (${toFixed(g, 3)} Tonnes)';
      if (n.contains('ton') || n.contains('tonne') || n.contains('mt') || e > 15e3) {
        i = jsCeil(g * 1e3) / 1e3;
        a = unitOr('Tons');
      } else if (n.contains('kg') || (e >= 30 && e <= 250)) {
        i = jsCeil(h * 10) / 10;
        a = unitOr('Kg');
      } else if (n.contains('meter') || n.contains('mtr') || n == 'm') {
        i = jsCeil(f * qty);
        a = unitOr('Meters');
      } else {
        i = qty;
        a = unitOr('Pieces');
      }
      o = i;
      s = jsRound(i * e);
    case CalcKind.bricks:
      final l = numOrZero(inp.brickWallLength), d = numOrZero(inp.brickWallHeight);
      final f = numOrZero(inp.brickWallThickness), p = numOrZero(inp.mortarJoint), m = numOrZero(inp.brickWastage);
      final h = l * d * (f / 12);
      var g = 9.0, w = 4.5, v = 3.0;
      if (inp.brickType == 'Porotherm') {
        g = 16;
        w = 8;
        v = 8;
      } else if (inp.brickType == 'Fly Ash') {
        g = 9;
        w = 4;
        v = 3;
      } else if (inp.brickType == 'Custom') {
        g = orZero(jsNumber(inp.customBrickL));
        if (g == 0) g = 9;
        w = orZero(jsNumber(inp.customBrickW));
        if (w == 0) w = 4.5;
        v = orZero(jsNumber(inp.customBrickH));
        if (v == 0) v = 3;
      }
      final y = g * w * v / 1728;
      final b = h / ((g + p) * (w + p) * (v + p) / 1728);
      final x = b * (1 + m / 100);
      final bricks = jsCeil(x);
      final mortar = h - b * y;
      final mortarBags = jsCeil(1 / 6 * mortar * 1.33 / 1.25);
      final mortarSand = 5 / 6 * mortar * 1.33;
      c = {
        'wallVolume': h,
        'brickSize': '${jsNum(g)}″ × ${jsNum(w)}″ × ${jsNum(v)}″',
        'bricksRaw': b,
        'quantityRounded': bricks,
        'mortarVolume': mortar,
        'mortarCementBags': mortarBags,
        'mortarSandCft': mortarSand,
      };
      r = '${locale(bricks)} Bricks (incl. ${jsNum(m)}% wastage)';
      u = [
        CoMaterial('Mortar Cement (1:5 Mix)', '~${jsNum(mortarBags)} Bag${mortarBags > 1 ? 's' : ''}'),
        CoMaterial('Mortar Sand', '~${toFixed(mortarSand, 1)} cft'),
      ];
      if (n.contains('1000') || n.contains('thousand')) {
        i = jsCeil(bricks / 1e3 * 10) / 10;
        a = unitOr('1000 Pieces');
        o = i;
        s = jsRound(bricks / 1e3 * e);
      } else {
        i = bricks;
        a = unitOr('Pieces');
        o = bricks;
        s = jsRound(i * e);
      }
    case CalcKind.blocks:
      final l = numOrZero(inp.blockWallLength), h = numOrZero(inp.blockWallHeight), d = numOrZero(inp.blockWastage);
      final f = l * h;
      final p = inp.blockType == 'Concrete Block' ? .86 : 1.29;
      final m = f / p, raw = m * (1 + d / 100), g = jsCeil(raw);
      var thick = orZero(jsNumber(inp.blockThickness));
      if (thick == 0) thick = 6;
      final v = f * .0929 * (thick * .0254) * (1 + d / 100);
      c = {'wallArea': f, 'blockSizeType': inp.blockType, 'blocksRaw': m, 'quantityRounded': g, 'volM3': v};
      r = '${locale(g)} Blocks (incl. ${jsNum(d)}% wastage)';
      if (n.contains('m3') || n.contains('cubic') || n.contains('cbm')) {
        i = jsCeil(v * 100) / 100;
        a = unitOr('m³');
        o = i;
      } else {
        i = g;
        a = unitOr('Blocks');
        o = g;
      }
      s = jsRound(i * e);
    case CalcKind.blueMetal:
      var tonnes = 0.0, cft = 0.0;
      final volume = inp.aggMethod == 'volume';
      if (volume) {
        cft = numOrZero(inp.aggLength) * numOrZero(inp.aggWidth) * (inp.aggDepthInches / 12);
        tonnes = cft * 1.3 * .046;
      } else {
        final q = numOrZero(inp.aggDirectQty);
        if (n.contains('ton') || n.contains('tonne') || n.contains('mt')) {
          tonnes = q;
          cft = q * 22;
        } else if (n.contains('brass') || n.contains('unit')) {
          cft = q * 100;
          tonnes = cft / 22;
        } else if (n.contains('load') || n.contains('lorry')) {
          tonnes = q * 3;
          cft = q * 66;
        } else {
          cft = q;
          tonnes = q / 22;
        }
      }
      final d = jsCeil(tonnes * 10) / 10, f = jsCeil(cft), p = jsCeil(cft / 100 * 10) / 10;
      c = {'volumeCft': cft, 'weightTonnes': tonnes, 'roundTonnes': d, 'roundCft': f, 'brassCount': p};
      r = '${jsNum(d)} Tonnes (~${jsNum(f)} cft / ${jsNum(p)} Brass)';
      final direct = jsNumber(inp.aggDirectQty);
      if (n.contains('ton') || n.contains('tonne') || n.contains('mt') || e >= 1e3) {
        i = volume ? d : direct;
        a = unitOr('Tons');
      } else if (n.contains('brass') || n.contains('unit')) {
        i = volume ? p : direct;
        a = unitOr('Brass');
      } else if (n.contains('load') || n.contains('lorry')) {
        i = volume ? jsCeil(d / 3 * 10) / 10 : direct;
        a = unitOr('Loads');
      } else {
        i = volume ? f : direct;
        a = unitOr('cft');
      }
      o = i;
      s = jsRound(i * e);
    case CalcKind.generic:
      final area = numOrZero(inp.genericArea), coats = numOrZero(inp.genericCoats);
      final cov = coverageFor(product, inp.manualCoverage);
      final units = area * coats / cov, d = jsCeil(units);
      c = {'area': area, 'coats': coats, 'coverage': cov, 'unitsRaw': units};
      r = '${jsNum(d)} ${unitOr('Units')} (${locale(area * coats)} sq ft total coverage)';
      i = d;
      a = unitOr('Units');
      o = d;
      s = jsRound(i * e);
  }
  return CalcResult(
    orderQuantity: i,
    orderUnit: a,
    displayQuantity: r,
    quantityRounded: o,
    totalCost: s,
    details: c,
    coMaterials: u,
    unitPrice: e,
  );
}

/// `mt`: the multi-line specification text used in the cart, the RFQ and
/// the WhatsApp message.
String estimateDetailsText(String category, CalcInputs i, CalcResult pt, CalcProduct st) {
  final order = 'Order: ${jsNum(pt.orderQuantity)} ${pt.orderUnit} @ ₹${jsNum(st.price)}/${pt.orderUnit}';
  switch (calcKindFor(category)) {
    case CalcKind.cement:
      if (i.componentType == 'concrete') {
        return 'Component: Concrete Structure\nMix: ${i.concreteMix}\n'
            'Dimensions: ${i.concreteLength} × ${i.concreteWidth} ft, Thickness: ${i.concreteThickness}″\n'
            'Estimated volume: ${toFixed(pt.d('volumeCft'), 1)} cft (Dry: ${toFixed(pt.d('dryVolume'), 1)} cft)\n'
            'Primary Cement: ${pt.displayQuantity}\n$order\n'
            'Co-Materials: Sand ~${toFixed(pt.d('sandCft'), 1)} cft, Aggregates ~${toFixed(pt.d('aggregateCft'), 1)} cft';
      }
      return 'Component: Wall Plastering\nMix: ${i.plasterMix}\n'
          'Dimensions: ${i.plasterLength} × ${i.plasterHeight} ft, ${i.plasterWalls} wall(s)\n'
          'Plaster thickness: ${i.plasterThickness}mm\nPrimary Cement: ${pt.displayQuantity}\n$order\n'
          'Co-Materials: Sand ~${toFixed(pt.d('sandCft'), 1)} cft';
    case CalcKind.steel:
      return 'Dia: ${i.steelDia}mm\nLength per bar: ${i.steelBarLength} ${i.steelLengthUnit}\n'
          'Total Bar Count: ${i.steelQuantity} pcs\n'
          'Total Weight: ${toFixed(pt.d('totalWeightKg'), 1)} kg (${toFixed(pt.d('totalWeightTonnes'), 3)} Tonnes)\n'
          '$order';
    case CalcKind.bricks:
      return 'Wall: ${i.brickWallLength} × ${i.brickWallHeight} ft (Thickness: ${i.brickWallThickness}″)\n'
          'Brick Template: ${i.brickType} (${pt.details['brickSize']})\n'
          'Mortar Joint: ${i.mortarJoint}″, Wastage: ${i.brickWastage}%\nTotal Bricks: ${pt.displayQuantity}\n'
          '$order\nMortar Cement: ~${jsNum(pt.d('mortarCementBags'))} bags, '
          'Sand: ~${toFixed(pt.d('mortarSandCft'), 1)} cft';
    case CalcKind.blocks:
      return 'Wall: ${i.blockWallLength} × ${i.blockWallHeight} ft (Thickness: ${i.blockThickness}″)\n'
          'Block Type: ${i.blockType}\nTotal Blocks: ${pt.displayQuantity}\n$order';
    case CalcKind.blueMetal:
      if (i.aggMethod == 'volume') {
        final depth = '${i.aggDepthFt.isEmpty ? '0' : i.aggDepthFt} ft ${i.aggDepthIn.isEmpty ? '0' : i.aggDepthIn} in';
        return 'Filling Dimensions: ${i.aggLength} × ${i.aggWidth} ft, Depth: $depth '
            '(${toFixed(i.aggDepthInches, 1)}″ total)\nEst. Volume: ${toFixed(pt.d('volumeCft'), 1)} cft\n'
            'Est. Weight: ${toFixed(pt.d('weightTonnes'), 2)} Tonnes\n$order';
      }
      return 'Direct Quantity Input: ${i.aggDirectQty} ${st.unit}\n$order';
    case CalcKind.generic:
      return 'Surface Area: ${i.genericArea} sq ft, Coats: ${i.genericCoats}\n'
          'Coverage per unit: ${jsNum(coverageFor(st, i.manualCoverage))} sq ft\n'
          'Requirement: ${pt.displayQuantity}\n$order';
  }
}

/// The "WhatsApp this Estimate" message.
String whatsappEstimateText({
  required String category,
  required String subCategory,
  required CalcProduct product,
  required CalcResult result,
  required String detailsText,
}) =>
    '*RPC Builders Supply — Verified Material Estimate*\n'
    '----------------------------------------\n'
    '*Category:* $category\n'
    '*Subcategory:* ${subCategory.isEmpty ? 'Standard' : subCategory}\n'
    '*Product:* ${product.name}\n'
    '*Live Unit Price:* ₹${jsNum(product.price)} / ${product.unit}\n'
    '*Calculated Requirement:* ${result.displayQuantity}\n'
    '*Order Quantity:* ${jsNum(result.orderQuantity)} ${result.orderUnit}\n'
    '*Estimated Cost:* ₹${locale(result.totalCost)}\n\n'
    '*Project Specifications:*\n'
    '$detailsText\n'
    '----------------------------------------\n'
    '*Price Source:* Live RPC Builders Catalogue\n'
    'Need delivery to your site? Contact RPC Builders Supply: https://builderssupply.in';

/// The quote-cart specs the web stores for a calculated line. [withCost]
/// adds `CalculatedCost` (the "Add to Quote Request" button does; "Add to
/// Cart" doesn't).
Map<String, String> calculatedSpecs(
  CalcProduct product,
  CalcResult result,
  String detailsText, {
  bool withCost = false,
}) {
  final out = <String, String>{};
  product.specifications.forEach((k, v) {
    if (v != null) out[k] = jsString(v);
  });
  out['CalculatedRequirement'] = result.displayQuantity;
  if (withCost) out['CalculatedCost'] = '₹${locale(result.totalCost)}';
  out['FormulaSpecs'] = detailsText;
  return out;
}

/// Body of POST /rfqs sent by "Request Verified Bulk Quote".
Json calculatorBulkQuoteBody({
  required String name,
  required String phone,
  required String email,
  required String location,
  required String projectType,
  required String notes,
  required String category,
  required String subCategory,
  required CalcProduct? product,
  required CalcResult? result,
  required String detailsText,
}) {
  final qty = jsTruthy(result?.orderQuantity)
      ? result!.orderQuantity
      : (jsTruthy(result?.quantityRounded) ? result!.quantityRounded : 1);
  final unit = (result?.orderUnit ?? '').isNotEmpty
      ? result!.orderUnit
      : ((product?.unit ?? '').isNotEmpty ? product!.unit : 'unit');
  return {
    'customerName': name,
    'phone': phone,
    'email': email,
    'location': location.isEmpty ? 'Tamil Nadu' : location,
    'deliveryAddress': location,
    'notes':
        '[Material Calculator Estimate]\nProject Type: ${projectType.isEmpty ? 'General' : projectType}\n'
        '${notes.isNotEmpty ? 'Customer Notes: $notes\n' : ''}\nSpecification Breakdown:\n$detailsText',
    'items': [
      {
        if (product != null && product.id.isNotEmpty) 'productId': product.id,
        'name': (product?.name ?? '').isNotEmpty ? product!.name : 'Calculated Material',
        'price': product?.price ?? 0,
        'quantity': qty,
        'unit': unit,
        'specs': {
          'Category': category,
          'Subcategory': subCategory,
          'CalculatedCost': '₹${result == null ? 'undefined' : locale(result.totalCost)}',
          'FormulaDetails': detailsText,
        },
        'image': product?.image ?? '',
      },
    ],
    'subtotal': jsTruthy(result?.totalCost) ? result!.totalCost : 0,
    'quotationType': 'Material Calculator Bulk Quote',
  };
}

/// Project types offered on the bulk-quote form (value → label).
const projectTypeOptions = <String, String>{
  'Residential Construction': 'Residential House / Villa',
  'Commercial Complex': 'Commercial Complex',
  'Industrial / Warehouse': 'Industrial / Warehouse',
  'Apartment / Multi-Storey': 'Apartment / Multi-Storey',
  'Renovation & Repair': 'Renovation & Repair',
  'Infrastructure / Road': 'Infrastructure / Road',
  'Other': 'Other',
};
