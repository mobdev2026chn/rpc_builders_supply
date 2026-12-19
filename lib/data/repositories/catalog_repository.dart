import '../../core/network/api_client.dart';
import '../../core/utils/json.dart';
import '../models/catalog.dart';

/// Product catalogue. Like the website, the app loads every product and
/// category once (GET /products, GET /product-categories — no server-side
/// paging or search exists) and filters on the device. Results are cached
/// for a few minutes.
class CatalogRepository {
  CatalogRepository(this._api);

  final ApiClient _api;

  static const _ttl = Duration(minutes: 5);

  List<Product>? _products;
  List<ProductCategory>? _categories;
  DateTime? _productsAt;
  DateTime? _categoriesAt;

  Future<List<Product>> products({bool force = false}) async {
    if (!force && _products != null && DateTime.now().difference(_productsAt!) < _ttl) {
      return _products!;
    }
    final res = await _api.get('/products');
    _products = listFrom(res, const ['products'])
        .map(Product.new)
        .where((p) => p.isActive && p.raw['status'] != 'draft')
        .toList();
    _productsAt = DateTime.now();
    return _products!;
  }

  Future<List<ProductCategory>> categories({bool force = false}) async {
    if (!force && _categories != null && DateTime.now().difference(_categoriesAt!) < _ttl) {
      return _categories!;
    }
    final res = await _api.get('/product-categories');
    final list = listFrom(res, const ['categories']).map(ProductCategory.new).where((c) => c.isActive).toList();
    list.sort((a, b) {
      final o = a.order.compareTo(b.order);
      return o != 0 ? o : a.name.compareTo(b.name);
    });
    _categories = list;
    _categoriesAt = DateTime.now();
    return _categories!;
  }

  /// Categories that actually have products, with an image fallback taken
  /// from the first product (as the website's category cards do).
  Future<List<CategoryCard>> categoryCards({bool force = false}) async {
    final results = await Future.wait([categories(force: force), products(force: force)]);
    final cats = results[0] as List<ProductCategory>;
    final prods = results[1] as List<Product>;
    final cards = <CategoryCard>[];
    final seen = <String>{};
    for (final c in cats) {
      final items = prods.where((p) => slugify(p.category) == c.slug || slugify(p.category) == slugify(c.name)).toList();
      seen.add(slugify(c.name));
      seen.add(c.slug);
      cards.add(CategoryCard(
        name: c.name,
        slug: c.slug,
        image: c.image ?? items.where((p) => p.image != null).map((p) => p.image).firstOrNull,
        count: items.length,
        category: c,
      ));
    }
    // Product categories without a category record.
    final extra = <String, List<Product>>{};
    for (final p in prods) {
      final s = slugify(p.category);
      if (s.isEmpty || seen.contains(s)) continue;
      extra.putIfAbsent(s, () => []).add(p);
    }
    extra.forEach((slug, items) {
      cards.add(CategoryCard(
        name: items.first.category,
        slug: slug,
        image: items.where((p) => p.image != null).map((p) => p.image).firstOrNull,
        count: items.length,
      ));
    });
    return cards;
  }

  Future<Product> product(String id) async {
    final cached = _products?.where((p) => p.id == id).firstOrNull;
    if (cached != null) return cached;
    final res = await _api.get('/products/$id');
    return Product(objectFrom(res, const ['product']));
  }

  void clear() {
    _products = null;
    _categories = null;
  }
}

class CategoryCard {
  CategoryCard({
    required this.name,
    required this.slug,
    required this.image,
    required this.count,
    this.category,
  });

  final String name;
  final String slug;
  final String? image;
  final int count;
  final ProductCategory? category;
}
