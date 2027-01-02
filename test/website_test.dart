import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/website/about_api.dart';
import 'package:rpc_builders_supply/features/staff/website/deals_screens.dart';
import 'package:rpc_builders_supply/features/staff/website/home_api.dart';
import 'package:rpc_builders_supply/features/staff/website/home_screens.dart';
import 'package:rpc_builders_supply/features/staff/website/products_screens.dart';
import 'package:rpc_builders_supply/features/staff/website/services_api.dart';
import 'package:rpc_builders_supply/features/staff/website/stages_screen.dart';
import 'package:rpc_builders_supply/features/staff/website/website_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/website/website_repository.dart';
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart' show ChartTipCard;
import 'package:rpc_builders_supply/state/auth_controller.dart';

/// Products shaped like GET /products (product.service.js normalizeProduct).
final _products = <Json>[
  {
    '_id': 'p1',
    'productName': 'Ambuja Cement Super',
    'productCategory': 'Cement',
    'subCategory': 'OPC 53 Grade',
    'productType': 'primary',
    'productCode': 'RPC-CEM-01',
    'brand': 'Ambuja',
    'originalRate': 450,
    'mrpRate': 500,
    'stock': 120,
    'unit': 'Per Bag',
    'isActive': true,
    'isDeal': true,
    'order': 0,
    'productImages': [],
    'createdAt': '2026-11-02T10:00:00.000Z',
  },
  {
    '_id': 'p2',
    'productName': 'TMT Bar 12mm',
    'productCategory': 'Steel',
    'productType': 'secondary',
    'productCode': 'RPC-STL-12',
    'originalRate': 72000,
    'mrpRate': 75000,
    'stock': 8,
    'unit': 'Per Ton',
    'isActive': true,
    'isDeal': false,
    'order': 1,
    'createdAt': '2026-11-05T10:00:00.000Z',
  },
  {
    '_id': 'p3',
    'productName': 'M-Sand',
    'productCategory': 'Sand',
    'originalRate': 1200,
    'stock': 0,
    'unit': 'Per Cubic Metre',
    'isActive': false,
    'isDeal': false,
    'createdAt': '2026-11-08T10:00:00.000Z',
  },
];

/// Categories shaped like GET /product-categories.
final _categories = <Json>[
  {
    '_id': 'c1',
    'name': 'Cement',
    'slug': 'cement',
    'order': 0,
    'isActive': true,
    'subcategories': [
      {'name': 'OPC 53 Grade', 'order': 0},
      {'name': 'PPC', 'order': 1},
    ],
  },
  {'_id': 'c2', 'name': 'Steel', 'slug': 'steel', 'order': 1, 'isActive': true, 'subcategories': []},
];

class _FakeWebsiteRepository extends WebsiteRepository {
  _FakeWebsiteRepository() : super(ApiClient());

  final List<Json> createdStages = [];
  final List<Json> _stageRows = [
    {
      '_id': 'st1',
      'stageName': 'Naresh Stage',
      'productCategories': ['AAC BLOCK', 'Cement'],
      'products': ['Primary', 'Secondary'],
      'subcategories': ['RENACON', 'TAN INDIA'],
      'productNames': ['AAC BLOCK (6 INCH)', 'AAC BLOCK (8 INCH)'],
    },
  ];

  @override
  Future<List<WebsiteProduct>> products() async =>
      sortProductsByCustomOrder(_products.map(WebsiteProduct.new));

  @override
  Future<List<ProductCategory>> productCategories() async => _categories.map(ProductCategory.new).toList();

  @override
  Future<List<Json>> dashboardBlogs() async => [
    {'_id': 'b1', 'heading': 'Curing concrete', 'isPublished': true},
    {'_id': 'b2', 'heading': 'Draft guide', 'status': 'draft'},
  ];

  @override
  Future<List<StageRecord>> stages({String? search}) async => _stageRows.map(StageRecord.new).toList();

  @override
  Future<StageRecord> createStage(Json body) async {
    createdStages.add(body);
    final row = {'_id': 'st${_stageRows.length + 1}', ...body};
    _stageRows.add(row);
    return StageRecord(row);
  }

  @override
  Future<StageRecord> updateStage(String id, Json body) async => StageRecord({'_id': id, ...body});

