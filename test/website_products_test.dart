import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/website/products_screens.dart';
import 'package:rpc_builders_supply/features/staff/website/website_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

// Web-parity checks for Products Management (live panel cOe).

final _catalog = <Json>[
  {
    '_id': 'p1',
    'productName': 'Ambuja Cement Super',
    'productCategory': 'Cement',
    'subCategory': 'OPC 53 Grade',
    'productCode': 'RPC-CEM-01',
    'sku': 'RPC-CEM-01',
    'brand': 'Ambuja',
    'originalRate': 450,
    'mrpRate': 500,
    'stock': 120,
    'unit': 'Per Bag',
    'gstPercentage': 28,
    'offer': 'Flat 5%',
    'isActive': true,
    'isDeal': true,
    'order': 0,
    'specificationFields': [
      {'name': 'Brand', 'value': 'Ambuja'},
      {'name': 'Grade', 'value': ['OPC 53']},
      {'name': 'Bag Weight', 'options': ['50 kg', '25 kg']},
      {'name': 'Empty', 'value': ''},
    ],
    'createdAt': '2026-11-02T10:00:00.000Z',
  },
  {
    '_id': 'p2',
    'productName': 'TMT Bar 12mm',
    'productCategory': 'Steel',
    'productCode': 'RPC-STL-12',
    'brand': 'Tata Tiscon',
    'grade': 'Fe 550D',
    'originalRate': 72000,
    'stock': 8,
    'unit': 'Per Ton',
    'gstPercentage': 0,
    'isActive': true,
    'isDeal': false,
    'order': 1,
    'specificationFields': [],
    'createdAt': '2026-11-05T10:00:00.000Z',
  },
  {
    '_id': 'p3',
    'productName': 'M-Sand',
    'productCategory': 'Sand',
    'originalRate': 1200.6,
    'stock': 0,
    'unit': 'Per Cubic Metre',
    'isActive': false,
    'isDeal': false,
    'createdAt': '2026-11-08T10:00:00.000Z',
  },
  {
    '_id': 'p4',
    'productName': 'Aggregate 20mm',
    'productCategory': 'Aggregates',
    'originalRate': 900,
    'isActive': true,
    'createdAt': '2026-11-09T10:00:00.000Z',
  },
];

/// GET /product-categories (server order: order, name, createdAt).
final _savedCategories = <Json>[
  {
    '_id': 'c2',
    'name': 'Steel',
    'slug': 'steel-tmt',
    'order': 0,
    'isActive': true,
    'subcategories': [],
  },
  {
    '_id': 'c1',
    'name': 'Cement',
    'Title': 'Cement',
    'order': 1,
    'isActive': true,
    'categoryImage': {'url': 'https://cdn.test/cement.png'},
    'subcategories': [
      {'name': 'PPC', 'order': 1},
      {'name': 'OPC 53 Grade', 'order': 0},
    ],
  },
];

List<WebsiteProduct> get _products => sortProductsByCustomOrder(_catalog.map(WebsiteProduct.new));
List<ProductCategory> get _categories => _savedCategories.map(ProductCategory.new).toList();

class _ProductsFakeRepo extends WebsiteRepository {
  _ProductsFakeRepo() : super(ApiClient());

  @override
  Future<List<WebsiteProduct>> products() async => _products;

  @override
  Future<List<ProductCategory>> productCategories() async => _categories;
}

class _ProductsFakeAuth extends AuthController {
  _ProductsFakeAuth() : super(ApiClient(), SessionStore());
}

const _productsAdmin = <String, dynamic>{
  '_id': 'u1',
  'fullName': 'Super Admin',
  'email': 'superadmin@rpcbuilders.com',
  'roleName': 'SuperAdmin',
};

const _productsViewer = <String, dynamic>{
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
        ],
      },
    ],
  },
};

