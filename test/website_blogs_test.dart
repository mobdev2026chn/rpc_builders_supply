import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/website/blog_api.dart';
import 'package:rpc_builders_supply/features/staff/website/blog_screens.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

// Web parity of Blog Management: the live panel's yN (banner / category /
// blogs tabs) and nG (create / edit form).

final _settings = <String, dynamic>{
  'banner': {
    'tagName': 'Knowledge Centre',
    'heading': 'Builder Guides',
    'subHeading': 'Site practices',
    'description': 'Guides on cement and steel.',
  },
  'categorySettings': {'tagName': 'KNOWLEDGE TOPICS', 'mainHeader': 'Browse guides'},
  'activeHeroBlogId': 'BLOG-002',
};

final _categories = <Json>[
  {'id': 'CAT-001', 'name': 'Cement & Concrete', 'status': 'Active', 'description': 'Mix designs'},
  {'id': 'CAT-003', 'name': 'Steel & TMT', 'status': 'Inactive'},
];

final _blogs = <Json>[
  {
    'id': 'BLOG-002',
    'heading': 'Reinforcement Checklist',
    'slug': 'reinforcement-checklist',
    'category': 'Steel & TMT',
    'readingTime': 9,
    'images': ['https://cdn.example.com/a.jpg', 'https://cdn.example.com/b.jpg'],
    'videos': [
      {'id': 'VID-1', 'name': 'Rebar walkthrough', 'url': 'https://cdn.example.com/v.mp4', 'type': 'url'},
    ],
    'description': '<h2>Why</h2><p>Check the cover blocks.</p>',
    'isHero': false,
  },
  {
    'id': 'BLOG-001',
    'heading': 'Curing Concrete',
    'slug': 'curing-concrete',
    'category': 'Cement & Concrete',
    'readingTime': 5,
    'images': [],
    'videos': [],
    'description': '<p>Keep it wet.</p>',
    'isHero': true,
  },
  {
    'id': 'BLOG-010',
    'heading': 'Brick Bonds',
    'category': 'Cement & Concrete',
    'readingTime': 4,
    'description': '<p>English bond.</p>',
  },
];

/// ApiClient that answers the blog endpoints and records writes.
class _FakeApi extends ApiClient {
  final calls = <(String, String, Object?)>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    switch (path) {
      case '/blogs/settings':
        return {'success': true, 'data': _settings};
      case '/blogs/categories':
        return {'success': true, 'data': _categories};
      case '/blogs':
        return {'success': true, 'data': _blogs};
    }
    if (path.startsWith('/blogs/')) {
      final id = Uri.decodeComponent(path.substring('/blogs/'.length));
      return {'success': true, 'data': _blogs.firstWhere((b) => b['id'] == id)};
    }
    throw ApiException('unexpected GET $path');
  }

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) async {
    calls.add(('POST', path, body));
    return {'success': true};
  }

  @override
  Future<dynamic> put(String path, {Object? body}) async {
    calls.add(('PUT', path, body));
    return {'success': true};
  }

  @override
  Future<dynamic> delete(String path, {Object? body}) async {
    calls.add(('DELETE', path, body));
    return {'success': true};
  }
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

const _superAdmin = <String, dynamic>{
  '_id': 'u1',
  'fullName': 'Super Admin',
  'email': 'superadmin@rpcbuilders.com',
  'roleName': 'SuperAdmin',
};

/// May view blogs but not change them.
const _viewer = <String, dynamic>{
  '_id': 'u2',
  'fullName': 'Blog Viewer',
  'email': 'viewer@rpcbuilders.com',
  'designation': 'Website',
  'role': {
    'name': 'Blog Viewer',
    'isActive': true,
    'permissions': [
      {
        'module': 'website-management',
        'submodules': [
          {
            'key': 'website-blogs',
            'actions': {'view': true, 'create': false, 'update': false, 'delete': false},
          },
        ],
      },
    ],
  },
};