  @override
  Future<void> deleteStage(String id) async {
    _stageRows.removeWhere((s) => s['_id'] == id);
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

/// A Website-designation user who may only view products.
const _viewer = <String, dynamic>{
  '_id': 'u2',
  'fullName': 'Web Viewer',
  'email': 'viewer@rpcbuilders.com',
  'designation': 'Website',
  'role': {
    'name': 'Website Viewer',
    'isActive': true,
    'permissions': [
      {
        'module': 'website-management',
        'submodules': [
          {
            'key': 'website-products',
            'actions': {'view': true, 'create': false, 'update': false, 'delete': false},
          },
          {
            'key': 'website-dashboard',
            'actions': {'view': true},
          },
        ],
      },
    ],
  },
};

Future<void> _pump(WidgetTester tester, Widget home, {Json user = _superAdmin, bool dark = false}) async {
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _FakeAuth();
  await auth.debugSignInForTest(user);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<ApiClient>.value(value: ApiClient()),
        Provider<WebsiteRepository>.value(value: _FakeWebsiteRepository()),
      ],
      child: MaterialApp(
        theme: AppTheme.panel(dark: dark),
        home: home,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('website dashboard shows the web KPIs, charts and sections (aG)', (tester) async {
    await _pump(tester, const WebsiteDashboardScreen());

    expect(find.text('Website Management'), findsWidgets);
    expect(find.text('Total Products'), findsOneWidget);
    expect(find.text('3'), findsWidgets); // total products
    expect(find.text('1 / 6'), findsOneWidget); // deals of the day vs limit
    expect(find.text('Product Categories'), findsOneWidget);
    expect(find.text('Live Deal Products'), findsOneWidget);
    expect(find.text('Category Distribution'), findsOneWidget);
    expect(find.text('Deal Status'), findsOneWidget);
    expect(find.text('Active Deals'), findsOneWidget);
    expect(find.text('Regular Products'), findsOneWidget);
    expect(find.text('Price Range Distribution'), findsOneWidget);
    expect(find.text('10000+'), findsOneWidget);
    expect(find.text('Website Pages & Sections'), findsOneWidget);
    expect(find.text('Products Catalog'), findsOneWidget);
    expect(find.text('Blog Management'), findsOneWidget);
    expect(find.text('Catalog Products'), findsOneWidget);
    expect(find.text('Ambuja Cement Super'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Add New Product'),
      300,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('Add New Product'), findsOneWidget); // super admin may create
    // Mobile-only extras that are not on the web page.
    expect(find.text('Recent Products'), findsNothing);
    expect(find.text('Products by Category'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('website dashboard charts: count and share legends, bar and ring tooltips', (tester) async {
    await _pump(tester, const WebsiteDashboardScreen());
    await tester.pump(const Duration(seconds: 1));
    // Three categories of one product each, 1 deal of 3 products.
    expect(find.text('1 · 33%'), findsNWidgets(4));
    expect(find.text('2 · 67%'), findsOneWidget);

    // Price Range Distribution: the band over "N Products".
    await tester.tapAt(tester.getCenter(find.text('10000+')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('1  Products', findRichText: true), findsWidgets);

    // Deal Status: the inner ring (Active Deals) sits just above the legend.
    final legend = tester.getCenter(find.text('Active Deals'));
    await tester.tapAt(Offset(tester.view.physicalSize.width / tester.view.devicePixelRatio / 2, legend.dy - 78));
    await tester.pump();
    final tip = find.byType(ChartTipCard);
    expect(tip, findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('Active Deals')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('33%')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('website dashboard renders in dark mode without errors', (tester) async {
    await _pump(tester, const WebsiteDashboardScreen(), dark: true);
    expect(find.text('Total Products'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('view-only users get no create button on products', (tester) async {
    await _pump(tester, const WebsiteProductsScreen(initialTab: 1), user: _viewer);

    expect(find.text('TMT Bar 12mm'), findsOneWidget);
    expect(find.text('New Product'), findsNothing);
    expect(find.text('Add Product'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('dashboard figures (aG)', () {
    final data = WebsiteDashboardData(products: _products.map(WebsiteProduct.new).toList());

    test('category count uses distinct active product categories', () {
      expect(data.categoryCount, 2); // cement, steel (sand is inactive)
      expect(data.liveDealCount, 1);
      expect(data.dealCount, 1);
    });

    test('price is price || sellingPrice || originalRate', () {
      expect(WebsiteDashboardData.priceOf(WebsiteProduct({'price': 0, 'sellingPrice': 10, 'originalRate': 5})), 10);
      expect(WebsiteDashboardData.priceOf(WebsiteProduct({'originalRate': '450'})), 450);
      expect(data.catalogValue, 450 + 72000 + 1200);
    });

    test('deals module only counts deal products', () {
      final deals = data.forModule('deals');
      expect(deals.products.map((p) => p.id), ['p1']);
      expect(deals.liveDealCount, 1);
    });
  });

  group('deals of the day (_Oe)', () {
    final all = [
      {'_id': 'a', 'productName': 'Cement', 'productCategory': 'Cement', 'originalRate': 400, 'mrpRate': 500, 'isDeal': true},
      {'_id': 'b', 'name': 'Bar', 'category': {'Title': 'Steel'}, 'price': 100, 'brand': 'Tata'},
      {'_id': 'c', 'productName': 'Sand', 'category': null, 'originalRate': 50, 'mrpRate': 0, 'sku': 'S-1'},
    ].map((e) => DealProduct(WebsiteProduct(e))).toList();

    test('maps price, MRP, discount and category like the web', () {
      expect(all[0].price, 400);
      expect(all[0].mrp, 500);
      expect(all[0].discountPct, 20);
      expect(all[1].category, 'Steel');
      expect(all[1].mrp, 100);
      expect(all[2].category, 'General');
      expect(all[2].mrp, 50); // mrpRate 0 falls back to the price
      expect(all[2].productCode, 'S-1');
      expect(dealCategories(all), ['Cement', 'General', 'Steel']);
    });

    test('available products exclude deals and match search / category', () {
      expect(availableDealProducts(all).map((p) => p.id), ['b', 'c']);
      expect(availableDealProducts(all, query: 'tata').map((p) => p.id), ['b']);
      expect(availableDealProducts(all, category: 'General').map((p) => p.id), ['c']);
      expect(dealPriceText(72000), '₹72,000');
    });
  });

  test('services bodies follow the web (SOe / COe)', () {
    expect(ServicesRepository.webSlug('Water Proofing & Repair'), 'water-proofing-repair');
    final cat = ServicesRepository.categoryBody(title: ' Painting ', slug: '', icon: 'Paintbrush', text: 'Walls');
    expect(cat['Title'], 'Painting');
    expect(cat['slug'], 'painting');
    expect(cat['Description'], 'Walls');
    final item = ServicesRepository.itemBody(
      create: true,
      name: 'Interior',
      categoryId: 'c1',
      categorySlug: 'painting',
      variants: ServicesRepository.parseVariants('Matte, , Gloss'),
    );
    expect(item['subserviceName'], 'Interior');
    expect(item['slug'], 'painting');
    expect(item['variantsName'], ['Matte', 'Gloss']);
    expect(
      ServicesRepository.itemBody(create: false, name: 'x', categoryId: 'c1', categorySlug: 's', variants: const [])
          .containsKey('categorySlug'),
      isFalse,
    );
  });

  test('home: testimonial videos are de-duplicated like the panel', () {
    final videos = dedupeTestimonialVideos([
      {'_id': 'v1', 'customerName': 'Ravi', 'city': 'Erode', 'testimonialVideo': 'https://x/a.mp4'},
      {'_id': 'v1', 'customerName': 'Ravi', 'city': 'Erode', 'testimonialVideo': 'https://x/a.mp4'},
      {'_id': 'v2', 'customerName': 'Other', 'city': 'Salem', 'testimonialVideo': 'https://x/a.mp4'},
      {'_id': 'v3', 'customerName': 'ravi', 'city': 'erode', 'testimonialVideo': 'https://x/b.mp4'},
      {'_id': 'v4', 'customerName': 'Kumar', 'city': 'Salem', 'testimonialVideo': 'https://x/c.mp4'},
    ]);
    expect(videos.map((v) => v.id), ['v1', 'v4']);
  });

  test('home: inquiry numbers search and date format', () {
    final numbers = [
      QuestNumberEntry({'_id': 'q1', 'phone': '9876543210'}),
      QuestNumberEntry({'_id': 'q2', 'phone': '9123456780'}),
    ];
    expect(filterQuestNumbers(numbers, '').length, 2);
    expect(filterQuestNumbers(numbers, ' 987 ').map((n) => n.id), ['q1']);
    expect(questNumberDate(DateTime(2026, 3, 5, 14, 7)), '05 Mar 2026, 02:07 pm');
    expect(questNumberDate(null), '—');
  });

  test('about: overview paragraphs follow FOe', () {
    expect(AboutRepository.overviewParagraphs('One\n\n  Two \n \nThree\n'), ['One', 'Two', 'Three']);
    expect(AboutOverview({'paragraphs': ['A', 'B'], 'companyOverview': 'X'}).companyOverview, 'A\n\nB');
    expect(AboutOverview({'companyOverview': 'X'}).companyOverview, 'X');
    expect(AboutOverview(const {}).isNew, isTrue);
  });

  group('stage management (AdminStageManagement)', () {
    final cats = _categories.map(ProductCategory.new).toList();
    final prods = _products.map(WebsiteProduct.new).toList();

    test('cascading options narrow categories, subcategories and product names', () {
      expect(stageProductTypeOptions(prods), ['Primary', 'Secondary']);
      expect(stageCategoryOptions(cats, prods, ['Secondary']), ['Steel']);
      expect(stageSubcategoryOptions(cats, prods, ['Cement'], ['Primary']), ['OPC 53 Grade']);
      expect(stageProductNameOptions(prods, ['Cement'], ['Primary'], ['OPC 53 Grade']), ['Ambuja Cement Super']);
      expect(stageProductNameOptions(prods, const [], ['Secondary'], const []), ['TMT Bar 12mm']);
    });

    testWidgets('Stage Management screen renders Create Stage form, table and search', (tester) async {
      await _pump(tester, const WebsiteStagesScreen());
      await tester.pumpAndSettle();

      expect(find.text('Stage Management'), findsWidgets);
      expect(find.text('Create Stage'), findsWidgets);
      expect(find.text('Stages List'), findsOneWidget);
      expect(find.text('Naresh Stage'), findsOneWidget);
      expect(find.text('AAC BLOCK'), findsOneWidget);
      expect(find.text('RENACON'), findsOneWidget);
      expect(find.text('AAC BLOCK (6 INCH)'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Search stages...'), 'UnknownStage');
      await tester.pump();
      expect(find.text('No stages created yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
