import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_web_fields.dart';
import 'package:rpc_builders_supply/features/staff/crm/customer_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/customers_list_logic.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

// The live web Add Customer page (q$, AddCustomer.jsx): Customer Category /
// Type, Company Name (companyRef), the Live Marketing block, Product
// Category Type, Additional Contacts, the phone checks and the POST body.

class _FakeRecords extends CrmRecordsRepository {
  _FakeRecords() : super(ApiClient());

  Json? created;

  @override
  Future<List<CustomerRecord>> customers() async => [
    CustomerRecord({'_id': 'x1', 'customerId': 'CUST-0001', 'name': 'Old', 'mobile': '+91 98765 43210'}),
  ];

  @override
  Future<String> nextCustomerId() async => 'CUST-0042';

  @override
  Future<List<AgentRecord>> agents() async => [
    AgentRecord({'_id': 'a1', 'agentId': 'AGT-001', 'agentName': 'Ravi', 'status': 'active'}),
  ];

  @override
  Future<List<Json>> productCategories() async => [
    {
      'name': 'Cement',
      'subcategories': ['OPC'],
    },
  ];

  @override
  Future<List<ProductOption>> products() async => [
    ProductOption({'productName': 'OPC 53', 'productCategory': 'Cement'}),
    ProductOption({'productName': 'Wall Putty', 'productCategory': 'Cement', 'productType': 'secondary'}),
  ];

  // The web refuses a number only when the reply is `blocked`.
  @override
  Future<Json> checkCustomerPhone(String phone, {String? excludeId}) async => {'exists': true, 'blocked': false};

  // Duplicates allowed, so the list check (CUST-0001 has this number) is off.
  @override
  Future<Json> crmSettingsResponse() async => {
    'data': {'allowDuplicateCustomers': true},
  };

  @override
  Future<CustomerRecord> createCustomer(Json body) async {
    created = body;
    return CustomerRecord({'_id': 'new1', ...body});
  }
}

class _FakeCore extends CrmCoreRepository {
  _FakeCore() : super(ApiClient());

  @override
  Future<List<Json>> companyOptions() async => [
    {'_id': 'c1', 'name': 'Acme Infra', 'companyId': 'COM-001'},
    {'_id': 'c2', 'name': ''},
  ];
}

class _FakePageApi extends CustomerPageApi {
  _FakePageApi() : super(ApiClient());

  @override
  Future<List<String>?> leadSources() async => null;

  @override
  Future<List<Json>> users() async => [];

  @override
  Future<List<Json>> vendors() async => [];

  @override
  Future<Json> resolveLocationUrl(String url) async => {};

  @override
  Future<List<String>> stages() async => ['Foundation', 'Finishing'];

