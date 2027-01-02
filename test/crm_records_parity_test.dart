import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/crm/agents_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/company_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/contacts_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/customer_calendar.dart';
import 'package:rpc_builders_supply/features/staff/crm/customer_detail_logic.dart';
import 'package:rpc_builders_supply/features/staff/crm/customer_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/customers_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/matched_vendors.dart';
import 'package:rpc_builders_supply/features/staff/crm/order_quotation_sheet.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

final _now = DateTime.now();
String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
final _created = _now.subtract(const Duration(days: 2)).toUtc().toIso8601String();

final _customers = <Json>[
  {
    '_id': 'c1',
    'customerId': 'CUST-0001',
    'name': 'Ramesh Kumar',
    'mobile': '9876543210',
    'district': 'Coimbatore',
    'address': '12 Main Road',
    'pincode': '641001',
    'childId': 'CHD-2027-1004',
    'linkedCompany': {'_id': 'co1', 'companyId': 'PNT-2026-1001', 'name': 'kubendran traders'},
    'periodicPurchaseTime': 'weekly',
    'customerPurchaseType': 'bulk',
    'projectStatus': 'ongoing',
    'constructionStage': 'Foundation',
    'customerRating': 4,
    'buildingRating': 5,
    'isActive': true,
    'totalAmount': 1000,
    'paidAmount': 1000,
    'followUpDate': '${_ymd(_now)}T00:00:00.000Z',
    'createdAt': _created,
  },
  {
    '_id': 'c2',
    'customerId': 'CUST-0002',
    'name': 'Birthday Customer',
    'mobile': '9123456780',
    'isActive': true,
    'dob': '1990-${_now.month.toString().padLeft(2, '0')}-${_now.day.toString().padLeft(2, '0')}',
    'createdAt': _created,
  },
];

final _vendors = <Json>[
  {'_id': 'v1', 'companyName': 'Kovai Cements', 'district': 'Coimbatore', 'phone': '9000000001', 'category': 'Cement'},
  {'_id': 'v2', 'companyName': 'Chennai Steels', 'district': 'Chennai', 'phone': '9000000002', 'category': 'Steel'},
];

class _FakeRepo extends CrmRecordsRepository {
  _FakeRepo() : super(ApiClient());

  final vendorQueries = <Json>[];
  Json? createdRfq;
  final accepted = <String>[];
  final attached = <String>[];
  String? activityCategory;

  @override
  Future<List<CustomerRecord>> customers() async => _customers.map(CustomerRecord.new).toList();

  @override
  Future<CustomerRecord> customer(String id) async => CustomerRecord(_customers.firstWhere((e) => e['_id'] == id));

  @override
  Future<List<OrderRecord>> orders() async => [];

  @override
  Future<List<AgentRecord>> agents() async => [
    AgentRecord({
      '_id': 'a1',
      'agentId': 'AGT-0001',
      'agentName': 'Suresh Agent',
      'agentType': 'Broker',
      'agentNumber': '9000000001',
      'status': 'Active',
      'isActive': true,
      'leadCount': 3,
      'customerCount': 1,
    }),
  ];

  @override
  Future<List<Json>> agentTypes() async => [
    {'_id': 't1', 'name': 'Broker'},
  ];

  @override
  Future<Json> crmSettings() async => {};

  @override
  Future<List<StaffOption>> staffOptions() async => [];

  @override
  Future<List<Json>> leads() async => [
    {'_id': 'l1', 'customerName': 'Lead Sathish', 'followUpDate': _ymd(_now)},
  ];

  @override
  Future<List<ProductOption>> products() async => [
    ProductOption({
      '_id': 'p1',
      'productName': 'OPC 53',
      'productCategory': 'Cement',
      'subCategory': 'OPC',
      'productType': 'primary',
    }),
    ProductOption({
      '_id': 'p2',
      'productName': 'FixIt Adhesive',
      'productCategory': 'Adhesive',
      'subCategory': 'Tile Bond',
      'productType': 'secondary',
    }),
  ];

  @override
  Future<List<Json>> productCategories() async => [
    {'name': 'Cement'},
    {'name': 'Steel'},
  ];

