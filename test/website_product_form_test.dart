import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/website/product_form_logic.dart';
import 'package:rpc_builders_supply/features/staff/website/product_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/website/website_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

/// A 1×1 PNG so image tiles render offline.
const _png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

/// Products shaped like GET /products (product.service.js normalizeProduct).
final _products = <Json>[
  {
    '_id': 'p1',
    'productName': 'Ambuja Cement Super',
    'productCategory': 'Cement',
    'category': 'Cement',
    'subCategory': 'OPC 53 Grade',
    'productCode': 'RPC-CEM-01',
    'brand': 'Ambuja',
    'grade': 'OPC 53',
    'originalRate': 450,
    'price': 450,
    'mrpRate': 500,
    'mrp': 500,
    'stock': 120,
    'unit': 'Per Bag',
    'isTaxInclusive': true,
    'gstPercentage': 28,
    'offer': 'Festive',
    'offerPercentage': 0,
    'retailStockLimit': 10,
    'wholesaleStockLimit': 50,
    'productImages': [
      {'url': _png, 'key': 'products/a'},
      _png,
    ],
    'testReport': {'url': 'https://cdn/report.pdf', 'key': 'r1'},
    'brochureImage': null,
    'productVideo': {'url': 'https://cdn/v.mp4', 'name': 'demo.mp4'},
    'specificationFields': [
      {'name': 'Brand', 'value': 'Ambuja', 'options': ['Ambuja']},
      {'name': 'Grade', 'value': 'OPC 53, PPC', 'unit': ''},
      {'name': 'Bag Weight', 'value': 50, 'unit': 'kg'},
      {'name': 'Setting Time', 'value': '30 min'},
    ],
    'quoteSpecifications': {
      'Size': {
        'options': ['XL', 'L'],
        'value': 'XL, L',
        'rates': {
          'XL': {'price': 470},
        },
      },
    },
    'optionRates': {
      '_brandGradeCombinations': [
        {'brand': 'Ambuja', 'grade': 'OPC 53', 'price': 455, 'mrp': 505},
      ],
      '_quoteOptionRates': {
        'Size': {
          'XL': {'price': 480, 'mrp': 520},
        },
      },
      'Legacy::price': 99,
      'Size::XL': {'price': 480, 'mrp': 520},
    },
    'order': 0,
  },
  {
    '_id': 'p2',
    'productName': 'Ultratech PPC',
    'productCategory': 'Cement',
    'subCategory': 'PPC',
    'brand': 'UltraTech',
    'grade': 'PPC',
    'originalRate': 410,
    'specificationFields': [
      {'name': 'Brand', 'value': 'UltraTech'},
      {'name': 'Grade', 'value': 'PPC'},
    ],
    'quoteSpecifications': {
      'Delivery': {
        'options': ['Same day', 'Next day'],
      },
    },
  },
  {
    '_id': 'p3',
    'productName': 'TMT Bar 12mm',
    'productCategory': 'Steel',
    'subCategory': 'Fe 550D',
    'originalRate': 72000,
    'specificationFields': [],
    'quoteSpecifications': {},
  },
  {'_id': 'p4', 'productName': 'River Sand', 'productCategory': 'Aggregates', 'originalRate': 1200},
];

final _categories = <Json>[
  {
    '_id': 'c1',
    'name': 'Cement',
    'order': 0,
    'subcategories': [
      {'name': 'PPC', 'order': 1},
      {'name': 'OPC 43 Grade', 'order': 0},
    ],
  },
  {'_id': 'c2', 'name': 'Steel', 'order': 1, 'subcategories': []},
];

class _FakeWebsiteRepository extends WebsiteRepository {
  _FakeWebsiteRepository() : super(ApiClient());

  @override
  Future<List<WebsiteProduct>> products() async => _products.map(WebsiteProduct.new).toList();

  @override
  Future<List<ProductCategory>> productCategories() async => _categories.map(ProductCategory.new).toList();