Future<void> _pumpProducts(WidgetTester tester, Widget home, {Json user = _productsAdmin}) async {
  tester.view.physicalSize = const Size(1080, 7000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _ProductsFakeAuth();
  await auth.debugSignInForTest(user);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<ApiClient>.value(value: ApiClient()),
        Provider<WebsiteRepository>.value(value: _ProductsFakeRepo()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('products helpers', () {
    test('category rows: saved in server order, product-only ones after, A to Z', () {
      final rows = productCategoryRows(_categories, _products);
      expect(rows.map((r) => r.name), ['Steel', 'Cement', 'Aggregates', 'Sand']);
      expect(rows.map((r) => r.persisted), [true, true, false, false]);
      expect(rows[0].slug, 'steel-tmt');
      expect(rows[1].slug, 'cement');
      expect(rows[1].image, 'https://cdn.test/cement.png');
      expect(rows[1].subcategories, ['OPC 53 Grade', 'PPC']);
      expect(rows.map((r) => r.productCount), [1, 1, 1, 1]);
      expect(rows[3].isActive, isTrue);
    });

    test('category filter options: saved Title first, then product-only A to Z', () {
      expect(productFilterCategories(_categories, _products), ['Steel', 'Cement', 'Aggregates', 'Sand']);
      expect(productFilterCategories(const [], _products), ['Aggregates', 'Cement', 'Sand', 'Steel']);
    });

    test('search covers name, category, productCode and sku but not brand', () {
      final p1 = _products.firstWhere((p) => p.id == 'p1');
      expect(productMatchesSearch(p1, 'ambuja cement'), isTrue);
      expect(productMatchesSearch(p1, 'cem-01'), isTrue);
      expect(productMatchesSearch(p1, 'CEMENT'), isTrue);
      final p2 = _products.firstWhere((p) => p.id == 'p2');
      expect(productMatchesSearch(p2, 'tata'), isFalse);
      expect(productMatchesSearch(p2, '   '), isTrue);
      expect(p2.matches('tata'), isFalse);
    });

    test('filter keeps the custom order and narrows by category', () {
      expect(filterCatalogProducts(_products).map((p) => p.id), ['p1', 'p2', 'p4', 'p3']);
      expect(filterCatalogProducts(_products, category: 'steel').map((p) => p.id), ['p2']);
      expect(filterCatalogProducts(_products, query: 'rpc').map((p) => p.id), ['p1', 'p2']);
    });

    test('product type filter: unset counts as primary, none picked = all', () {
      final typed = [
        for (final p in _products)
          p.id == 'p2' ? WebsiteProduct({...p.raw, 'productType': 'Secondary'}) : p,
      ];
      expect(productTypeOf(typed.firstWhere((p) => p.id == 'p1')), 'primary');
      expect(productTypeOf(typed.firstWhere((p) => p.id == 'p2')), 'secondary');
      expect(filterCatalogProducts(typed, types: {'secondary'}).map((p) => p.id), ['p2']);
      expect(filterCatalogProducts(typed, types: {'primary'}).map((p) => p.id), ['p1', 'p4', 'p3']);
      expect(filterCatalogProducts(typed, types: {'primary', 'secondary'}).length, 4);
      expect(filterCatalogProducts(typed).length, 4);
    });

    test('spec tags come from specificationFields, else brand / grade', () {
      final tags = productSpecTags(_products.firstWhere((p) => p.id == 'p1'));
      expect(tags.map((t) => t.label), ['Brand: Ambuja', 'Grade: OPC 53', 'Bag Weight: 50 kg, 25 kg']);
      expect(tags.map((t) => t.color), ['blue', 'purple', 'cyan']);
      final fallback = productSpecTags(_products.firstWhere((p) => p.id == 'p2'));
      expect(fallback.map((t) => t.label), ['Brand: Tata Tiscon', 'Grade: Fe 550D']);
      expect(productSpecTags(_products.firstWhere((p) => p.id == 'p3')), isEmpty);
    });

    test('price and GST are printed like the panel', () {
      expect(productPriceText(72000), '₹72,000');
      expect(productPriceText(1200.6), '₹1,201');
      expect(productGstText(_products.firstWhere((p) => p.id == 'p2')), '18%');
      expect(productGstText(_products.firstWhere((p) => p.id == 'p1')), '28%');
    });
  });

  testWidgets('products tab shows the panel row data and pager', (tester) async {
    await _pumpProducts(tester, const WebsiteProductsScreen(initialTab: 1));

    expect(find.text('Products Management'), findsOneWidget);
    expect(find.text('4 materials · 4 categories'), findsOneWidget);
    expect(find.text('Deals'), findsOneWidget);
    expect(find.text('Ambuja Cement Super'), findsOneWidget);
    expect(find.text('📂 OPC 53 Grade'), findsOneWidget);
    expect(find.text('🏷️ Flat 5%'), findsOneWidget);
    expect(find.text('Bag Weight: 50 kg, 25 kg'), findsOneWidget);
    expect(find.text('GST 28%'), findsOneWidget);
    expect(find.text('GST 18%'), findsNWidgets(3));
    expect(find.text('₹1,201'), findsOneWidget);
    expect(find.text('Deal of Day'), findsNWidgets(4));
    expect(find.text('Hidden'), findsOneWidget);
    expect(find.text('Visible'), findsNWidgets(3));
    expect(find.text('1-4 of 4'), findsOneWidget);
    expect(find.text('New Product'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'rpc-stl');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('TMT Bar 12mm'), findsOneWidget);
    expect(find.text('Ambuja Cement Super'), findsNothing);
    expect(find.text('1-1 of 1'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'tata');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('No products found'), findsOneWidget);
    expect(find.text('Add Product'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('categories tab lists order, slug, sub categories and counts', (tester) async {
    await _pumpProducts(tester, const WebsiteProductsScreen());

    expect(find.text('Steel'), findsOneWidget);
    expect(find.text('slug: steel-tmt'), findsOneWidget);
    expect(find.text('slug: aggregates'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#4'), findsOneWidget);
    expect(find.text('OPC 53 Grade'), findsOneWidget);
    expect(find.text('PPC'), findsOneWidget);
    expect(find.text('Sub Categories: None'), findsNWidgets(3));
    expect(find.text('1 product'), findsNWidgets(4));
    expect(find.text('Active'), findsNWidgets(4));
    expect(find.text('New Category'), findsOneWidget);
    expect(find.text('Reorder'), findsOneWidget);
    expect(find.text('1-4 of 4'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'tmt');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Steel'), findsOneWidget);
    expect(find.text('Cement'), findsNothing);
    expect(find.text('Reorder'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('view-only users see disabled switches and no create / edit actions', (tester) async {
    await _pumpProducts(tester, const WebsiteProductsScreen(initialTab: 1), user: _productsViewer);

    expect(find.text('TMT Bar 12mm'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    final switches = tester.widgetList<Switch>(find.byType(Switch));
    expect(switches, isNotEmpty);
    expect(switches.every((s) => s.onChanged == null), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('customize product order is view-only without update rights', (tester) async {
    await _pumpProducts(
      tester,
      ProductOrderScreen(category: 'Cement', products: productsInCategory('cement', _products), canUpdate: false),
    );
    expect(find.text('Customize Product Order'), findsOneWidget);
    expect(find.text('Ambuja Cement Super'), findsOneWidget);
    expect(find.text('1 product — drag rows or use arrows to reorder'), findsOneWidget);
    expect(find.text('Save Order'), findsNothing);
    expect(find.byTooltip('Move up'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('customize product order: Save Order for editors, empty text', (tester) async {
    await _pumpProducts(
      tester,
      ProductOrderScreen(category: 'Cement', products: productsInCategory('Cement', _products), canUpdate: true),
    );
    expect(find.text('Save Order'), findsOneWidget);
    expect(find.byTooltip('Move up'), findsOneWidget);

    await _pumpProducts(
      tester,
      const ProductOrderScreen(key: ValueKey('empty'), category: 'Tiles', products: [], canUpdate: true),
    );
    expect(find.text('No products found in "Tiles"'), findsOneWidget);
    expect(find.text('Save Order'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
