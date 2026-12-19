import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import 'website_common.dart';

// Service categories and their sub-services, as managed by
// Frontend/src/pages/panel/websitemanagement/AdminServices.jsx through
// store/api/servicesApi.js: categories live on /categories and sub-services
// ("service items") on /sub-categories (Backend category / subcategory models).

/// Icon keys accepted by `Category.Icon` (enum in Backend/src/models/category.model.js).
const serviceIconKeys = <String>[
  'package',
  'truck',
  'shield',
  'discount',
  'warehouse',
  'building',
  'layers',
  'hardhat',
  'clipboard',
  'star',
  'starhalf',
  'chevronRight',
  'chevronLeft',
  'clock',
  'cart',
  'flame',
  'calculator',
  'headset',
  'droplets',
  'wrench',
  'container',
  'gauge',
  'flask',
];

/// URL-friendly slug, generated the same way as the web form and the backend.
String serviceSlugify(String text) =>
    text.toLowerCase().trim().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

/// A service category (GET /categories).
class ServiceCategory {
  ServiceCategory(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get title => str(raw, const ['Title', 'title', 'name']);
  String get slug {
    final s = str(raw, const ['Slug', 'slug']);
    return s.isNotEmpty ? s : ServicesRepository.webSlug(title);
  }

  String get description => str(raw, const ['Description', 'description', 'text']);
  String get icon => str(raw, const ['Icon', 'icon'], 'package');
  String get image {
    final a = mediaUrl(raw['categoryImage']);
    return a.isNotEmpty ? a : mediaUrl(raw['image']);
  }

  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

/// A sub-service of a category (GET /sub-categories…).
class ServiceItem {
  ServiceItem(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get name => str(raw, const ['subserviceName', 'subCategoryName', 'title', 'name']);

  /// `variantsName` when it is a list, else `variants`, else none.
  List<String> get variants {
    final v = raw['variantsName'] is List ? raw['variantsName'] : raw['variants'];
    if (v is List) return [for (final e in v) '$e'];
    return const [];
  }

  String get categoryId {
    final c = raw['category'];
    if (c != null) return idOf(c);
    return str(raw, const ['categoryId']);
  }

  String get image {
    final a = mediaUrl(raw['subcategoryImage']);
    return a.isNotEmpty ? a : mediaUrl(raw['image']);
  }
}

/// Category + sub-services API (servicesApi.js).
class ServicesRepository {
  ServicesRepository(this.api);
  final ApiClient api;

  Future<List<ServiceCategory>> categories() async {
    final res = await api.get('/categories');
    return listFrom(res, const ['categories']).map(ServiceCategory.new).toList();
  }

  /// Every sub-service (populated with its category) — used for counts.
  Future<List<ServiceItem>> allItems() async {
    final res = await api.get('/sub-categories');
    return listFrom(res, const ['subcategories']).map(ServiceItem.new).toList();
  }

  /// Sub-services of one category (useGetServiceItemsQuery(categoryId)).
  Future<List<ServiceItem>> itemsByCategory(String categoryId) async {
    final res = await api.get('/sub-categories/category/$categoryId');
    return listFrom(res, const ['subcategories']).map(ServiceItem.new).toList();
  }

  /// The web's slug rule: `title.toLowerCase().replace(/[^a-z0-9]+/g, '-')`.
  static String webSlug(String title) => title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

  /// Category body exactly as the panel sends it (SOe `w`): JSON with both
  /// casings; the slug falls back to the slugified title.
  static Json categoryBody({required String title, required String slug, required String icon, required String text}) {
    final t = title.trim();
    final s = slug.trim().isNotEmpty ? slug.trim() : webSlug(t);
    final d = text.trim();
    return {'Title': t, 'title': t, 'Description': d, 'text': d, 'Icon': icon, 'icon': icon, 'Slug': s, 'slug': s};
  }

  /// POST /categories (create) or PUT /categories/:idOrSlug (update) with [categoryBody].
  Future<void> saveCategory({
    String? id,
    required String title,
    required String slug,
    required String icon,
    required String description,
  }) async {
    final body = categoryBody(title: title, slug: slug, icon: icon, text: description);
    if (id == null || id.isEmpty) {
      await api.post('/categories', body: body);
    } else {
      await api.put('/categories/$id', body: body);
    }
  }

  Future<void> deleteCategory(String id) => api.delete('/categories/$id');

  /// Sub-service body (COe `E`): create also sends `categorySlug` / `slug`.
  static Json itemBody({
    required bool create,
    required String name,
    required String categoryId,
    required String categorySlug,
    required List<String> variants,
  }) {
    final n = name.trim();
    return {
      'subserviceName': n,
      'subCategoryName': n,
      'category': categoryId,
      'categoryId': categoryId,
      if (create) 'categorySlug': categorySlug,
      if (create) 'slug': categorySlug,
      'variants': variants,
      'variantsName': variants,
    };
  }

  /// The web's variant parsing: split on commas, trim, drop blanks.
  static List<String> parseVariants(String text) =>
      text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  /// POST /sub-categories or PUT /sub-categories/:id with [itemBody].
  Future<void> saveItem({
    String? id,
    required String categoryId,
    required String categorySlug,
    required String name,
    required List<String> variants,
  }) async {
    final create = id == null || id.isEmpty;
    final body = itemBody(
      create: create,
      name: name,
      categoryId: categoryId,
      categorySlug: categorySlug,
      variants: variants,
    );
    if (create) {
      await api.post('/sub-categories', body: body);
    } else {
      await api.put('/sub-categories/$id', body: body);
    }
  }

  Future<void> deleteItem(String id) => api.delete('/sub-categories/$id');
}
