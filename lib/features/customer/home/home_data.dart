import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';

/// Data of the website's home page (`pye`) and its homeApi queries, ported
/// from the live bundle.

/// `nc()` — the site's slug: lowercase, drop "&", non-alphanumerics → "-".
String webSlug(String value) => value
    .toLowerCase()
    .replaceAll('&', '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'(^-|-$)'), '');

/// Response rows (array, `{data}` or the backend's `{products}` envelope).
List<Json> _rows(dynamic res) => listFrom(res, const ['products']);

String _trimmed(dynamic v) => v is String ? v.trim() : '';

/// A hero slide as `Ee` builds it.
class HomeBanner {
  HomeBanner(Json b)
      : image = str(b, const ['heroBannerImage', 'image'],
            'https://placehold.co/1600x700/eef2f6/94a3b8?text=RPC+Hero'),
        eyebrow = str(b, const ['EyebrowLabel', 'eyebrow']),
        title = str(b, const ['title']),
        subtitle = str(b, const ['subtitle']),
        safety = b['Theme'] == 'Brand(Orange)' || b['theme'] == 'safety',
        ctaLabel = str(b, const ['buttonLabel', 'ctaLabel'], 'Shop Materials'),
        ctaHref = str(b, const ['buttonLink', 'ctaHref'], '/products');

  final String image;
  final String eyebrow;
  final String title;
  final String subtitle;
  final bool safety;
  final String ctaLabel;
  final String ctaHref;
}

/// One card of the category grid (`getShopCategories`).
class ShopCategory {
  ShopCategory(this.name, this.slug, this.image);
  final String name;
  final String slug;
  String image;
  final List<String> images = [];
  int itemCount = 1;
}

String _firstImage(Json p) {
  dynamic a;
  final pi = p['productImages'];
  final im = p['images'];
  if (pi is List && pi.isNotEmpty) {
    a = pi.first is Map ? (asJson(pi.first)['url'] ?? pi.first) : pi.first;
  }
  if ((a == null || a == '') && im is List && im.isNotEmpty) {
    a = im.first is Map ? (asJson(im.first)['url'] ?? im.first) : im.first;
  }
  if (a == null || a == '') a = p['image'] ?? '';
  if (a is String) return a;
  if (a is Map) return _trimmed(a['url']).isEmpty ? '' : '${a['url']}';
  return '';
}

/// `getShopCategories` transform: active products grouped by category name,
/// in product order, with up to every product's first image.
List<ShopCategory> shopCategories(List<Json> products) {
  final map = <String, ShopCategory>{};
  for (final p in products) {
    if (p['isActive'] == false) continue;
    final name = (_trimmed(p['productCategory']).isNotEmpty ? p['productCategory'] : (p['category'] ?? '')).toString().trim();
    if (name.isEmpty) continue;
    final key = name.toLowerCase();
    final slug = webSlug(name).isEmpty ? key : webSlug(name);
    final img = _firstImage(p);
    final existing = map[key];
    if (existing == null) {
      final c = ShopCategory(name, slug, img);
      if (img.isNotEmpty) c.images.add(img);
      map[key] = c;
    } else {
      existing.itemCount += 1;
      if (img.isNotEmpty && !existing.images.contains(img)) existing.images.add(img);
      if (existing.image.isEmpty && img.isNotEmpty) existing.image = img;
    }
  }
  return map.values.toList();
}

/// A "Deals of the Day" card (`getDealsOfTheDay`).
class HomeDeal {
  HomeDeal({
    required this.id,
    required this.name,
    required this.category,
    required this.image,
    required this.price,
    required this.mrp,
    required this.unit,
  });
  final String id;
  final String name;
  final String category;
  final String image;
  final num price;
  final num mrp;
  final String unit;

  /// `Math.round((mrp - price) / mrp * 100)`.
  int get discount => mrp == 0 ? 0 : ((mrp - price) / mrp * 100).round();
}

String _dealImage(Json e) {
  String pick(dynamic list) {
    if (list is! List) return '';
    for (final n in list) {
      if (n is String && n.trim().isNotEmpty) return n.trim();
      if (n is Map && n['url'] is String && (n['url'] as String).trim().isNotEmpty) return (n['url'] as String).trim();
    }
    return '';
  }

  var t = pick(e['productImages']);
  if (t.isEmpty) t = pick(e['images']);
  if (t.isNotEmpty) return t;
  for (final key in const ['image', 'primaryImage', 'thumbnail']) {
    final v = e[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is Map && v['url'] is String) return (v['url'] as String).trim();
  }
  return '';
}

num _num(dynamic v) {
  if (v is num) return v;
  return num.tryParse('${v ?? ''}'.trim()) ?? 0;
}

/// `getDealsOfTheDay` transform: active products with `isDeal`. MRP falls back
/// to price × 1.15 (rounded) whenever it isn't above the price.
List<HomeDeal> homeDeals(List<Json> products) {
  final out = <HomeDeal>[];
  for (final e in products) {
    final deal = e['isDeal'];
    // `!!e.isDeal`
    if (e['isActive'] == false || deal == null || deal == false || deal == 0 || deal == '') continue;
    final n = _num(e.containsKey('price') ? e['price'] : e['originalRate']);
    final r0 = _num(e.containsKey('mrp') ? e['mrp'] : e['mrpRate']);
    final r = r0 != 0 ? r0 : (n * 1.15).round();
    final cat = e['category'];
    final category = cat is Map
        ? str(asJson(cat), const ['Title', 'name'], 'General')
        : (_trimmed(e['productCategory']).isNotEmpty
            ? _trimmed(e['productCategory'])
            : (cat is String && cat.isNotEmpty ? cat : 'General'));
    out.add(HomeDeal(
      id: str(e, const ['id', '_id']),
      name: str(e, const ['name', 'productName'], 'Building Material'),
      category: category,
      image: _dealImage(e),
      price: n,
      mrp: r > n ? r : (n * 1.15).round(),
      unit: str(e, const ['unit'], 'unit'),
    ));
  }
  return out;
}

/// A customer video (`_e` in pye after the `getAllTestimonialVideos` dedupe).
class HomeVideo {
  HomeVideo(this.id, this.name, this.city, this.video);
  final String id;
  final String name;
  final String city;
  final String video;
}

/// The query's dedupe (same id, same video, or same name + city within 3
/// minutes) followed by pye's mapping and second dedupe by id.
List<HomeVideo> homeVideos(List<Json> rows) {
  final kept = <Json>[];
  final seen = <({String id, String name, String city, String video, int time})>[];
  for (final e in rows) {
    final id = str(e, const ['_id', 'id']);
    final name = _trimmed(e['customerName']).isNotEmpty ? _trimmed(e['customerName']) : _trimmed(e['name']);
    final n = name.toLowerCase();
    final city = _trimmed(e['city']).toLowerCase();
    final video = (_trimmed(e['testimonialVideo']).isNotEmpty ? _trimmed(e['testimonialVideo']) : _trimmed(e['video']));
    final created = DateTime.tryParse('${e['createdAt'] ?? ''}');
    final time = created?.millisecondsSinceEpoch ?? 0;
    final dup = (id.isNotEmpty && seen.any((s) => s.id == id)) ||
        (video.isNotEmpty && seen.any((s) => s.video == video)) ||
        seen.any((s) => s.name == n && s.city == city && (s.video == video || (s.time - time).abs() < 180 * 1000));
    if (dup) continue;
    seen.add((id: id, name: n, city: city, video: video, time: time));
    kept.add(e);
  }
  final out = <HomeVideo>[];
  final ids = <String>{};
  for (var i = 0; i < kept.length; i++) {
    final r = kept[i];
    final video = str(r, const ['videoUrl', 'testimonialVideo', 'video']);
    if (video.isEmpty) continue;
    final id = str(r, const ['_id', 'id'], '$i');
    if (!ids.add(id)) continue;
    out.add(HomeVideo(id, str(r, const ['customerName', 'name'], 'Customer'), str(r, const ['city', 'location'], 'Tamil Nadu'), video));
  }
  return out;
}

/// A testimonial card (`De` in pye).
class HomeReview {
  HomeReview(this.name, this.role, this.rating, this.quote);
  final String name;
  final String role;
  final num rating;
  final String quote;
}

/// `eye` — shown when /reviews returns nothing.
const _fallbackReviews = [
  ('Aravinth Samynathan', 'Erode',
      'Excellent products and outstanding customer service. The team at RPC Builders Supply is highly professional and reliable. Very satisfied with my experience and happy to recommend them!'),
  ('Poovarasu Govindasamy', 'Trusted Partner',
      'We extend our sincere appreciation for your excellent service and quality materials that have supported our projects over the years. Your professionalism, reliability, and dedication have made you a trusted partner in our growth.'),
  ('Santhosh Kumar S', 'Customer',
      'Excellent service, good quality products, reasonable prices, and timely delivery. Highly recommended. Thank you, RPC Builders Supply!'),
  ('Karthik', 'Salem',
      'Thank you RPC Builders Supply for giving all construction material in single website and timely delivery. I have built my house with these builders and they build the house with high quality materials like all types of wires and clamps. They also have beautiful interior design work and beautiful paint finishes. I benefited from them.'),
  ('Selva', 'Erode',
      'The best one stop solution for building materials supply and building plan elevation services in Erode city. They offer quality products and on time delivery. My friend recently took their service and the building plan was very unique — I really liked it.'),
  ('Project NIRVANA', 'Margao (Salcete), South Goa',
      'They are highly skilled contractors and building professionals who bring a wealth of experience, expertise, and dedication to every project. They use high-quality materials and strictly adhere to industry best practices, ensuring every aspect of their work meets the highest standards of quality and durability.'),
  ('Suresh M.', 'Karur',
      'The staff were knowledgeable and responsive throughout the project. The quality of the materials exceeded my expectations.'),
  ('Lakshmi Priya', 'Coimbatore', 'Quality products and professional service. Highly satisfied with the overall experience.'),
  ('Vignesh M.', 'Erode', 'Professional service and high-quality products. Delivery was exactly as promised.'),
  ('Aravind Kumar', 'Erode',
      'Excellent quality building materials and prompt delivery. The team was very supportive throughout our project.'),
];

/// `v` / `De` in pye: /reviews rows (or the built-in list) as cards.
List<HomeReview> homeReviews(List<Json> rows) {
  if (rows.isEmpty) {
    return [for (final (name, role, quote) in _fallbackReviews) HomeReview(name, role, 5, quote)];
  }
  return [
    for (final e in rows)
      HomeReview(
        str(e, const ['customerName', 'name'], 'Verified Customer'),
        str(e, const ['role'], 'Contractor'),
        _num(e['rating']) == 0 ? 5 : _num(e['rating']),
        str(e, const ['reviewText', 'quote']),
      ),
  ];
}

/// `yC()` — time left until midnight as HH:MM:SS.
String untilMidnight(DateTime now) {
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final ms = midnight.difference(now).inMilliseconds;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(ms ~/ 3600000)}:${two((ms ~/ 60000) % 60)}:${two((ms ~/ 1000) % 60)}';
}

