import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'website_common.dart';

// Blog management — the live panel's blogApi (GET/PUT /blogs/settings…,
// /blogs/categories, /blogs, POST /blogs/upload-media) and the logic of its
// AdminBlogs tabs (yN) and CreateBlog form (nG).

/// Same slug rule as the web's `fN` / blog.service.js `slugify`.
String blogSlugify(String text) => text
    .toLowerCase()
    .trim()
    .replaceAll('&', '-and-')
    .replaceAll(RegExp(r'[\s\W-]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// Plain-text view of the article HTML (the preview sheet and the editor).
String blogPlainText(String html) {
  var t = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</(p|h[1-6]|li|blockquote|div)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'<[^>]*>'), '');
  t = t
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  return t.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// The web's card / hero snippet: `description.replace(/<[^>]*>/g,'').slice(0, n) + '...'`.
String blogExcerpt(String html, int length) {
  final text = html.replaceAll(RegExp(r'<[^>]*>'), '');
  return '${text.length > length ? text.substring(0, length) : text}...';
}

/// Whether the text already contains HTML markup (kept as-is on save).
bool blogLooksLikeHtml(String text) => RegExp(r'<\s*[a-zA-Z][^>]*>').hasMatch(text);

/// Turns plain text typed on the phone into simple HTML paragraphs
/// (blank line → new paragraph, single newline → `<br>`).
String blogTextToHtml(String text) {
  if (blogLooksLikeHtml(text)) return text.trim();
  String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  return text
      .trim()
      .split(RegExp(r'\n\s*\n'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .map((p) => '<p>${esc(p).replaceAll('\n', '<br>')}</p>')
      .join();
}

/// Editor content of a new article on the web (CreateBlog default).
const kNewBlogDescription =
    '<h2>Article Overview</h2><p>Provide a comprehensive and practical guide for builders and engineers...</p>';

/// Category the web falls back to when there are no categories.
const kDefaultBlogCategory = 'Cement & Concrete';

/// JS `parseInt(s, 10)`: leading integer of [s], or null (NaN).
int? _jsParseInt(String s) {
  final m = RegExp(r'^\s*([+-]?\d+)').firstMatch(s);
  return m == null ? null : int.tryParse(m.group(1)!);
}

String _nextId(Iterable<String> ids, String prefix) {
  var max = 0;
  for (final id in ids) {
    final n = _jsParseInt(id.replaceFirst(prefix, ''));
    if (n != null && n > max) max = n;
  }
  return '$prefix${(max + 1).toString().padLeft(3, '0')}';
}

/// Next category ID shown (and sent) by the web's Add Category form: `CAT-00n`.
String nextBlogCategoryId(List<BlogCategory> categories) =>
    _nextId(categories.map((c) => str(c.raw, const ['id'])), 'CAT-');

/// Next blog ID of the web's create form (`qOe`): `BLOG-00n`.
String nextBlogId(List<BlogPost> blogs) => _nextId(blogs.map((b) => str(b.raw, const ['id'], '0')), 'BLOG-');

/// `new Date().toLocaleDateString('en-US', {month: 'long', year: 'numeric'})`.
String blogDateLabel(DateTime now) => DateFormat('MMMM yyyy', 'en_US').format(now);

/// Categories tab filter: name or ID contains the search; status `ALL` / `Active` / `Inactive`.
List<BlogCategory> filterBlogCategories(List<BlogCategory> all, String query, String status) {
  final q = query.toLowerCase();
  return all
      .where(
        (c) =>
            (c.name.toLowerCase().contains(q) || c.id.toLowerCase().contains(q)) &&
            (status == 'ALL' || c.status == status),
      )
      .toList();
}

/// Blogs tab filter: heading, ID or slug contains the search (the web does
/// not search the category); [category] `ALL` or a category name.
List<BlogPost> filterBlogs(List<BlogPost> all, String query, String category) {
  final q = query.toLowerCase();
  return all.where((b) {
    final text =
        b.heading.toLowerCase().contains(q) ||
        b.id.toLowerCase().contains(q) ||
        (b.slug.isNotEmpty && b.slug.toLowerCase().contains(q));
    return text && (category == 'ALL' || b.category == category);
  }).toList();
}

/// Featured hero: `activeHeroBlogId` (matched by id, slug or `_id`), else the
/// first blog flagged `isHero`; null when none.
BlogPost? resolveHeroBlog(BlogSettings settings, List<BlogPost> blogs) {
  final key = settings.activeHeroBlogId;
  if (key.isNotEmpty && !const ['none', 'null', 'undefined'].contains(key)) {
    for (final b in blogs) {
      if (b.matchesKey(key)) return b;
    }
  }
  for (final b in blogs) {
    if (b.isHero) return b;
  }
  return null;
}

/// Singleton blog page settings (GET /blogs/settings). Missing sections fall
/// back to the web's defaults (`GOe` banner, `KOe` category settings).
class BlogSettings {
  BlogSettings(this.raw);
  final Json raw;

  static const defaultTagName = 'Knowledge Centre';
  static const defaultHeading = 'Construction Guides & Builder’s Blog';
  static const defaultSubHeading = 'Material Know-How, Site Practices & Practical Checklists';
  static const defaultDescription =
      'Straightforward guides on cement, sand, steel, bricks and site planning — written for contractors, site '
      'engineers and home builders across Tamil Nadu.';
  static const defaultCategoryTagName = 'KNOWLEDGE TOPICS';
  static const defaultMainHeader = 'Browse Construction & Building Guides by Category';

  bool get _hasBanner => raw['banner'] is Map;
  bool get _hasCategory => raw['categorySettings'] is Map;
  Json get _banner => asJson(raw['banner']);
  Json get _category => asJson(raw['categorySettings']);

  String get bannerTagName => _hasBanner ? str(_banner, const ['tagName']) : defaultTagName;
  String get bannerHeading => _hasBanner ? str(_banner, const ['heading']) : defaultHeading;
  String get bannerSubHeading => _hasBanner ? str(_banner, const ['subHeading']) : defaultSubHeading;
  String get bannerDescription => _hasBanner ? str(_banner, const ['description']) : defaultDescription;
  String get categoryTagName => _hasCategory ? str(_category, const ['tagName', 'TagName']) : defaultCategoryTagName;
  String get categoryMainHeader => _hasCategory ? str(_category, const ['mainHeader']) : defaultMainHeader;
  String get activeHeroBlogId => str(raw, const ['activeHeroBlogId']);
  String get updatedAt => str(raw, const ['updatedAt']);
}

class BlogCategory {
  BlogCategory(this.raw);
  final Json raw;

  /// Business id (`CAT-001`) — the backend accepts it or the Mongo `_id`.
  String get id => str(raw, const ['id'], idOf(raw['_id']));
  String get name => str(raw, const ['name']);
  String get slug => str(raw, const ['slug']);
  String get description => str(raw, const ['description']);
  String get status => str(raw, const ['status'], 'Active');
  bool get isActive => status == 'Active';
  num get order => numOr(raw, const ['order']);
}

class BlogPost {
  BlogPost(this.raw);
  final Json raw;

  /// Business id (`BLOG-001`), falling back to the Mongo `_id`.
  String get id => str(raw, const ['id'], idOf(raw['_id']));
  String get mongoId => idOf(raw['_id']);
  String get heading => str(raw, const ['heading', 'title']);
  String get slug => str(raw, const ['slug']);

  /// The `/blogs/<slug>` path the web shows (slug, else the slugified heading).
  String get path => '/blogs/${slug.isNotEmpty ? slug : blogSlugify(heading)}';
  String get category => str(raw, const ['category']);
  num get readingTime => numOr(raw, const ['readingTime'], 5);
  List<String> get images => mediaUrls(raw['images']);
  String get image => images.isEmpty ? '' : images.first;

  /// Stored `{id, name, url, type}` entries (`type` is `file` or `url`), as-is.
  List<Json> get videos => asJsonList(raw['videos']);

  String get description => str(raw, const ['description']);
  String get author => str(raw, const ['author']);
  String get date => str(raw, const ['date']);
  bool get isHero => boolOr(raw, const ['isHero']);
  String get status => str(raw, const ['status'], 'Active');
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);

  bool matchesKey(String key) => key.isNotEmpty && (key == id || key == slug || key == mongoId);
}

/// Values of the blog form. Photos and video files are uploaded first
/// (POST /blogs/upload-media), so [images] / [videos] hold URLs only.
class BlogInput {
  BlogInput({
    required this.heading,
    required this.slug,
    required this.category,
    required this.readingTime,
    required this.description,
    required this.images,
    required this.videos,
  });

  final String heading;
  final String slug;
  final String category;
  final num readingTime;
  final String description;
  final List<String> images;

  /// `{id, name, url, type}` entries.
  final List<Json> videos;
}

/// JSON body of POST /blogs (when [newId] is set) or PUT /blogs/:id — the
/// web's CreateBlog save: create also sends `id`, `author`, `date`, `isHero: false`.
Json blogSaveBody(BlogInput input, {String? newId, DateTime? now}) => {
  'heading': input.heading.trim(),
  'slug': blogSlugify(input.slug.isNotEmpty ? input.slug : input.heading),
  'category': input.category,
  'readingTime': input.readingTime == 0 ? 5 : input.readingTime,
  'images': input.images,
  'videos': input.videos,
  'description': input.description,
  if (newId != null) ...{
    'id': newId,
    'author': 'RPC Site Engineering Team',
    'date': blogDateLabel(now ?? DateTime.now()),
    'isHero': false,
  },
};

/// Settings, categories and articles — the three queries of the web page.
class BlogPageData {
  BlogPageData(this.settings, this.categories, this.blogs);
  final BlogSettings settings;
  final List<BlogCategory> categories;
  final List<BlogPost> blogs;

  BlogPost? get hero => resolveHeroBlog(settings, blogs);
  int blogsIn(String category) => blogs.where((b) => b.category == category).length;
}

class BlogRepository {
  BlogRepository(this.api);
  final ApiClient api;

  Future<BlogPageData> page() async {
    final r = await Future.wait<Object>([settings(), categories(), blogs()]);
    return BlogPageData(r[0] as BlogSettings, r[1] as List<BlogCategory>, r[2] as List<BlogPost>);
  }

  // ── Settings ──
  Future<BlogSettings> settings() async => BlogSettings(objectFrom(await api.get('/blogs/settings')));

  Future<void> updateBanner({
    required String tagName,
    required String heading,
    required String subHeading,
    required String description,
  }) => api.put(
    '/blogs/settings/banner',
    body: {'tagName': tagName, 'heading': heading, 'subHeading': subHeading, 'description': description},
  );

  Future<void> updateCategorySettings({required String tagName, required String mainHeader}) =>
      api.put('/blogs/settings/category', body: {'tagName': tagName, 'mainHeader': mainHeader});

  /// PUT /blogs/hero/:id — `none` clears the featured hero article.
  Future<void> setHero(String? blogId) =>
      api.put('/blogs/hero/${Uri.encodeComponent(blogId == null || blogId.isEmpty ? 'none' : blogId)}');

  // ── Categories (API order) ──
  Future<List<BlogCategory>> categories() async => listFrom(await api.get('/blogs/categories'), const [
    'categories',
  ]).map(BlogCategory.new).where((c) => c.name.isNotEmpty).toList();

  /// POST /blogs/categories (with the generated [newId]) or PUT
  /// /blogs/categories/:id — body `{id, name, description, status, slug}`.
  Future<void> saveCategory({
    String? id,
    String? newId,
    required String name,
    required String description,
    required String status,
  }) {
    final editing = id != null && id.isNotEmpty;
    final body = {
      'id': editing ? id : newId,
      'status': status,
      'name': name.trim(),
      'description': description.trim(),
      'slug': blogSlugify(name.trim()),
    };
    if (!editing) return api.post('/blogs/categories', body: body);
    return api.put('/blogs/categories/${Uri.encodeComponent(id)}', body: body);
  }

  Future<void> setCategoryStatus(String id, String status) =>
      api.put('/blogs/categories/${Uri.encodeComponent(id)}', body: {'status': status});

  Future<void> deleteCategory(String id) => api.delete('/blogs/categories/${Uri.encodeComponent(id)}');

  // ── Blogs (API order: hero first, then newest) ──
  Future<List<BlogPost>> blogs() async =>
      listFrom(await api.get('/blogs'), const ['blogs']).map(BlogPost.new).toList();

  Future<BlogPost> blog(String id) async =>
      BlogPost(objectFrom(await api.get('/blogs/${Uri.encodeComponent(id)}'), const ['blog']));

  /// POST /blogs/upload-media (multipart `file`) → the S3 URL.
  Future<String> uploadMedia(PickedUpload file) async {
    final form = FormData()..files.add(MapEntry('file', await file.toMultipart()));
    final url = str(asJson(await api.post('/blogs/upload-media', body: form)), const ['url']);
    if (url.isEmpty) throw ApiException('S3 upload returned no URL');
    return url;
  }

  /// POST /blogs (create, [newId] = the generated BLOG-00n) or PUT /blogs/:id, JSON.
  Future<void> saveBlog({String? id, String? newId, required BlogInput input}) async {
    if (id == null || id.isEmpty) {
      await api.post('/blogs', body: blogSaveBody(input, newId: newId ?? 'BLOG-001'));
    } else {
      await api.put('/blogs/${Uri.encodeComponent(id)}', body: blogSaveBody(input));
    }
  }

  Future<void> deleteBlog(String id) => api.delete('/blogs/${Uri.encodeComponent(id)}');
}

/// `data:` URL of a picked file — the web's fallback when the direct S3
/// upload fails (the backend uploads it on save).
Future<String> blogDataUrl(PickedUpload file) async =>
    'data:${mimeTypeFor(file.extension)};base64,${base64Encode(await file.file.readAsBytes())}';
