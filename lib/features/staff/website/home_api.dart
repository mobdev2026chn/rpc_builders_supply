import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';

// Home page content (Frontend/src/store/api/homeApi.js):
//   /hero-banners        (multipart `heroBannerImage`)
//   /testimonial-videos  (multipart `testimonialVideo`)
//   /reviews             (JSON)
//   /quest-number        (callback / newsletter numbers collected on the home page)

/// Pages a hero banner button can link to (WEBSITE_ROUTES in AdminHome.jsx).
class HomeLinkOption {
  const HomeLinkOption(this.group, this.label, this.value);
  final String group;
  final String label;
  final String value;
}

const homeBannerLinks = <HomeLinkOption>[
  HomeLinkOption('Main Website Pages', 'Shop Materials / Products', '/products'),
  HomeLinkOption('Main Website Pages', 'Services', '/services'),
  HomeLinkOption('Main Website Pages', 'Material Calculator', '/material-calculator'),
  HomeLinkOption('Main Website Pages', 'Cart', '/cart'),
  HomeLinkOption('About Us Pages', 'About Us', '/about'),
  HomeLinkOption('About Us Pages', 'How It Works', '/about/how-it-works'),
  HomeLinkOption('About Us Pages', 'Why Choose RPC', '/about/why-choose-rpc'),
  HomeLinkOption('About Us Pages', 'Legacy', '/about/legacy'),
  HomeLinkOption('About Us Pages', 'Prestigious Projects', '/about/prestigious-projects'),
  HomeLinkOption('About Us Pages', 'MD & Employees Profile', '/about/md-employees'),
  HomeLinkOption('Engagement & Contacts', 'Contact Us', '/contact'),
  HomeLinkOption('Engagement & Contacts', 'Download App', '/download-app'),
  HomeLinkOption('Engagement & Contacts', 'Become a Vendor', '/become-vendor'),
  HomeLinkOption('Engagement & Contacts', 'Request for Quote', '/rfq'),
];

/// Reviewer roles offered by the web form.
const homeReviewRoles = ['Contractor', 'Site Engineer', 'Architect', 'Home Builder', 'Project Manager'];