Future<_FakeApi> _pump(WidgetTester tester, Widget home, {Json user = _superAdmin}) async {
  tester.view.physicalSize = const Size(1600, 5000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  final auth = _FakeAuth();
  await auth.debugSignInForTest(user);
  final api = _FakeApi();
  final router = GoRouter(
    initialLocation: '/page',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('home')),
        routes: [GoRoute(path: 'page', builder: (_, _) => home)],
      ),
    ],
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<ApiClient>.value(value: api),
      ],
      child: MaterialApp.router(theme: AppTheme.panel(dark: false), routerConfig: router),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return api;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final blogs = _blogs.map(BlogPost.new).toList();
  final cats = _categories.map(BlogCategory.new).toList();

  group('blog logic (web yN / nG)', () {
    test('slug, excerpt and path follow the web helpers', () {
      expect(blogSlugify('  Steel & TMT: Bar Bending!  '), 'steel-and-tmt-bar-bending');
      expect(blogExcerpt('<h2>Why</h2><p>Check</p>', 140), 'WhyCheck...');
      expect(blogExcerpt('<p>${'a' * 200}</p>', 140), '${'a' * 140}...');
      expect(blogs[2].path, '/blogs/brick-bonds'); // slug missing → slugified heading
    });

    test('next ids take the highest number + 1, padded to 3', () {
      expect(nextBlogId(blogs), 'BLOG-011');
      expect(nextBlogId(const []), 'BLOG-001');
      expect(nextBlogCategoryId(cats), 'CAT-004');
      expect(nextBlogCategoryId([BlogCategory({'_id': '64ab'})]), 'CAT-001');
    });

    test('blog search covers heading, id and slug but not the category', () {
      expect(filterBlogs(blogs, 'curing', 'ALL').map((b) => b.id), ['BLOG-001']);
      expect(filterBlogs(blogs, 'blog-01', 'ALL').map((b) => b.id), ['BLOG-010']);
      expect(filterBlogs(blogs, 'checklist', 'ALL').length, 1); // slug
      expect(filterBlogs(blogs, 'steel', 'ALL'), isEmpty); // category only
      expect(filterBlogs(blogs, '', 'Cement & Concrete').length, 2);
    });

    test('category filter: name or id, status ALL / Active / Inactive', () {
      expect(filterBlogCategories(cats, 'cat-003', 'ALL').single.name, 'Steel & TMT');
      expect(filterBlogCategories(cats, '', 'Active').single.name, 'Cement & Concrete');
      expect(filterBlogCategories(cats, 'steel', 'Active'), isEmpty);
    });

    test('hero is activeHeroBlogId, else the isHero blog', () {
      expect(resolveHeroBlog(BlogSettings(_settings), blogs)?.id, 'BLOG-002');
      expect(resolveHeroBlog(BlogSettings({'activeHeroBlogId': 'none'}), blogs)?.id, 'BLOG-001');
      expect(resolveHeroBlog(BlogSettings({'activeHeroBlogId': 'curing-concrete'}), blogs)?.id, 'BLOG-001');
      expect(resolveHeroBlog(BlogSettings({}), blogs.take(1).toList()), isNull);
    });

    test('settings fall back to the web defaults only when a section is missing', () {
      final empty = BlogSettings({});
      expect(empty.bannerHeading, 'Construction Guides & Builder’s Blog');
      expect(empty.categoryTagName, 'KNOWLEDGE TOPICS');
      final partial = BlogSettings({'banner': {'heading': 'X'}});
      expect(partial.bannerHeading, 'X');
      expect(partial.bannerTagName, '');
    });

    test('save body: create adds id, author, date and isHero; update does not', () {
      final input = BlogInput(
        heading: ' New Guide ',
        slug: '',
        category: 'Steel & TMT',
        readingTime: 7,
        description: '<p>x</p>',
        images: const ['https://cdn.example.com/a.jpg'],
        videos: const [],
      );
      final create = blogSaveBody(input, newId: 'BLOG-011', now: DateTime(2026, 12, 14));
      expect(create['heading'], 'New Guide');
      expect(create['slug'], 'new-guide');
      expect(create['id'], 'BLOG-011');
      expect(create['author'], 'RPC Site Engineering Team');
      expect(create['date'], 'December 2026');
      expect(create['isHero'], false);
      final update = blogSaveBody(input);
      expect(update.containsKey('id'), isFalse);
      expect(update.containsKey('author'), isFalse);
      expect(update['readingTime'], 7);
    });
  });

  group('blog screens', () {
    testWidgets('banner is locked until Edit; blogs tab shows hero and catalogue', (tester) async {
      await _pump(tester, const WebsiteBlogsScreen());

      expect(find.text('Blogs'), findsOneWidget);
      expect(find.text('Hero Banner Fields'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Live Storefront Hero Preview'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      await tester.tap(find.text('Edit'));
      await tester.pump();
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(find.text('Banner edits cancelled'), findsOneWidget);

      // Network images keep animating, so pump instead of pumpAndSettle.
      await tester.tap(find.text('Blogs'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Blog Hero Featured Article'), findsOneWidget);
      expect(find.text('★ Active Storefront Hero'), findsOneWidget);
      expect(find.text('[BLOG-002] Reinforcement Checklist — (Steel & TMT)'), findsOneWidget); // locked value
      expect(find.text('All Blog Cards Catalog (3)'), findsOneWidget);
      expect(find.text('Showing 3 of 3 articles'), findsOneWidget);
      expect(find.text('★ Hero Article'), findsOneWidget);
      expect(find.text('/blogs/brick-bonds'), findsOneWidget);
      expect(find.text('Add New Blog'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'steel');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Showing 0 of 3 articles'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('category tab: settings, filters, blog counts and status switch', (tester) async {
      final api = await _pump(tester, const WebsiteBlogsScreen(initialTab: 1));

      expect(find.text('Category Settings'), findsOneWidget);
      expect(find.text('Showing 2 of 2 categories'), findsOneWidget);
      expect(find.text('Blogs: 2'), findsOneWidget);
      expect(find.text('Blogs: 1'), findsOneWidget);
      expect(find.text('No description provided'), findsOneWidget);

      await tester.tap(find.text('Inactive Only'));
      await tester.pumpAndSettle();
      expect(find.text('Showing 1 of 2 categories'), findsOneWidget);

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(api.calls.last.$1, 'PUT');
      expect(api.calls.last.$2, '/blogs/categories/CAT-003');
      expect(api.calls.last.$3, {'status': 'Active'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('view-only users get no edit, toggle or create actions', (tester) async {
      await _pump(tester, const WebsiteBlogsScreen(initialTab: 1), user: _viewer);

      expect(find.text('Edit'), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      final toggle = tester.widget<Switch>(find.byType(Switch).first);
      expect(toggle.onChanged, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('create form posts the web JSON body with the next blog id', (tester) async {
      final api = await _pump(tester, const BlogFormScreen());

      expect(find.text('Add New Blog Card'), findsOneWidget);
      expect(find.text('BLOG-011'), findsOneWidget);
      expect(find.text('Cement & Concrete'), findsOneWidget); // first active category

      await tester.enterText(find.widgetWithText(TextFormField, 'Heading *'), 'Plastering Tips');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final (method, path, body) = api.calls.single;
      expect(method, 'POST');
      expect(path, '/blogs');
      final json = body as Json;
      expect(json['id'], 'BLOG-011');
      expect(json['slug'], 'plastering-tips');
      expect(json['category'], 'Cement & Concrete');
      expect(json['readingTime'], 5);
      expect(json['description'], kNewBlogDescription);
      expect(json['isHero'], false);
      expect(json['author'], 'RPC Site Engineering Team');
      expect(find.text('home'), findsOneWidget); // popped back
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit form keeps media and sends PUT without create-only fields', (tester) async {
      final api = await _pump(tester, const BlogFormScreen(blogId: 'BLOG-002'));

      expect(find.text('Edit Blog Article — BLOG-002'), findsOneWidget);
      expect(find.text('2 images'), findsOneWidget);
      expect(find.text('Rebar walkthrough'), findsOneWidget);
      expect(find.text('Steel & TMT (Inactive)'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final (method, path, body) = api.calls.single;
      expect(method, 'PUT');
      expect(path, '/blogs/BLOG-002');
      final json = body as Json;
      expect(json['images'], ['https://cdn.example.com/a.jpg', 'https://cdn.example.com/b.jpg']);
      expect((json['videos'] as List).single['name'], 'Rebar walkthrough');
      expect(json['description'], '<h2>Why</h2><p>Check the cover blocks.</p>'); // unchanged HTML kept
      expect(json.containsKey('id'), isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