  @override
  Future<List<Json>> matchVendors(Json query) async {
    vendorQueries.add(query);
    return _vendors;
  }

  @override
  Future<Json> createRfq(Json body) async {
    createdRfq = body;
    return {
      'rfq': {'rfqNumber': 'RFQ-0100'},
    };
  }

  @override
  Future<CompanyRecord> company(String id) async => CompanyRecord({
    '_id': 'co1',
    'companyId': 'COMP-0001',
    'name': 'Apex Builders Ltd',
    'city': 'Chennai',
    'status': 'Active',
    'activityLogs': const [],
  });

  @override
  Future<List<Json>> companyCustomers(String id) async => [
    {'_id': 'c1', 'customerId': 'CUST-0001', 'name': 'Ramesh Kumar', 'isActive': true},
    {'_id': 'c3', 'customerId': 'CUST-0003', 'name': 'Legacy Buyer', 'isActive': true, 'isLegacyCompanyMatch': true},
  ];

  @override
  Future<void> attachCustomer(String id, String customerId) async => attached.add(customerId);

  @override
  Future<List<RfqRecord>> companyRfqs(String id) async => [
    RfqRecord({
      '_id': 'q1',
      'rfqNumber': 'RFQ-0001',
      'customerName': 'Apex Builders Ltd',
      'linkedCustomerName': 'Ramesh Kumar',
      'linkedCustomerDbId': 'c1',
      'status': 'Pending',
      'items': const [
        {'name': 'OPC Cement', 'quantity': 10, 'price': 400},
      ],
      'createdAt': _created,
    }),
  ];

  @override
  Future<Json> acceptRfq(String id, Json body) async {
    accepted.add(id);
    return {};
  }

  @override
  Future<void> addCompanyActivity(String id, String action, String description, {String category = 'note'}) async =>
      activityCategory = category;

  @override
  Future<Json> contactStats({String? search, String? district, String? category}) async => {
    'leadCount': 1,
    'customerCount': 0,
    'companyContactCount': 0,
    'staffCount': 0,
    'additionalCount': 1,
  };

  @override
  Future<PagedRows<ContactRow>> contacts(
    String tab, {
    int page = 1,
    int limit = 25,
    String? search,
    String? district,
    String? category,
  }) async => PagedRows(
    [
      ContactRow({
        '_id': 'r-$tab',
        'source': tab,
        'name': tab == 'additional' ? 'Extra Contact' : 'Sathish Constructions',
        'phone': '9876543210',
        'createdAt': '2026-11-14T10:00:00.000Z',
        if (tab == 'additional') 'createdByName': 'Priya Sales',
      }),
    ],
    total: 1,
    page: 1,
    totalPages: 1,
  );