/// Hero carousel slide (models/herobanner.model.js).
class HeroBanner {
  HeroBanner(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get image => str(raw, const ['heroBannerImage', 'image']);
  String get eyebrow => str(raw, const ['EyebrowLabel', 'eyebrow', 'eyebrowLabel']);
  String get title => str(raw, const ['title']);
  String get subtitle => str(raw, const ['subtitle']);

  /// "Brand(Orange)" / "safety" → orange theme; everything else is blue.
  bool get isOrange {
    final t = str(raw, const ['Theme', 'theme']);
    return t == 'Brand(Orange)' || t == 'safety';
  }

  String get ctaLabel => str(raw, const ['buttonLabel', 'ctaLabel'], 'Shop Materials');
  String get ctaHref => str(raw, const ['buttonLink', 'ctaHref'], '/products');
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

/// Customer testimonial clip (models/testmonialvideo.model.js).
class TestimonialVideo {
  TestimonialVideo(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get customerName => str(raw, const ['customerName', 'name']);
  String get city => str(raw, const ['city']);
  String get videoUrl => str(raw, const ['testimonialVideo', 'video', 'videoUrl']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  String get fileName {
    final u = Uri.tryParse(videoUrl);
    final last = u?.pathSegments.isNotEmpty == true ? u!.pathSegments.last : '';
    return Uri.decodeComponent(last.isEmpty ? videoUrl : last);
  }
}

/// Customer review / testimonial (models/review.model.js).
class CustomerReview {
  CustomerReview(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get name => str(raw, const ['customerName', 'name']);

  /// `role || 'Contractor'`.
  String get role => str(raw, const ['role'], 'Contractor');

  /// `location || city || ''`.
  String get location => str(raw, const ['location', 'city']);

  /// `Number(rating) || 5`, drawn as whole stars.
  int get rating {
    final n = numOrNull(raw, const ['rating']);
    final r = (n == null || n == 0 ? 5 : n).round();
    return r < 1 ? 1 : (r > 5 ? 5 : r);
  }

  String get quote => str(raw, const ['reviewText', 'quote', 'review', 'message']);
  String get avatar => str(raw, const ['avatar', 'image']);
}

/// Callback / newsletter number collected on the home page (models/questnumber.model.js).
class QuestNumberEntry {
  QuestNumberEntry(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get phone => str(raw, const ['phone', 'phoneNumber', 'mobileNumber']);
  String get name => str(raw, const ['name']);
  String get email => str(raw, const ['email']);
  String get requirement => str(raw, const ['requirement']);
  String get quantity => str(raw, const ['quantity']);
  String get message => str(raw, const ['message']);
  String get status => str(raw, const ['status'], 'new');
  String get source => str(raw, const ['source']);
  String get adminNotes => str(raw, const ['adminNotes']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt', 'created_at']);

  bool get isToday {
    final d = createdAt;
    if (d == null) return false;
    final now = DateTime.now();
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }
}

class HomeRepository {
  HomeRepository(this.api);
  final ApiClient api;

  // ── Hero banners ──
  Future<List<HeroBanner>> heroBanners() async =>
      listFrom(await api.get('/hero-banners'), const ['heroBanners', 'banners']).map(HeroBanner.new).toList();

  /// Same multipart fields as AdminHome.jsx (both naming styles, the backend
  /// normalises them); the image goes in `heroBannerImage`.
  Future<void> saveHeroBanner({
    String? id,
    required String title,
    required String eyebrow,
    required String subtitle,
    required bool orange,
    required String ctaLabel,
    required String ctaHref,
    PickedUpload? image,
  }) async {
    final theme = orange ? 'Brand(Orange)' : 'Brand(Blue)';
    final form = await buildFormData(
      {
        'title': title,
        'EyebrowLabel': eyebrow,
        'eyebrow': eyebrow,
        'subtitle': subtitle,
        'Theme': theme,
        'theme': theme,
        'buttonLabel': ctaLabel.isEmpty ? 'Shop Materials' : ctaLabel,
        'buttonLink': ctaHref.isEmpty ? '/products' : ctaHref,
      },
      files: {
        if (image != null) 'heroBannerImage': [image],
      },
    );
    if (id == null) {
      await api.post('/hero-banners', body: form);
    } else {
      await api.put('/hero-banners/$id', body: form);
    }
  }

  Future<void> deleteHeroBanner(String id) => api.delete('/hero-banners/$id');

  // ── Testimonial videos ──
  /// GET /testimonial-videos de-duplicated like the panel: [dedupeTestimonialVideos].
  Future<List<TestimonialVideo>> testimonialVideos() async =>
      dedupeTestimonialVideos(listFrom(await api.get('/testimonial-videos'), const ['videos']));

  Future<void> saveTestimonialVideo({
    String? id,
    required String customerName,
    required String city,
    PickedUpload? video,
  }) async {
    final form = await buildFormData(
      {'customerName': customerName, 'city': city},
      files: {
        if (video != null) 'testimonialVideo': [video],
      },
    );
    if (id == null) {
      await api.post('/testimonial-videos', body: form);
    } else {
      await api.put('/testimonial-videos/$id', body: form);
    }
  }

  Future<void> deleteTestimonialVideo(String id) => api.delete('/testimonial-videos/$id');

  // ── Reviews ──
  Future<List<CustomerReview>> reviews() async =>
      listFrom(await api.get('/reviews'), const ['reviews']).map(CustomerReview.new).toList();

  Future<void> saveReview({
    String? id,
    required String name,
    required String role,
    required String location,
    required int rating,
    required String quote,
    String avatar = '',
  }) async {
    final body = <String, dynamic>{
      'customerName': name,
      'name': name,
      'role': role,
      'location': location,
      'rating': rating,
      'reviewText': quote,
      'quote': quote,
      'avatar': avatar,
    };
    if (id == null) {
      await api.post('/reviews', body: body);
    } else {
      await api.put('/reviews/$id', body: body);
    }
  }

  Future<void> deleteReview(String id) => api.delete('/reviews/$id');

  // ── Inquiry (quest) numbers ──
  Future<List<QuestNumberEntry>> questNumbers() async =>
      listFrom(await api.get('/quest-number'), const ['questNumbers']).map(QuestNumberEntry.new).toList();

  Future<void> deleteQuestNumber(String id) => api.delete('/quest-number/$id');
}

/// The panel's two de-duplication passes over GET /testimonial-videos:
/// homeApi `transformResponse` drops a repeat id, a repeat video URL, or the
/// same name + city with the same video or within 3 minutes; then the Videos
/// tab (`kOe`) keeps one entry per id and per non-empty name___city.
List<TestimonialVideo> dedupeTestimonialVideos(List<Json> list) {
  String s(Json e, List<String> keys) {
    for (final k in keys) {
      final v = e[k];
      if (v != null && v != '' && v != false && v != 0) return v.toString();
    }
    return '';
  }

  final seen = <({String id, String name, String city, String video, int time})>[];
  final kept = <Json>[];
  for (final e in list) {
    final id = s(e, const ['_id', 'id']);
    final name = s(e, const ['customerName', 'name']).trim().toLowerCase();
    final city = s(e, const ['city']).trim().toLowerCase();
    final video = s(e, const ['testimonialVideo', 'video']).trim();
    final created = e['createdAt'] is String ? DateTime.tryParse(e['createdAt'] as String) : null;
    final time = created?.millisecondsSinceEpoch ?? 0;
    final dup =
        (id.isNotEmpty && seen.any((x) => x.id == id)) ||
        (video.isNotEmpty && seen.any((x) => x.video == video)) ||
        seen.any((x) => x.name == name && x.city == city && (x.video == video || (x.time - time).abs() < 180 * 1000));
    if (dup) continue;
    seen.add((id: id, name: name, city: city, video: video, time: time));
    kept.add(e);
  }
  final ids = <String>{};
  final keys = <String>{};
  final out = <TestimonialVideo>[];
  for (var i = 0; i < kept.length; i++) {
    final v = TestimonialVideo(kept[i]);
    final id = v.id.isNotEmpty ? v.id : '$i';
    if (ids.contains(id)) continue;
    ids.add(id);
    final key = '${v.customerName.toLowerCase()}___${v.city.toLowerCase()}';
    if (key != '___') {
      if (keys.contains(key)) continue;
      keys.add(key);
    }
    out.add(v);
  }
  return out;
}