class HomeContent {
  HomeContent(this.banners, this.products, this.videos, this.reviews);
  final List<HomeBanner> banners;
  final List<Json> products;
  final List<HomeVideo> videos;
  final List<HomeReview> reviews;

  late final List<ShopCategory> categories = shopCategories(products);
  late final List<HomeDeal> deals = homeDeals(products);
}

/// The home page's queries: hero banners, products (categories + deals),
/// testimonial videos and reviews. Each section fails on its own.
Future<HomeContent> loadHomeContent(ApiClient api) async {
  Future<List<Json>> rows(String path) async {
    try {
      return _rows(await api.get(path));
    } catch (_) {
      return const [];
    }
  }

  final results = await Future.wait([
    rows('/hero-banners'),
    rows('/products'),
    rows('/testimonial-videos'),
    rows('/reviews'),
  ]);
  return HomeContent(
    results[0].map(HomeBanner.new).toList(),
    results[1],
    homeVideos(results[2]),
    homeReviews(results[3]),
  );
}

/// POST /quest-number — the FAQ "Got A Question For RPC?" callback form.
Future<void> submitCallbackNumber(ApiClient api, String mobile) => api.post('/quest-number', body: {
      'name': 'Newsletter Subscriber',
      'phone': mobile,
      'mobileNumber': mobile,
      'email': '',
      'requirement': 'Newsletter / Callback Request',
      'quantity': '',
      'message': 'User requested a callback via the FAQ newsletter form on the home page.',
      'status': 'new',
      'source': 'home_faq_newsletter',
    });