  @override
  Future<List<String>> referralPersons() async => ['Kabilan'];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pick(WidgetTester tester, String field, String option) async {
  await tester.tap(find.text(field).last);
  await tester.pumpAndSettle();
  // The menu shows about seven rows; scroll the option into view first.
  final item = find.text(option, skipOffstage: false).last;
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('body keys of the live form', () {
    test('Live Marketing keys are always sent; blank (rating 0) for other sources', () {
      Json body(String source) => customerFormWebFields(
        category: 'Individual',
        type: 'Mesthri',
        source: source,
        stage: 'Stage 2',
        sitePhoto: 'https://s3/site.jpg',
        companyRef: null,
        companies: const [],
        productType: null,
        additionalContacts: const [],
      );
      final live = body('live_marketing');
      expect(live['sitePhoto'], 'https://s3/site.jpg');
      expect(live['constructionStage'], 'Stage 2');
      expect(live['liveMarketingRating'], 4);
      final web = body('website');
      expect(web['sitePhoto'], '');
      expect(web['constructionStage'], '');
      expect(web['liveMarketingRating'], 0);
      expect(body('agent')['liveMarketingRating'], 0);
      expect(web['customerCategory'], 'Individual');
      expect(web['customerType'], 'Mesthri');
      expect(web['companyRef'], isNull);
      expect(web['company'], '');
      expect(web['productCategoryType'], '');
      expect(web['additionalContacts'], isEmpty);
    });

    test('company is the picked company\'s name, or the attached one\'s', () {
      final companies = <Json>[
        {'_id': 'c1', 'name': 'Acme Infra'},
      ];
      expect(customerCompanyName('c1', companies, null), 'Acme Infra');
      expect(customerCompanyName('c9', companies, {'_id': 'c9', 'name': 'Linked Co'}), 'Linked Co');
      expect(customerCompanyName('c9', companies, {'_id': 'c8', 'name': 'Linked Co'}), '');
      expect(customerCompanyName(null, companies, null), '');
      final b = customerFormWebFields(
        category: 'Company',
        type: null,
        source: 'website',
        stage: null,
        sitePhoto: '',
        companyRef: 'c1',
        companies: companies,
        productType: 'Secondary',
        additionalContacts: const [],
      );
      expect(b['companyRef'], 'c1');
      expect(b['company'], 'Acme Infra');
      expect(b['companyName'], 'Acme Infra');
      expect(b['customerType'], '');
      expect(b['productCategoryType'], 'secondary');

      final ind = customerFormWebFields(
        category: 'Individual',
        type: 'Mesthri',
        source: 'website',
        stage: null,
        sitePhoto: '',
        companyRef: null,
        companies: companies,
        companyText: 'Kovai Builders ',
        productType: null,
        additionalContacts: const [],
      );
      expect(ind['company'], 'Kovai Builders');
      expect(ind['companyName'], 'Kovai Builders');
      expect(ind['companyRef'], isNull);
    });

    test('Current Usage Products & Sample Products normalize, cascade and serialize payloads', () {
      final catalog = crmNormalizeCatalogProducts([
        {'_id': 'p1', 'productName': 'OPC 53', 'productCategory': 'Cement', 'subCategory': 'OPC'},
        {
          '_id': 'p2',
          'productName': 'Tile Glue',
          'productCategory': 'Adhesive',
          'subCategory': 'Tile',
          'productType': 'secondary',
        },
      ]);
      final cascade = crmProductCascade(catalog, category: 'Cement', subCategory: 'OPC');
      expect(cascade.items.map((p) => p.productName), ['OPC 53']);

      final usage = [
        CrmProductEntry(productCategory: 'Cement', productSubCategory: 'OPC', productId: 'p1', productName: 'OPC 53'),
      ];
      expect(crmCurrentUsagePayload(usage), [
        {'productCategory': 'Cement', 'productSubCategory': 'OPC', 'product': 'p1', 'productName': 'OPC 53'},
      ]);

      final samples = [
        CrmProductEntry(
          productCategory: 'Adhesive',
          productSubCategory: 'Tile',
          productId: 'p2',
          productName: 'Tile Glue',
          quantity: '5',
          sampleStatus: 'Given',
        ),
        CrmProductEntry(productId: 'p1', productName: 'Zero', quantity: '0'),
      ];
      expect(crmSampleProductsPayload(samples), [
        {
          'productCategory': 'Adhesive',
          'productSubCategory': 'Tile',
          'product': 'p2',
          'productName': 'Tile Glue',
          'quantity': 5,
          'sampleStatus': 'Given',
        },
      ]);
    });

    test('additional contacts keep named rows with a 10-digit phone (N6e)', () {
      final rows = [
        CrmContactRow(name: ' Kumar ', phone: '98765 43210'),
        CrmContactRow(name: 'No phone', phone: '123'),
        CrmContactRow(phone: '9876543211'),
      ];
      expect(crmAdditionalContactsPayload(rows), [
        {'contactName': 'Kumar', 'phoneNumber': '9876543210'},
      ]);
      for (final r in rows) {
        r.dispose();
      }
    });

    test('Customer Type follows the category; edit keeps only a matching type', () {
      expect(crmCustomerTypesFor(null), isEmpty);
      expect(crmCustomerTypesFor('Individual'), ['Mesthri', 'Engineer', 'Contractors', 'End user']);
      expect(crmCustomerTypesFor('Company'), ['Manufacturers', 'Traders', 'Transport', 'Builders']);
      expect(crmMatchCustomerType('Company', 'builders'), 'Builders');
      expect(crmMatchCustomerType('Company', 'Retail Buyer'), isNull);
    });
  });

  group('checks', () {
    test('check-phone refuses only a blocked number, with its message', () {
      expect(customerPhoneBlocked({'exists': true}), isNull);
      expect(customerPhoneBlocked({'blocked': true}), 'Phone number already exists');
      expect(customerPhoneBlocked({'blocked': true, 'message': 'Taken by CUST-7'}), 'Taken by CUST-7');
    });

    test('allowDuplicateCustomers is read from data, then the root', () {
      expect(customerDuplicatesAllowed({}), isFalse);
      expect(
        customerDuplicatesAllowed({
          'data': {'allowDuplicateCustomers': true},
        }),
        isTrue,
      );
      expect(customerDuplicatesAllowed({'allowDuplicateCustomers': true}), isTrue);
      expect(
        customerDuplicatesAllowed({
          'data': {'allowDuplicateCustomers': false},
          'allowDuplicateCustomers': true,
        }),
        isFalse,
      );
    });

    test('email needs a top-level domain of two or more letters', () {
      expect(customerEmailRe.hasMatch('suresh@sk.com'), isTrue);
      expect(customerEmailRe.hasMatch('a@b.c'), isFalse);
      expect(customerEmailRe.hasMatch('a@b.12'), isFalse);
      expect(customerEmailRe.hasMatch('no-at.com'), isFalse);
    });

    test('product names follow the Product Category Type (missing = primary)', () {
      final products = <Json>[
        {'productName': 'OPC 53', 'productCategory': 'Cement'},
        {'productName': 'Wall Putty', 'productCategory': 'Cement', 'productType': 'Secondary'},
      ];
      expect(customerProductOptions(products, 'Cement', const []), ['OPC 53', 'Wall Putty']);
      expect(customerProductOptions(products, 'Cement', const [], type: 'primary'), ['OPC 53']);
      expect(customerProductOptions(products, null, const [], type: 'secondary'), ['Wall Putty']);
    });

    test('standard channels add Live Marketing and use the web labels', () {
      expect(crmStandardSources(null), contains('live_marketing'));
      expect(crmStandardSources(['website', 'agent']), ['website', 'live_marketing']);
      expect(crmSourceLabel('whatsapp'), 'WhatsApp');
      expect(crmSourceLabel('live_marketing'), 'Live Marketing');
    });
  });

  testWidgets('Add Customer shows the live fields and posts the new keys', (tester) async {
    tester.view.physicalSize = const Size(1080, 16000);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final repo = _FakeRecords();
    final auth = _FakeAuth();
    await auth.debugSignInForTest({
      '_id': 'u1',
      'fullName': 'Super Admin',
      'email': 'superadmin@rpcbuilders.com',
      'roleName': 'SuperAdmin',
    });
    final router = GoRouter(
      initialLocation: '/customers/new',
      routes: [
        GoRoute(
          path: '/customers',
          builder: (_, _) => const Scaffold(body: Text('Customers list')),
          routes: [GoRoute(path: 'new', builder: (_, _) => const CustomerFormScreen())],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider(create: (_) => ThemeController()),
          Provider<ApiClient>(create: (_) => ApiClient()),
          Provider<CrmRecordsRepository>.value(value: repo),
          Provider<CrmCoreRepository>.value(value: _FakeCore()),
          Provider<CustomerPageApi>.value(value: _FakePageApi()),
        ],
        child: MaterialApp.router(theme: AppTheme.panel(dark: false), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Customer Date'), findsOneWidget);
    expect(find.text('Customer Category *'), findsOneWidget);
    expect(find.text('Select category first'), findsOneWidget);
    expect(find.text('Customer Source *'), findsOneWidget);
    expect(find.text('Periodic Purchase Time *'), findsOneWidget);
    expect(find.text('Customer Purchase Type *'), findsOneWidget);
    expect(find.text('Mobile Number *'), findsOneWidget);
    expect(find.text('Company Name'), findsNothing);
    expect(find.text('Customer Company Name'), findsNothing);
    expect(find.text('Product Category Type'), findsOneWidget);
    expect(find.text('Product Category'), findsOneWidget);
    expect(find.text('Product Subcategory'), findsOneWidget);
    expect(find.text('Product Name'), findsOneWidget);
    expect(find.text('Detailed Requirements / Notes'), findsOneWidget);
    expect(find.text('Add Contact'), findsOneWidget);
    expect(find.text('Project Status'), findsNothing);
    expect(find.text('Date of Birth'), findsNothing);
    expect(find.text('Address *'), findsNothing);
    expect(find.text('Email'), findsNothing);
    expect(find.text('Password'), findsNothing);
    expect(find.text('Estimated Quantity'), findsNothing);
    expect(find.text('Remarks / Special Instructions'), findsNothing);

    await tester.tap(find.text('Save Customer'));
    await tester.pumpAndSettle();
    expect(find.text('Please select customer category'), findsOneWidget);
    expect(find.text('Please select customer type'), findsOneWidget);
    expect(find.text('Please select periodic purchase time'), findsOneWidget);
    expect(find.text('Please select customer purchase type'), findsOneWidget);
    expect(find.text('Address is required'), findsNothing);
    expect(repo.created, isNull);

    // Individual category reveals optional free-text Company Name.
    await _pick(tester, 'Select customer category', 'Individual');
    expect(find.widgetWithText(TextFormField, 'Company Name'), findsOneWidget);

    // Source groups; Live Marketing shows Project Status, Ratings, Site Photo, Usage/Sample sections.
    await tester.tap(find.text('Website'));
    await tester.pumpAndSettle();
    // The menu opens scrolled to the chosen option, so the top rows may be off screen.
    expect(find.text('Standard Channels', skipOffstage: false), findsOneWidget);
    expect(find.text('Registered Agents (1)', skipOffstage: false), findsOneWidget);
    expect(find.text('[AGT-001]', skipOffstage: false), findsOneWidget);
    expect(find.text('WhatsApp', skipOffstage: false), findsOneWidget);
    await tester.tap(find.text('Live Marketing').last);
    await tester.pumpAndSettle();
    expect(find.text('Standard Channels'), findsNothing);
    expect(find.text('Project Status'), findsOneWidget);
    expect(find.text('Customer Rating *'), findsOneWidget);
    expect(find.text('Building Rating *'), findsOneWidget);
    expect(find.text('Current Usage Products'), findsOneWidget);
    expect(find.text('Sample Products'), findsOneWidget);
    await _pick(tester, 'Select project status', 'Ongoing');
    expect(find.text('Construction Stage *'), findsOneWidget);
    await tester.tap(find.text('Live Marketing').first);
    await tester.pumpAndSettle();
    final webOpt = find.text('Website', skipOffstage: false).last;
    await tester.ensureVisible(webOpt);
    await tester.pumpAndSettle();
    await tester.tap(webOpt);
    await tester.pumpAndSettle();
    expect(find.text('Project Status'), findsNothing);
    expect(find.text('Construction Stage *'), findsNothing);

    await _pick(tester, 'Select periodic purchase time', 'Weekly');
    await _pick(tester, 'Select purchase type', 'Bulk');

    await _pick(tester, 'Individual', 'Company');
    await _pick(tester, 'Select customer type', 'Builders');
    await tester.tap(find.text('Save Customer'));
    await tester.pumpAndSettle();
    expect(find.text('Please select a company name'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextFormField, 'Company Name *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acme Infra (COM-001)'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Customer Name *'), '  Suresh Kumar ');
    await tester.enterText(find.widgetWithText(TextFormField, 'Mobile Number *'), '9876543210');
    await tester.enterText(find.widgetWithText(TextFormField, 'Pincode *'), '638001');
    await _pick(tester, 'Select district', 'Erode');
    await _pick(tester, 'Select primary / secondary', 'Secondary');
    await tester.tap(find.text('Add Contact'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Contact Name *'), 'Site Engineer');
    await tester.enterText(find.widgetWithText(TextFormField, 'Phone Number *'), '9123456780');
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Save Customer'));
    await tester.pumpAndSettle();

    final body = repo.created;
    expect(body, isNotNull);
    expect(body!['name'], 'Suresh Kumar');
    expect(body['customerCategory'], 'Company');
    expect(body['customerType'], 'Builders');
    expect(body['companyRef'], 'c1');
    expect(body['company'], 'Acme Infra');
    expect(body['companyName'], 'Acme Infra');
    expect(body['source'], 'website');
    expect(body['periodicPurchaseTime'], 'weekly');
    expect(body['customerPurchaseType'], 'bulk');
    expect(body['sitePhoto'], '');
    expect(body['constructionStage'], '');
    expect(body['liveMarketingRating'], 0);
    expect(body['productCategoryType'], 'secondary');
    expect(body['additionalContacts'], [
      {'contactName': 'Site Engineer', 'phoneNumber': '9123456780'},
    ]);
    expect(body['district'], 'Erode');
    expect(body['images'], isEmpty);
    expect(find.text('Customers list'), findsOneWidget);
  });
}