  @override
  Future<List<Json>> contactCategories() async => [];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<_FakeRepo> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1080, 5600);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

  final repo = _FakeRepo();
  final auth = _FakeAuth();
  await auth.debugSignInForTest({
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'roleName': 'SuperAdmin',
  });
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider(create: (_) => ThemeController()),
        Provider<ApiClient>(create: (_) => ApiClient()),
        Provider<CrmRecordsRepository>.value(value: repo),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: screen),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  return repo;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('matched vendors helpers', () {
    test('district normalisation and location / requirement matching', () {
      expect(normalizeDistrict('Trichy Road'), 'Tiruchirappalli');
      expect(normalizeDistrict('Madras'), 'Chennai');
      expect(vendorServesLocation('Coimbatore', _vendors[0]), isTrue);
      expect(vendorServesLocation('Coimbatore', _vendors[1]), isFalse);
      expect(vendorServesLocation('', {'pincode': '641001'}, '641001'), isTrue);
      expect(vendorMatchesRequirement({'productCategory': 'Steel'}, _vendors[1]), isTrue);
      expect(vendorMatchesRequirement({'productCategory': 'Steel'}, _vendors[0]), isFalse);
      expect(vendorMatchesRequirement(const {}, _vendors[0]), isFalse);
    });

    test('entity params and default matches per host', () {
      final customer = {
        '_id': 'c1',
        'customerId': 'CUST-0001',
        'name': 'Ramesh',
        'mobile': '9876543210',
        'district': 'Coimbatore',
      };
      expect(vendorEntityParams(VendorMatchHost.customer, customer), {
        'entityType': 'customer',
        'entityId': 'c1',
        'entityCode': 'CUST-0001',
        'entityPhone': '9876543210',
        'entityName': 'Ramesh',
      });
      final matched = defaultMatchedVendors(VendorMatchHost.customer, customer, _vendors);
      expect(matched.map((v) => v['_id']), ['v1']);

      final company = {'_id': 'co1', 'companyId': 'COMP-1', 'name': 'Apex', 'city': 'Chennai'};
      expect(vendorEntityParams(VendorMatchHost.company, company)['entityCode'], 'COMP-1');
      expect(defaultMatchedVendors(VendorMatchHost.company, company, _vendors).map((v) => v['_id']), ['v2']);
    });
  });

  testWidgets('matched vendors view: filters, entity params, show all and pincode', (tester) async {
    final queries = <Json>[];
    await _pump(
      tester,
      Scaffold(
        body: MatchedVendorsView(
          host: VendorMatchHost.customer,
          entity: const {
            '_id': 'c1',
            'customerId': 'CUST-0001',
            'name': 'Ramesh Kumar',
            'mobile': '9876543210',
            'district': 'Coimbatore',
          },
          onSetDistrict: () {},
          load: (q) async {
            queries.add(q);
            return _vendors;
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(queries, isNotEmpty);
    expect(queries.first['entityType'], 'customer');
    expect(queries.first['entityId'], 'c1');
    expect(queries.first['entityCode'], 'CUST-0001');
    expect(find.text('Category / Subcategory / Product'), findsWidgets);
    expect(find.text('Search vendor / stock point...'), findsOneWidget);
    // The district is known, so the web hides "Set Customer District".
    expect(find.text('Set Customer District'), findsNothing);
    expect(find.text('Clear filters'), findsOneWidget);
    expect(find.textContaining('Customer Location: Coimbatore'), findsOneWidget);
    expect(find.textContaining('Matched District: Coimbatore'), findsOneWidget);
    expect(find.text('Kovai Cements'), findsOneWidget);
    expect(find.text('Chennai Steels'), findsNothing);

    await tester.tap(find.text('Show All Vendors (2)'));
    await tester.pump();
    expect(find.text('Chennai Steels'), findsOneWidget);
    expect(find.text('Show Only Matched Vendors'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Pincode'), '641001');
    await tester.pump(const Duration(milliseconds: 800));
    expect(queries.last['pincode'], '641001');
    expect(queries.last['radiusRule'], 'service-area');
    expect(tester.takeException(), isNull);
  });

  test('customer calendar events follow the web colours and scopes', () {
    final customers = _customers.map(CustomerRecord.new).toList();
    final leads = [
      {'_id': 'l1', 'customerName': 'Lead Sathish', 'followUpDate': '2026-12-20', 'dob': '05-01-1995'},
    ];
    final all = customerCalendarEvents(customers: customers, leads: leads, statusOf: (_) => 'Paid');
    expect(all.map((e) => e.type), ['customer-followup', 'customer-birthday', 'lead-followup', 'lead-birthday']);
    expect(all.first.color, const Color(0xFF16A34A));
    expect(all[1].label, 'Birthday Customer (Birthday)');
    expect(all[2].url, '/staff/leads/l1');
    expect(
      customerCalendarEvents(customers: customers, leads: leads, statusOf: (_) => '', scope: 'customers').length,
      2,
    );
    final leadOnly = customerCalendarEvents(customers: customers, leads: leads, statusOf: (_) => '', scope: 'leads');
    expect(leadOnly.every((e) => e.isLead), isTrue);
    final byDay = customerCalendarByDay(leadOnly, 2026);
    expect(byDay['2026-12-20']?.single.label, 'Lead Sathish');
    expect(byDay['2026-01-05']?.single.label, 'Lead Sathish (Birthday)');
  });

  testWidgets('customer list: Customer Activities action and the Calendar view', (tester) async {
    await _pump(tester, const CustomersListScreen());
    expect(find.text('Customer Activities'), findsOneWidget);
    expect(find.text('Ramesh Kumar'), findsOneWidget);

    await tester.tap(find.byTooltip('Calendar view'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    for (final label in [
      'All (Leads & Customers)',
      'Customer Follow-up',
      'Lead Follow-up',
      'Paid',
      'Partial',
      'Pending',
      '🎉 Birthday (DOB)',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    // Today: the customer follow-up, the customer birthday and the lead follow-up.
    expect(find.text('Ramesh Kumar'), findsOneWidget);
    expect(find.text('Birthday Customer (Birthday)'), findsOneWidget);
    expect(find.text('Lead Sathish'), findsOneWidget);

    await tester.tap(find.text('Customers').last);
    await tester.pump();
    expect(find.text('Lead Sathish'), findsNothing);

    await tester.tap(find.byTooltip('Card view'));
    await tester.pump();
    expect(find.text('All (Leads & Customers)'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('order quotation lines and payload mirror the web Invoice action', () {
    final rfqs = [
      RfqRecord({
        '_id': 'q9',
        'rfqNumber': 'RFQ-0009',
        'items': const [
          {'productId': 'p9', 'name': 'River Sand', 'quantity': 3, 'unit': 'Loads', 'price': 9000},
        ],
      }),
    ];
    final fromRfq = orderQuoteLines(OrderRecord({'_id': 'o9', 'rfqNumber': 'RFQ-0009'}), rfqs);
    expect(fromRfq.single.name, 'River Sand');
    expect(fromRfq.single.productId, 'p9');

    final single = orderQuoteLines(
      OrderRecord({'_id': 'o8', 'product': 'M Sand', 'quantity': '50 bags', 'sellingPrice': 0, 'totalAmount': 5000}),
      const [],
    );
    expect(single.single.qty, 50);
    expect(single.single.rate, 100);
    expect(single.single.productId, 'main');

    final customer = CustomerRecord(_customers.first);
    final order = OrderRecord({
      '_id': 'o1',
      'orderNumber': 'SO-0001',
      'items': const [
        {'productId': 'p1', 'name': 'OPC Cement', 'quantity': 10, 'unit': 'Bags', 'price': 400},
        {'productId': 'p2', 'name': 'TMT Steel', 'quantity': 2, 'unit': 'Tons', 'price': 60000},
      ],
    });
    final lines = orderQuoteLines(order, const []);
    lines[1].selected = false;
    final body = orderQuotationPayload(
      customer: customer,
      order: order,
      lines: lines,
      quotationType: 'single',
      address: '',
      notes: '',
    );
    expect(body['customerName'], 'Ramesh Kumar');
    expect(body['phone'], '9876543210');
    expect((body['items'] as List).length, 1);
    expect(body['subtotal'], 4000);
    expect(body['notes'], 'Generated for Order SO-0001');
    expect(body['paymentMode'], 'Pending');
    expect(body['paymentStatus'], 'Pending');
    expect(body['customerId'], 'CUST-0001');
    expect(body['location'], 'Tamil Nadu');
    expect(body.containsKey('userId'), isFalse);
  });

  testWidgets('order Invoice sheet creates the quotation entry', (tester) async {
    var created = false;
    final order = OrderRecord({
      '_id': 'o1',
      'orderNumber': 'SO-0001',
      'deliveryLocation': 'Site 4, Coimbatore',
      'items': const [
        {'productId': 'p1', 'name': 'OPC Cement', 'quantity': 10, 'unit': 'Bags', 'price': 400},
        {'productId': 'p2', 'name': 'TMT Steel', 'quantity': 2, 'unit': 'Tons', 'price': 60000},
      ],
    });
    final repo = await _pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showOrderQuotationSheet(
              context,
              customer: CustomerRecord(_customers.first),
              order: order,
              onCreated: () => created = true,
            ),
            child: const Text('Invoice'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Invoice'));
    await tester.pumpAndSettle();

    expect(find.text('Create Quotation — Order SO-0001'), findsOneWidget);
    expect(find.text('Products in Current Order (2)'), findsOneWidget);
    expect(find.text('2 of 2 items'), findsOneWidget);
    expect(find.text('Bulk Quotation'), findsOneWidget);
    expect(find.text('Site 4, Coimbatore'), findsOneWidget);
    expect(find.text('Quotation generated for Order SO-0001'), findsOneWidget);

    await tester.tap(find.text('Deselect All'));
    await tester.pump();
    expect(find.text('0 of 2 items'), findsOneWidget);
    await tester.tap(find.text('Select All'));
    await tester.pump();

    final submit = find.textContaining('Create Quotation Entry');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(created, isTrue);
    final body = repo.createdRfq!;
    expect((body['items'] as List).length, 2);
    expect(body['subtotal'], 124000);
    expect(body['quotationType'], 'bulk');
    expect(body['deliveryAddress'], 'Site 4, Coimbatore');
    expect(body['notes'], 'Quotation generated for Order SO-0001');
    expect(tester.takeException(), isNull);
  });

  test('RFQ models read rfqDate, carts, variants and vendor assignment', () {
    final r = RfqRecord({
      'rfqDate': '2026-01-05T00:00:00.000Z',
      'createdAt': '2026-02-01T00:00:00.000Z',
      'assignedVendorName': 'Kovai Cements',
      'vendorPhone': '9000000001',
      'items': const [
        {
          'name': 'OPC',
          'cartIndex': 1,
          'variantLabel': '50kg',
          'vendor': {'name': 'Kovai Cements', 'phone': '9000000001'},
        },
      ],
    });
    expect(r.rfqDate?.toUtc().month, 1);
    expect(r.assignedVendorName, 'Kovai Cements');
    expect(r.vendorPhone, '9000000001');
    final item = r.items.single;
    expect(item.cartNumber, 2);
    expect(item.vendorName, 'Kovai Cements');
    expect(item.vendorPhone, '9000000001');
    expect(RfqRecord({'createdAt': '2026-02-01T00:00:00.000Z'}).rfqDate?.toUtc().month, 2);
  });

  testWidgets('company detail: Company Link, Link action, Accept & Move to Order, Log Note category', (tester) async {
    final repo = await _pump(tester, const CompanyDetailScreen(companyId: 'co1', initialTab: 'customers'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Linked'), findsOneWidget);
    expect(find.text('Legacy name match'), findsOneWidget);
    await tester.tap(find.text('Link'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(repo.attached, ['c3']);

    await tester.ensureVisible(find.text('RFQ Quotation (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('RFQ Quotation (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Customer: Ramesh Kumar'), findsOneWidget);
    expect(find.text('1 material(s)'), findsOneWidget);
    expect(find.byTooltip('Generate Quotation Invoice'), findsOneWidget);
    await tester.tap(find.text('Accept & Move to Order'));
    await tester.pumpAndSettle();
    expect(find.text('Accept RFQ and convert to Sales Order?'), findsOneWidget);
    await tester.tap(find.text('Accept & Move to Order').last);
    await tester.pumpAndSettle();
    expect(repo.accepted, ['q1']);

    final activityTab = find.textContaining('Activity Logs (');
    await tester.ensureVisible(activityTab);
    await tester.pumpAndSettle();
    await tester.tap(activityTab);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Log activity'));
    await tester.pumpAndSettle();
    expect(find.text('Log Note / Activity'), findsOneWidget);
    expect(find.text('Discussion Note'), findsOneWidget);
    await tester.tap(find.text('Discussion Note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Follow-up / Task').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Action Title *'), 'Site visit');
    await tester.enterText(find.widgetWithText(TextFormField, 'Description *'), 'Met the purchase head');
    await tester.tap(find.widgetWithText(FilledButton, 'OK'));
    await tester.pumpAndSettle();
    expect(repo.activityCategory, 'task');
    expect(tester.takeException(), isNull);
  });

  testWidgets('contacts show Created Date / Created By and agents use the web KPI labels', (tester) async {
    await _pump(tester, const ContactsScreen());
    expect(find.text('Created Date'), findsOneWidget);
    expect(find.text('14 Nov 2026'), findsOneWidget);

    final additional = find.textContaining('Additional Contacts');
    await tester.ensureVisible(additional.first);
    await tester.tap(additional.first);
    await tester.pumpAndSettle();
    expect(find.text('Extra Contact'), findsOneWidget);
    expect(find.text('Created By'), findsOneWidget);
    expect(find.text('Priya Sales'), findsOneWidget);
    expect(find.textContaining('Created Date'), findsNothing);

    await _pump(tester, const AgentsListScreen());
    expect(find.text('ASSIGNED LEADS'), findsOneWidget);
    expect(find.text('ASSIGNED CUSTOMERS'), findsOneWidget);
    expect(find.text('Commissioned agents'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('customer ordered products tree aggregates catalog and active customer orders', () {
    final orders = [
      OrderRecord({
        '_id': 'o1',
        'status': 'Confirmed',
        'items': const [
          {'name': 'OPC 53', 'quantity': 20},
          {'name': 'Custom Unlisted Item', 'quantity': 3},
        ],
      }),
      OrderRecord({
        '_id': 'o2',
        'status': 'Cancelled',
        'items': const [
          {'name': 'OPC 53', 'quantity': 99},
        ],
      }),
    ];
    final catalog = [
      ProductOption({
        '_id': 'p1',
        'productName': 'OPC 53',
        'productCategory': 'Cement',
        'subCategory': 'OPC',
        'productType': 'primary',
      }),
      ProductOption({
        '_id': 'p2',
        'productName': 'FixIt Adhesive',
        'productCategory': 'Adhesive',
        'subCategory': 'Tile Bond',
        'productType': 'secondary',
      }),
    ];

    final all = buildCustomerOrderedProducts(orders: orders, catalog: catalog);
    expect(all.activeOrderCount, 1);
    expect(all.allCount, 3);
    expect(all.primaryCount, 2);
    expect(all.secondaryCount, 1);
    expect(all.boughtCount, 2);
    expect(all.categories.map((c) => c.name).toList(), ['Cement', 'Ordered Item', 'Adhesive']);

    final boughtOnly = buildCustomerOrderedProducts(
      orders: orders,
      catalog: catalog,
      filter: OrderedProductFilter.bought,
    );
    expect(boughtOnly.categories.length, 2);
    final cement = boughtOnly.categories.firstWhere((c) => c.name == 'Cement');
    expect(cement.boughtProductCount, 1);
    expect(cement.totalQty, 20);
  });

  testWidgets('customer detail renders Ordered Products tab with filters and Expand All', (tester) async {
    await _pump(tester, const CustomerDetailScreen(customerId: 'c1', initialTab: 'ordered-products'));
    await tester.pumpAndSettle();

    expect(find.text('Ordered Products'), findsOneWidget);
    expect(find.text('All (2)'), findsOneWidget);
    expect(find.text('Primary (1)'), findsOneWidget);
    expect(find.text('Secondary (1)'), findsOneWidget);
    expect(find.text('Bought Only (0)'), findsOneWidget);
    expect(find.text('Auto-synced from 0 customer order(s)'), findsOneWidget);
    expect(find.text('CATEGORY / SUBCATEGORY / PRODUCT'), findsOneWidget);

    await tester.tap(find.text('Expand All'));
    await tester.pumpAndSettle();
    expect(find.text('OPC 53'), findsOneWidget);
    expect(find.text('FixIt Adhesive'), findsOneWidget);

    await tester.tap(find.text('Secondary (1)'));
    await tester.pumpAndSettle();
    expect(find.text('OPC 53'), findsNothing);
    expect(find.text('FixIt Adhesive'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('customer detail Overview includes all Web fields (Child ID, Purchase prefs, Location URL)', (tester) async {
    expect(
      customerGoogleMapsHref('', 'Madurai, 625001'),
      'https://www.google.com/maps/search/?api=1&query=Madurai%2C%20625001',
    );
    expect(customerGoogleMapsHref('https://maps.app.goo.gl/abc'), 'https://maps.app.goo.gl/abc');

    await _pump(tester, const CustomerDetailScreen(customerId: 'c1'));
    await tester.pumpAndSettle();

    for (final label in [
      'Child ID',
      'CHD-2027-1004',
      'Location URL',
      'Open in Google Maps',
      'Periodic Purchase Time',
      'Weekly',
      'Customer Purchase Type',
      'Bulk',
      'Project Status',
      'Ongoing',
      'Construction Stage',
      'Foundation',
      'Customer Rating',
      'Building Rating',
      'Created Date & Time',
      'GST / Lead Ref',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });
}
