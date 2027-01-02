import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'website_common.dart';

// Products, product categories and the dashboard data of Website Management
// (Frontend/src/store/api/productsApi.js + homeApi.js deals / shop helpers).

/// Catalogue product as GET /products returns it (normalised by
/// Backend/src/services/product.service.js → normalizeProduct).
class WebsiteProduct {
  WebsiteProduct(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get name => str(raw, const ['productName', 'name'], 'Product');

  String get category {
    final c = raw['category'];
    if (c is Map) return str(asJson(c), const ['Title', 'title', 'name'], 'General');
    return str(raw, const ['productCategory', 'category'], 'General');
  }

  String get subCategory => str(raw, const ['subCategory', 'subcategory', 'subCategoryName', 'productSubCategory']);
  String get productType {
    final t = str(raw, const ['productType'], 'primary').trim().toLowerCase();
    return t.isEmpty ? 'primary' : t;
  }
  String get brand => str(raw, const ['brand']);
  String get grade => str(raw, const ['grade']);
  String get productCode => str(raw, const ['productCode', 'sku']);
  num get price => numOr(raw, const ['originalRate', 'price', 'sellingPrice']);
  num get mrp {
    final m = numOrNull(raw, const ['mrpRate', 'mrp']);
    return m ?? price;
  }

  num get stock => numOr(raw, const ['stock', 'stockQuantity'], 100);
  num get retailStockLimit => numOr(raw, const ['retailStockLimit']);
  num get wholesaleStockLimit => numOr(raw, const ['wholesaleStockLimit']);
  String get unit => str(raw, const ['unit'], 'Per Piece');
  bool get isActive => raw['isActive'] != false && raw['isActive'] != 'false';
  bool get isDeal => boolOr(raw, const ['isDeal']);
  String get status => str(raw, const ['status'], 'active');
  num? get order => raw['order'] is num ? raw['order'] as num : null;
  bool get isTaxInclusive => raw['isTaxInclusive'] != false && raw['isTaxInclusive'] != 'false';
  num get gstPercentage => numOr(raw, const ['gstPercentage'], 18);
  num get taxAmount => numOr(raw, const ['taxAmount']);
  num get baseRateExclTax => numOr(raw, const ['baseRateExclTax']);
  String get offer => str(raw, const ['offer']);
  num get offerPercentage => numOr(raw, const ['offerPercentage']);
  String get description => str(raw, const ['description']);
  String get videoDescription => str(raw, const ['videoDescription']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  /// Image URLs (productImages → images → image).
  List<String> get images {
    final fromProduct = mediaUrls(raw['productImages']);
    if (fromProduct.isNotEmpty) return fromProduct;
    final fromImages = mediaUrls(raw['images']);
    if (fromImages.isNotEmpty) return fromImages;
    return mediaUrls(raw['image']);
  }

  String get image => images.isEmpty ? '' : images.first;

  /// `{url, key}` of the stored product images (sent back as existingProductImages).
  List<Json> get imageRefs {
    final refs = mediaRefs(raw['productImages']);
    return refs.isNotEmpty
        ? refs
        : [
            for (final u in images) {'url': u},
          ];
  }

  Json? _media(List<String> keys) {
    for (final k in keys) {
      final v = raw[k];
      final url = mediaUrl(v);
      if (url.isEmpty) continue;
      final m = v is Map ? asJson(v) : const <String, dynamic>{};
      return {
        'url': url,
        if (str(m, const ['key']).isNotEmpty) 'key': str(m, const ['key']),
      };
    }
    return null;
  }

  Json? get testReport => _media(const ['testReport']);
  Json? get brochure => _media(const ['brochureImage', 'brochure']);
  Json? get video => _media(const ['productVideo', 'video']);

  /// Category filter fields (`specificationFields`: name / value / unit / options).
  List<Json> get specificationFields => asJsonList(raw['specificationFields']);

  /// Quote specifications: `{ name: { options: [...], value, rates: { option: {price, mrp} } } }`.
  Json get quoteSpecifications => asJson(raw['quoteSpecifications'] ?? raw['quoteSpecs']);
  Json get optionRates => asJson(raw['optionRates']);

  /// Whether the product matches the panel's search box (name, category,
  /// productCode or sku — the live Products tab does not search brand).
  bool matches(String query) {
    if (query.trim().isEmpty) return true;
    final q = query.toLowerCase();
    return name.toLowerCase().contains(q) ||
        category.toLowerCase().contains(q) ||
        productCode.toLowerCase().contains(q) ||
        str(raw, const ['sku']).toLowerCase().contains(q);
  }
}

/// Orders products like the panel: explicit `order` first, then newest first.
List<WebsiteProduct> sortProductsByCustomOrder(Iterable<WebsiteProduct> list) {
  final out = [...list];
  out.sort((a, b) {
    final oa = a.order;
    final ob = b.order;
    if (oa != null && ob != null && oa != ob) return oa.compareTo(ob);
    if (oa != null && ob == null) return -1;
    if (oa == null && ob != null) return 1;
    final ta = a.createdAt?.millisecondsSinceEpoch ?? 0;
    final tb = b.createdAt?.millisecondsSinceEpoch ?? 0;
    return tb.compareTo(ta);
  });
  return out;
}

class ProductSubcategory {
  ProductSubcategory(this.raw, this.index);
  final Json raw;
  final int index;

  String get name => str(raw, const ['name', 'title']);
  String get image => mediaUrl(raw['image']);
  num get order => numOr(raw, const ['order'], index);
}

/// Product category (GET /product-categories) with its subcategories.
class ProductCategory {
  ProductCategory(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get name => str(raw, const ['name', 'title', 'Title']);
  String get slug => str(raw, const ['slug'], name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'));
  String get image {
    final a = mediaUrl(raw['categoryImage']);
    return a.isNotEmpty ? a : mediaUrl(raw['image']);
  }

  bool get isActive => raw['isActive'] != false;
  num get order => numOr(raw, const ['order']);

  List<ProductSubcategory> get subcategories {
    final list = raw['subcategories'] ?? raw['subCategories'];
    if (list is! List) return const [];
    final subs = <ProductSubcategory>[];
    for (var i = 0; i < list.length; i++) {
      final v = list[i];
      if (v is String) {
        subs.add(ProductSubcategory({'name': v}, i));
      } else if (v is Map) {
        subs.add(ProductSubcategory(asJson(v), i));
      }
    }
    subs.sort((a, b) {
      final c = a.order.compareTo(b.order);
      return c != 0 ? c : a.index.compareTo(b.index);
    });
    return subs.where((s) => s.name.isNotEmpty).toList();
  }
}

/// A subcategory row in the category form: keeps its current image URL or a
/// newly picked image (sent as `subCategory_image_<index>`).
class SubcategoryInput {
  SubcategoryInput({this.name = '', this.existingImage = '', this.picked});
  String name;
  String existingImage;
  PickedUpload? picked;
}

/// Data behind the Website Management dashboard (web `aG`): GET /products
/// mapped like the web (`name`, `category`, `isDeal`, `price`), the shop
/// categories and live deals derived from the same list (homeApi
/// getShopCategories / getDealsOfTheDay) and GET /blogs.
class WebsiteDashboardData {
  WebsiteDashboardData({
    required this.products,
    this.categories = const [],
    this.blogs = const [],
    List<WebsiteProduct>? allProducts,
  }) : allProducts = allProducts ?? products;

  /// Products of the selected module (`d`: Deals of the Day keeps deal products only).
  final List<WebsiteProduct> products;

  /// Every product GET /products returned (`u`), for the shop-category and live-deal counts.
  final List<WebsiteProduct> allProducts;

  /// Not used by the web dashboard; kept for callers that still pass it.
  final List<ProductCategory> categories;

  /// GET /blogs (published and draft articles).
  final List<Json> blogs;

  /// `isPublished !== false && status !== 'draft'`.
  int get activeBlogCount => blogs.where((b) => b['isPublished'] != false && b['status'] != 'draft').length;

  /// The same data narrowed to [products].
  WebsiteDashboardData withProducts(List<WebsiteProduct> products) =>
      WebsiteDashboardData(products: products, categories: categories, blogs: blogs, allProducts: allProducts);

  /// The module selector: Deals of the Day keeps `isDeal` products, every other module keeps all.
  WebsiteDashboardData forModule(String module) =>
      withProducts(module == 'deals' ? allProducts.where((p) => p.isDeal).toList() : allProducts);

  /// The dashboard's price: `Number(price || sellingPrice || originalRate || 0)`.
  static num priceOf(WebsiteProduct p) {
    for (final k in const ['price', 'sellingPrice', 'originalRate']) {
      final v = p.raw[k];
      if (v == null || v == false || v == 0 || v == '') continue;
      if (v is num) return v;
      return num.tryParse(v.toString().trim()) ?? 0;
    }
    return 0;
  }

  /// Sum of product prices.
  num get catalogValue => products.fold<num>(0, (s, p) => s + priceOf(p));

  /// Max deals shown on the storefront (`iRe` on the web dashboard).
  static const dealsLimit = 6;

  int get dealCount => products.where((p) => p.isDeal).length;

  /// getDealsOfTheDay: active (`isActive !== false`) deal products of the whole catalogue.
  int get liveDealCount => allProducts.where((p) => p.isDeal && p.isActive).length;

  /// `shopCategories.length || new Set(d.map(category)).size`: distinct trimmed,
  /// lower-cased categories of active products, else the distinct categories of [products].
  int get categoryCount {
    final shop = allProducts
        .where((p) => p.isActive)
        .map((p) => str(p.raw, const ['productCategory', 'category']).toLowerCase())
        .where((c) => c.isNotEmpty)
        .toSet();
    if (shop.isNotEmpty) return shop.length;
    return products.map((p) => p.category).toSet().length;
  }

  /// Top 6 categories by product count (ties keep first-seen order); names
  /// longer than 15 characters become the first 12 + "...".
  List<MapEntry<String, int>> get categoryDistribution {
    final map = <String, int>{};
    for (final p in products) {
      final cat = p.category.isEmpty ? 'General' : p.category;
      map[cat] = (map[cat] ?? 0) + 1;
    }
    final list = map.entries.toList();
    final seen = {for (var i = 0; i < list.length; i++) list[i].key: i};
    list.sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : seen[a.key]!.compareTo(seen[b.key]!);
    });
    return [
      for (final e in list.take(6)) MapEntry(e.key.length > 15 ? '${e.key.substring(0, 12)}...' : e.key, e.value),
    ];
  }

  /// Product counts per price band (same bands as the web chart).
  List<MapEntry<String, int>> get priceRanges {
    final ranges = <String, int>{'0-500': 0, '501-1000': 0, '1001-5000': 0, '5001-10000': 0, '10000+': 0};
    for (final p in products) {
      final price = priceOf(p);
      final key = price <= 500
          ? '0-500'
          : price <= 1000
          ? '501-1000'
          : price <= 5000
          ? '1001-5000'
          : price <= 10000
          ? '5001-10000'
          : '10000+';
      ranges[key] = ranges[key]! + 1;
    }
    return ranges.entries.toList();
  }
}

/// Products, categories and deals (productsApi.js). Screens get it through
/// [WebsiteRepository.of] so tests can provide a fake.
class WebsiteRepository {
  WebsiteRepository(this.api);
  final ApiClient api;

  /// The provided repository (tests) or one over the app's [ApiClient].
  static WebsiteRepository of(BuildContext context) {
    try {
      return Provider.of<WebsiteRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return WebsiteRepository(context.read<ApiClient>());
    }
  }

  // ── Dashboard ──
  Future<WebsiteDashboardData> dashboard() async {
    final results = await Future.wait([
      products(),
      dashboardBlogs().catchError((_) => <Json>[]),
    ]);
    return WebsiteDashboardData(
      products: results[0] as List<WebsiteProduct>,
      blogs: results[1] as List<Json>,
    );
  }

  /// GET /blogs for the dashboard's blog figures.
  Future<List<Json>> dashboardBlogs() async => listFrom(await api.get('/blogs'), const ['blogs']);

  // ── Products ──
  Future<List<WebsiteProduct>> products() async {
    final res = await api.get('/products');
    return sortProductsByCustomOrder(listFrom(res, const ['products']).map(WebsiteProduct.new));
  }

  Future<WebsiteProduct> product(String id) async {
    final res = await api.get('/products/$id');
    return WebsiteProduct(objectFrom(res, const ['product']));
  }

  /// POST /products (multipart: productImages ×5, testReport, brochureImage, productVideo).
  Future<void> createProduct(FormData form) => api.post('/products', body: form);

  /// PUT /products/:id with the same multipart body.
  Future<void> updateProduct(String id, FormData form) => api.put('/products/$id', body: form);

  /// Show / hide on the website (PUT /products/:id { isActive }).
  Future<void> setProductActive(String id, bool active) =>
      api.put('/products/$id', body: {'isActive': active});

  /// Deal of the day on / off (PUT /products/:id { isDeal }).
  Future<void> setProductDeal(String id, bool deal) => api.put('/products/$id', body: {'isDeal': deal});

  Future<void> deleteProduct(String id) => api.delete('/products/$id');

  /// PUT /products/reorder { orderedIds }.
  Future<void> reorderProducts(List<String> orderedIds) =>
      api.put('/products/reorder', body: {'orderedIds': orderedIds});

  // ── Product categories ──
  Future<List<ProductCategory>> productCategories() async {
    final res = await api.get('/product-categories');
    // Server order (order, name, createdAt) — the panel does not re-sort.
    return listFrom(res, const ['categories']).map(ProductCategory.new).toList();
  }

  /// Creates or updates a category exactly like the live panel: name / Title /
  /// title, the picked image as both `categoryImage` and `image`, and
  /// `subcategories` JSON with `subCategory_image_<index>` files for newly
  /// picked subcategory images (rows without a name are dropped).
  Future<void> saveProductCategory({
    String? id,
    required String name,
    PickedUpload? image,
    required List<SubcategoryInput> subcategories,
  }) async {
    final valid = subcategories.where((s) => s.name.trim().isNotEmpty).toList();
    final meta = <Json>[];
    final files = <String, List<PickedUpload>>{};
    for (var i = 0; i < valid.length; i++) {
      final s = valid[i];
      final entry = <String, dynamic>{'name': s.name.trim(), 'title': s.name.trim(), 'order': i};
      if (s.picked != null) {
        files['subCategory_image_$i'] = [s.picked!];
      } else if (s.existingImage.isNotEmpty) {
        entry['image'] = {'url': s.existingImage, 'key': null};
      }
      meta.add(entry);
    }
    if (image != null) {
      files['categoryImage'] = [image];
      files['image'] = [image];
    }
    final form = await buildFormData({
      'name': name.trim(),
      'Title': name.trim(),
      'title': name.trim(),
      'subcategories': meta,
    }, files: files);
    if (id == null || id.isEmpty) {
      await api.post('/product-categories', body: form);
    } else {
      await api.put('/product-categories/$id', body: form);
    }
  }

  Future<void> deleteProductCategory(String id) => api.delete('/product-categories/$id');

  /// PUT /product-categories/reorder { orderedIds }.
  Future<void> reorderProductCategories(List<String> orderedIds) =>
      api.put('/product-categories/reorder', body: {'orderedIds': orderedIds});

  // ── Stages (AdminStageManagement.jsx / stageApi.js) ──
  Future<List<StageRecord>> stages({String? search}) async {
    final res = await api.get(
      '/stages',
      query: search != null && search.trim().isNotEmpty ? {'search': search.trim()} : null,
    );
    return listFrom(res, const ['stages', 'data']).map(StageRecord.new).toList();
  }

  Future<StageRecord> createStage(Json body) async =>
      StageRecord(objectFrom(await api.post('/stages', body: body), const ['stage', 'data']));

  Future<StageRecord> updateStage(String id, Json body) async =>
      StageRecord(objectFrom(await api.put('/stages/$id', body: body), const ['stage', 'data']));

  Future<void> deleteStage(String id) => api.delete('/stages/$id');
}

/// Construction stage mapped to product types, categories, subcategories, and
/// product names (`GET /stages` — `Backend/src/models/stage.model.js`).
class StageRecord {
  StageRecord(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get stageName => str(raw, const ['stageName']);
  String get description => str(raw, const ['description']);
  List<String> get productCategories => _strList(raw['productCategories']);
  List<String> get products => _strList(raw['products']);
  List<String> get subcategories => _strList(raw['subcategories']);
  List<String> get productNames => _strList(raw['productNames']);
  int get order => numOr(raw, const ['order']).toInt();

  static List<String> _strList(Object? v) {
    if (v is! List) return const [];
    return v.map((e) => '${e ?? ''}'.trim()).where((s) => s.isNotEmpty).toList();
  }

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final haystack = [
      stageName,
      ...productCategories,
      ...products,
      ...subcategories,
      ...productNames,
    ].join(' ').toLowerCase();
    return haystack.contains(q);
  }
}