  @override
  Future<WebsiteProduct> product(String id) async => WebsiteProduct(_products.firstWhere((p) => p['_id'] == id));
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

/// May update products but has no create right on the Add / Edit page.
const _updater = <String, dynamic>{
  '_id': 'u2',
  'fullName': 'Web Editor',
  'email': 'editor@rpcbuilders.com',
  'designation': 'Website',
  'role': {
    'name': 'Website Editor',
    'isActive': true,
    'permissions': [
      {
        'module': 'website-management',
        'submodules': [
          {
            'key': 'website-products',
            'actions': {'view': true, 'create': false, 'update': true, 'delete': false},
          },
        ],
      },
    ],
  },
};

Future<void> _pump(WidgetTester tester, Widget home, {Json user = _superAdmin}) async {
  tester.view.physicalSize = const Size(1080, 9000);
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
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

ProductFormValues _values({
  List<SpecRowValue>? specs,
  Map<String, List<String>> quoteSelections = const {},
  List<SpecRowValue> quotes = const [],
  Json quoteRates = const {},
  Json loaded = const {},
  List<String> deleted = const [],
  List<BrandGradeCombo> combos = const [],
  List<ProductImageSlot> images = const [],
  String code = '',
  String price = '450',
  String mrp = '',
  bool inclusive = true,
  num gst = 18,
}) => ProductFormValues(
  category: ' Cement ',
  subCategory: 'PPC',
  name: ' Ambuja Cement ',
  productCode: code,
  price: price,
  mrp: mrp,
  stockQuantity: '100',
  retailStockLimit: '',
  wholesaleStockLimit: '5',
  unit: 'Per Bag',
  isTaxInclusive: inclusive,
  gstPercentage: gst,
  videoDescription: '',
  description: '',
  offer: '',
  offerPercentage: '',
  customSpecs: specs ?? [SpecRowValue()],
  quoteSelections: quoteSelections,
  customQuotes: quotes,
  quoteRates: quoteRates,
  loadedOptionRates: loaded,
  deletedCombinations: deleted,
  savedCombos: combos,
  images: images,
  testReport: SingleMediaValue(null),
  brochure: SingleMediaValue(const LoadedMedia(url: 'https://cdn/b.jpg', name: 'brochure.jpg')),
  video: SingleMediaValue(null),
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('option parser (q5)', () {
    test('splits on , newline | / and de-duplicates', () {
      expect(formOptions('8 mm, 10 mm|12 mm/8 mm\n16 mm'), ['8 mm', '10 mm', '12 mm', '16 mm']);
      expect(formOptions([' A ', 'B, C', 'A']), ['A', 'B', 'C']);
      expect(formOptions(12), ['12']);
      expect(formOptions({'options': ['XL', 'L']}), ['XL', 'L']);
      expect(formOptions({'value': 'M, S'}), ['M', 'S']);
      expect(formOptions({'rates': {}}), isEmpty);
      expect(formOptions([{'label': 'Red'}, null]), ['Red']);
    });

    test('picker options flatten strings and keep current values', () {
      expect(pickerOptions(['A, B', 'C'], ['Z']), ['A', 'B', 'C', 'Z']);
    });
  });

  group('GST breakdown', () {
    test('tax inclusive splits the price', () {
      final t = ProductFormTax.compute(price: 450, gst: 18, inclusive: true);
      expect(t.baseRate, 381.36);
      expect(t.totalTax, 68.64);
      expect(t.cgstAmount, 34.32);
      expect(t.sgstAmount, 34.32);
      expect(t.finalPrice, 450);
      expect(t.cgstPercent, 9);
    });

    test('tax exclusive adds GST on top', () {
      final t = ProductFormTax.compute(price: 450, gst: 5, inclusive: false);
      expect(t.baseRate, 450);
      expect(t.totalTax, 22.5);
      expect(t.cgstAmount, 11.25);
      expect(t.sgstAmount, 11.25);
      expect(t.finalPrice, 472.5);
      expect(jsNum(t.cgstPercent), '2.5');
    });

    test('no price means no tax', () {
      final t = ProductFormTax.compute(price: 0, gst: 18, inclusive: true);
      expect(t.totalTax, 0);
      expect(t.baseRate, 0);
    });
  });

  group('category data', () {
    test('category options: master first, then product-only categories sorted', () {
      expect(productFormCategoryOptions(_categories, _products), ['Cement', 'Steel', 'Aggregates']);
    });

    test('sub categories: master by order, then the ones products use', () {
      final same = sameCategoryProducts(_products, 'cement');
      expect(same.length, 2);
      expect(
        productFormSubcategoryOptions(category: 'Cement', masterCategories: _categories, sameCategory: same),
        ['OPC 43 Grade', 'PPC', 'OPC 53 Grade'],
      );
      expect(
        productFormSubcategoryOptions(category: null, masterCategories: _categories, sameCategory: same),
        isEmpty,
      );
    });

    test('filter value options and default filter names come from the category', () {
      final same = sameCategoryProducts(_products, 'Cement');
      expect(filterValueOptions('Brand', same), ['Ambuja', 'UltraTech']);
      expect(filterValueOptions('Grade', same), ['OPC 53', 'PPC', 'OPC 53, PPC']);
      expect(filterValueOptions('Bag Weight', same), ['50']);
      expect(defaultFilterNames(_products, 'Cement'), ['Brand', 'Grade', 'Bag Weight']);
      expect(defaultFilterNames(_products, 'Steel'), isEmpty);
    });

    test('category quote fields merge every product of the category', () {
      final groups = categoryQuoteGroups(sameCategoryProducts(_products, 'Cement'));
      expect(groups.map((g) => g.name), ['Size', 'Delivery']);
      expect(groups.first.options, ['XL', 'L']);
      expect(groups.last.options, ['Same day', 'Next day']);
    });

    test('quote rate groups merge custom rows into category fields', () {
      final groups = quoteRateGroups(
        {
          'Size': ['XL'],
        },
        [
          SpecRowValue(key: 'size', value: ['M']),
          SpecRowValue(key: 'Colour', value: ['Red']),
          SpecRowValue(key: ' ', value: ['x']),
        ],
      );
      expect(groups.map((g) => g.name), ['Size', 'Colour']);
      expect(groups.first.options, ['XL', 'M']);
    });
  });

  group('loading a product (Je)', () {
    test('specs, quotes, rates and media', () {
      final l = ProductFormLoad.of(_products.first);
      expect(l.customSpecs.map((s) => s.key), ['Brand', 'Grade', 'Bag Weight']); // first three only
      expect(l.customSpecs[1].value, ['OPC 53', 'PPC']);
      expect(l.customSpecs[2].unit, 'kg');
      expect(l.customQuotes.single.key, 'Size');
      expect(l.customQuotes.single.value, ['XL', 'L']);
      // optionRates._quoteOptionRates wins over quoteSpecifications.rates.
      expect(l.quoteRates, {
        'Size': {
          'XL': {'price': 480, 'mrp': 520},
        },
      });
      expect(l.optionRates['Ambuja::OPC 53'], containsPair('price', 455));
      expect(l.optionRates['Ambuja + OPC 53'], containsPair('mrp', 505));
      expect(l.combos.single.brand, 'Ambuja');
      expect(l.images.map((m) => m.name), ['Ambuja Cement Super_1.png', 'Ambuja Cement Super_2.png']);
      expect(l.images.first.key, 'products/a');
      expect(l.testReport!.name, 'test-report.pdf');
      expect(l.brochure, isNull);
      expect(l.video!.name, 'demo.mp4');
      expect(l.gstPercentage, 28);
      expect(l.offerPercentage, 0);
      expect(l.stock, 120);
      expect(l.mrp, 500);
    });

    test('a product without filters still gets one empty row', () {
      final l = ProductFormLoad.of(_products[3]);
      expect(l.customSpecs.length, 1);
      expect(l.customSpecs.single.key, '');
      expect(l.customQuotes.length, 1);
      expect(l.stock, 100000); // web default when stock is missing
    });

    test('product type is lower-cased, primary when unset', () {
      expect(ProductFormLoad.of(_products.first).productType, 'primary');
      expect(ProductFormLoad.of({..._products.first, 'productType': 'Secondary'}).productType, 'secondary');
      expect(ProductFormLoad.of({..._products.first, 'productType': ''}).productType, 'primary');
    });
  });

  group('submit body', () {
    test('fields, specification fields and media flags', () {
      final f = buildProductFormFields(
        _values(
          specs: [
            SpecRowValue(key: 'Brand', value: ['Ambuja']),
            SpecRowValue(key: 'Bag Weight', value: ['50'], unit: 'kg'),
          ],
          images: [
            ProductImageSlot.existing(const LoadedMedia(url: 'https://cdn/a.jpg', name: 'x_1.png', key: 'k1')),
          ],
        ),
      );
      expect(f.keys.first, 'productType'); // appended first, like the web
      expect(f['productType'], 'primary');
      expect(f['productCategory'], 'Cement');
      expect(f['productName'], 'Ambuja Cement');
      expect(f['brand'], 'Ambuja');
      expect(f['grade'], ''); // no Grade filter → the web sends an empty grade
      expect(f.containsKey('productCode'), isFalse);
      expect(f['price'], '450');
      expect(f['originalRate'], '450');
      expect(f['mrp'], '450'); // blank MRP falls back to the price
      expect(f['isTaxInclusive'], 'true');
      expect(f['gstPercentage'], '18');
      expect(f['cgstPercentage'], '9');
      expect(f['taxAmount'], '68.64');
      expect(f['baseRateExclTax'], '381.36');
      expect(f['stock'], '100');
      expect(f['retailStockLimit'], '0');
      expect(f['wholesaleStockLimit'], '5');
      expect(f.containsKey('description'), isFalse);
      expect(f['offer'], '');
      expect(f.containsKey('offerPercentage'), isFalse);
      expect(jsonDecode(f['specificationFields']!), [
        {
          'name': 'Brand',
          'value': 'Ambuja',
          'type': 'text',
          'unit': null,
          'isCalculatable': false,
          'options': ['Ambuja'],
        },
        {
          'name': 'Bag Weight',
          'value': 50,
          'type': 'number',
          'unit': 'kg',
          'isCalculatable': true,
          'options': ['50'],
        },
      ]);
      expect(jsonDecode(f['existingProductImages']!), [
        {'url': 'https://cdn/a.jpg', 'name': 'x_1.png', 'key': 'k1'},
      ]);
      expect(jsonDecode(f['productImagesOrder']!), [
        {'type': 'existing', 'url': 'https://cdn/a.jpg', 'name': 'x_1.png', 'key': 'k1'},
      ]);
      expect(f['deleteTestReport'], 'true');
      expect(jsonDecode(f['existingBrochureImage']!), {'url': 'https://cdn/b.jpg', 'name': 'brochure.jpg'});
      expect(f['deleteProductVideo'], 'true');
      expect(f['quoteSpecifications'], '{}');
      expect(f['quoteOptionRates'], '{}');
      expect(f['optionRates'], '{}');
    });

    test('quote specifications carry the per-option rates and optionRates mirrors them', () {
      final rates = <String, dynamic>{
        'Size': {
          'XL': {'price': 480, 'mrp': 520},
          'L': {'mrp': 300},
        },
      };
      final f = buildProductFormFields(
        _values(
          quoteSelections: {
            'Size': ['XL', 'L'],
            'Delivery': [],
          },
          quotes: [
            SpecRowValue(key: 'Window', value: ['AM', 'PM']),
          ],
          quoteRates: rates,
          price: '450.0',
          mrp: '500',
          code: 'rpc-1',
        ),
      );
      expect(f['productCode'], 'rpc-1');
      expect(f['price'], '450');
      expect(f['mrp'], '500');
      expect(jsonDecode(f['quoteSpecifications']!), {
        'Size': {
          'options': ['XL', 'L'],
          'value': 'XL, L',
          'rates': rates['Size'],
        },
        'Window': {
          'options': ['AM', 'PM'],
          'value': 'AM, PM',
          'rates': {},
        },
      });
      final optionRates = jsonDecode(f['optionRates']!) as Map;
      expect(optionRates['_quoteOptionRates'], rates);
      expect(optionRates['Size::XL'], {'price': 480, 'mrp': 520});
      expect(optionRates['XL::price'], 480);
      expect(optionRates.containsKey('Size::L'), isFalse); // no base rate → not mirrored
    });

    test('brand / grade combinations keep their saved prices; deleted ones are dropped', () {
      final l = ProductFormLoad.of(_products.first);
      final f = buildProductFormFields(
        _values(
          specs: [for (final s in l.customSpecs) s],
          loaded: l.optionRates,
          deleted: const ['UltraTech::PPC'],
          combos: l.combos,
          quoteRates: l.quoteRates,
        ),
      );
      final r = jsonDecode(f['optionRates']!) as Map;
      expect(r['Ambuja::OPC 53'], containsPair('price', 455));
      expect(r['Ambuja + OPC 53'], 455);
      expect(r['ambuja::opc 53'], containsPair('mrp', 505));
      expect(r['Ambuja::OPC 53::mrp'], 505);
      expect((r['_brandGradeCombinations'] as List).length, 1); // Ambuja × PPC has no price
      expect(r['_deletedCombinations'], ['UltraTech::PPC']);
      expect(r['Legacy::price'], 99); // plain numeric rates survive
      expect(r['Size::XL'], {'price': 480, 'mrp': 520});
      expect(f['brand'], 'Ambuja');
      expect(f['grade'], 'OPC 53'); // first value of the Grade filter
    });

    test('combinations follow the web: brands × grades, else Standard Brand / Grade', () {
      final combos = brandGradeCombos(
        customSpecs: [
          SpecRowValue(key: 'Brand', value: ['A', 'B']),
        ],
        quoteSelections: const {},
        customQuotes: const [],
        saved: const [],
        deleted: const ['b::standard grade'],
      );
      expect(combos.map((c) => c.key), ['A::Standard Grade']);
    });

    test('new images keep their place in productImagesOrder', () {
      final values = _values(
        images: [
          ProductImageSlot.existing(const LoadedMedia(url: 'u1', name: 'p_1.png')),
          ProductImageSlot.existing(const LoadedMedia(url: 'u2', name: 'p_2.png')),
        ],
      );
      final order = jsonDecode(buildProductFormFields(values)['productImagesOrder']!) as List;
      expect(order.map((e) => e['url']), ['u1', 'u2']);
      expect(buildProductFormFiles(values), isEmpty);
    });
  });

  group('screen', () {
    testWidgets('new product: save stays disabled until a category is chosen, which pre-fills filters', (
      tester,
    ) async {
      await _pump(tester, const ProductFormScreen());

      expect(find.text('New Product'), findsOneWidget);
      expect(
        find.text('Select or add product category and enter product details with GST & specifications.'),
        findsOneWidget,
      );
      expect(find.text('Save Product'), findsOneWidget);
      final save = tester.widget<FilledButton>(find.ancestor(of: find.text('Save Product'), matching: find.byWidgetPredicate((w) => w is FilledButton)));
      expect(save.onPressed, isNull);
      expect(find.text('Select a category above to load its specific quote specification fields.'), findsOneWidget);
      expect(find.text('Total GST Amount:'), findsOneWidget);
      expect(find.text('Upload Video (Max 100MB)'), findsOneWidget);

      await tester.tap(find.text('Select category'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cement').last);
      await tester.pumpAndSettle();

      expect(find.text('Brand'), findsOneWidget);
      expect(find.text('Grade'), findsOneWidget);
      expect(find.text('Bag Weight'), findsOneWidget);
      expect(find.text('Cement Quote'), findsOneWidget);
      expect(find.text('Size'), findsOneWidget);
      expect(find.text('Delivery'), findsOneWidget);
      final enabled = tester.widget<FilledButton>(find.ancestor(of: find.text('Save Product'), matching: find.byWidgetPredicate((w) => w is FilledButton)));
      expect(enabled.onPressed, isNotNull);

      // Required filter values block the save like the web's form rules.
      await tester.tap(find.text('Save Product'));
      await tester.pumpAndSettle();
      expect(find.text('Select option'), findsNWidgets(3));
      expect(find.text('Please enter a product name'), findsOneWidget);
      expect(find.text('Enter price or rate'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit: loads the product and can switch to creating a new one', (tester) async {
      await _pump(tester, const ProductFormScreen(productId: 'p1'));

      expect(find.text('Edit Product'), findsOneWidget);
      expect(find.text('Editing: Ambuja Cement Super'), findsOneWidget);
      expect(find.text('Updating product "Ambuja Cement Super".'), findsOneWidget);
      expect(find.text('Update Product'), findsOneWidget);
      expect(find.text('Ambuja Cement Super'), findsOneWidget); // name field
      expect(find.text('RPC-CEM-01'), findsOneWidget);
      expect(find.text('★ HERO'), findsOneWidget);
      expect(find.text('Child 1'), findsOneWidget);
      expect(find.text('test-report.pdf'), findsOneWidget);
      expect(find.text('Quote Specification Rates (Base Rate & MRP)'), findsOneWidget);
      expect(find.text('Configured'), findsOneWidget); // XL has rates
      expect(find.text('Total GST Amount:'), findsOneWidget);
      expect(find.text('₹98.44'), findsOneWidget); // 450 incl. 28% GST

      await tester.tap(find.text('Switch to Create New'));
      await tester.pumpAndSettle();
      expect(find.text('New Product'), findsOneWidget);
      expect(find.text('Save Product'), findsOneWidget);
      expect(find.text('Form cleared for creating a new product.'), findsOneWidget);
      expect(find.text('Ambuja Cement Super'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the form needs the create right of the Add / Edit page', (tester) async {
      await _pump(tester, const ProductFormScreen(productId: 'p1'), user: _updater);
      expect(find.text('Access Denied'), findsOneWidget);
      expect(find.text('Update Product'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
