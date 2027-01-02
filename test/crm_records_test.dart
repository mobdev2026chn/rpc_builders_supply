import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/crm/agents_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/companies_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/contacts_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/customer_import.dart';
import 'package:rpc_builders_supply/features/staff/crm/customers_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/rfq_list_screen.dart';
import 'package:rpc_builders_supply/features/staff/widgets/panel_form.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

final _created = DateTime.now().subtract(const Duration(days: 2)).toUtc().toIso8601String();

/// Customers shaped like GET /customers.
final _customers = <Json>[
  {
    '_id': 'c1',
    'customerId': 'CUST-0001',
    'name': 'Ramesh Kumar',
    'mobile': '9876543210',
    'email': 'ramesh@example.com',
    'district': 'Coimbatore',
    'location': 'Gandhipuram',
    'customerType': 'Builder',
    'source': 'referel',
    'assignedTo': 'Priya Sales',
    'isActive': true,
    'availableCredit': 50000,
    'createdAt': _created,
  },
  {
    '_id': 'c2',
    'customerId': 'CUST-0002',
    'name': 'A very long customer name that should be truncated gracefully on small screens',
    'mobile': '9123456780',
    'district': 'Chennai',
    'customerType': 'Contractor',
    'source': 'website',
    'gst': '33AABCS1234F1Z8',
    'isActive': false,
    'createdAt': _created,
  },
];

final _orders = <Json>[
  {'_id': 'o1', 'orderId': 'ORD-0001', 'customerId': 'c1', 'customer': 'c1', 'totalAmount': 80000, 'paidAmount': 30000},
];

final _rfqs = <Json>[
  {
    '_id': 'q1',
    'rfqNumber': 'RFQ-0001',
    'customerName': 'Ramesh Kumar',
    'customerId': 'CUST-0001',
    'phone': '9876543210',
    'location': 'Coimbatore',
    'status': 'Pending',
    'quotationType': 'single',
    'items': [
      {'_id': 'i1', 'name': 'OPC Cement 53 Grade', 'quantity': 100, 'unit': 'Bags', 'price': 400, 'gstPercent': 28},
    ],
    'subtotal': 40000,
    'createdAt': _created,
  },
  {
    '_id': 'q2',
    'rfqNumber': 'RFQ-0002',
    'customerName': 'Lead Prospect',
    'leadId': 'LD-0004',
    'sourceType': 'lead',
    'status': 'Declined',
    'items': const [],
    'createdAt': _created,
  },
];

final _companies = <Json>[
  {
    '_id': 'co1',
    'companyId': 'COMP-0001',
    'name': 'Apex Builders Ltd',
    'companyType': 'Client / Buyer',
    'industry': 'Construction',
    'gstin': '33AABCS1234F1Z8',
    'phone': '9876500000',
    'email': 'accounts@apex.example',
    'city': 'Chennai',
    'status': 'Active',
    'totalSales': 120000,
    'totalPurchases': 40000,
    'customersCount': 2,
    'plantsCount': 1,
  },
];

class _FakeRepo extends CrmRecordsRepository {
  _FakeRepo() : super(ApiClient());

  @override
  Future<List<CustomerRecord>> customers() async => _customers.map(CustomerRecord.new).toList();

  @override
  Future<List<OrderRecord>> orders() async => _orders.map(OrderRecord.new).toList();

  @override
  Future<List<AgentRecord>> agents() async => [
    AgentRecord({
      '_id': 'a1',
      'agentId': 'AGT-0001',
      'agentName': 'Suresh Agent',
      'agentType': 'Broker',
      'agentNumber': '9000000001',
      'agentEmail': 'suresh@agents.example',
      'agentDistrict': 'Salem',
      'commission': 2.5,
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
  Future<Json> crmSettings() async => {'lastOrderInactivityDays': 30};

  @override
  Future<List<StaffOption>> staffOptions() async => [
    StaffOption({'_id': 's1', 'fullName': 'Priya Sales', 'email': 'priya@rpc.example'}),
  ];

  @override
  Future<List<RfqRecord>> rfqs({String? search}) async => _rfqs.map(RfqRecord.new).toList();

  @override
  Future<Json> creditTransactions({String? customerId, String? search}) async {
    // The server filters by `search` (customer, phone, order #, RFQ #, notes, id).
    final all = await _credit();
    final q = (search ?? '').toLowerCase();
    if (q.isEmpty) return all;
    final rows = [
      for (final t in asJsonList(all['transactions']))
        if ('${t['customerName']} ${t['customerPhone']} ${t['orderNumber']} ${t['rfqNumber']} ${t['notes']} ${t['customerId']}'
            .toLowerCase()
            .contains(q))
          t,
    ];
    return {...all, 'count': rows.length, 'transactions': rows};
  }

  Future<Json> _credit() async => {
    'count': 2,
    'customers': const [
      {
        '_id': 'c9',
        'customerId': 'CUST-0009',
        'name': 'Meena Traders',
        'phone': '9000000009',
        'creditLimit': 100000,
        'usedCredit': 40000,
        'availableCredit': 60000,
        'pendingSettlementAmount': 0,
      },
      {
        '_id': 'c8',
        'customerId': 'CUST-0008',
        'name': 'Clear Account',
        'creditLimit': 50000,
        'usedCredit': 0,
        'availableCredit': 50000,
      },
    ],
    'transactions': const [
      {
        '_id': 't1',
        'customerId': 'CUST-0009',
        'customerName': 'Meena Traders',
        'customerPhone': '9000000009',
        'orderId': 'o1',
        'orderNumber': 'SO-0042',
        'rfqNumber': 'RFQ-0042',
        'type': 'Order Credit',
        'paymentMode': 'Credit',
        'amount': 40000,
        'previousBalance': 100000,
        'updatedBalance': 60000,
        'paymentStatus': 'partial',
        'date': '2026-12-01T10:00:00.000Z',
      },
      {
        '_id': 't2',
        'customerId': 'CUST-0009',
        'customerName': 'Meena Traders',
        'orderNumber': '—',
        'type': 'Credit Limit Update',
        'paymentMode': 'Manual',
        'amount': 100000,
        'previousBalance': 0,
        'updatedBalance': 100000,
        'paymentStatus': 'paid',
        'date': '2026-11-20T10:00:00.000Z',
      },
    ],
    'summary': const {},
  };

  @override
  Future<List<CompanyRecord>> companies({String? search}) async => _companies.map(CompanyRecord.new).toList();

  @override
  Future<Json> companyStats() async => {
    'totalCompanies': 1,
    'totalSalesValue': 120000,
    'totalPurchasesValue': 40000,
    'totalPlants': 1,
  };

  @override
  Future<Json> contactStats({String? search, String? district, String? category}) async => {
    'leadCount': 1,
    'customerCount': 2,
    'companyContactCount': 0,
    'staffCount': 3,
    'additionalCount': 4,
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
        '_id': 'l1',
        'source': 'lead',
        'name': 'Sathish Constructions',
        'phone': '9876543210',
        'email': 'sathish@example.com',
        'district': 'Coimbatore',
        'status': 'Qualified',
        'referenceId': 'LD-0001',
      }),
    ],
    total: 1,
    page: 1,
    totalPages: 1,
  );

  @override
  Future<List<Json>> contactCategories() async => [
    {'_id': 'k1', 'name': 'General'},
  ];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1080, 5600);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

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
        Provider<CrmRecordsRepository>.value(value: _FakeRepo()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: screen),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('customer list shows cards, KPIs, web toolbar actions and the table view', (tester) async {
    await _pump(tester, const CustomersListScreen());

    expect(find.text('Ramesh Kumar'), findsOneWidget);
    expect(find.text('TOTAL CUSTOMERS'), findsOneWidget);
    expect(find.text('1 Active · 1 Inactive'), findsOneWidget);
    for (final label in ['Import', 'Export', 'Deleted History', 'Inactivity: 30d']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Active (1)'), findsOneWidget);

    await tester.tap(find.byTooltip('Table view'));
    await tester.pump();
    for (final header in [
      'CUSTOMER ID',
      'CUSTOMER NAME',
      'DISTRICT',
      'SOURCE',
      'ASSIGNED TO',
      'STATUS',
      'AVAILABLE CREDIT',
      'CREATED DATE',
      'TIME',
      'ACTIONS',
    ]) {
      expect(find.text(header), findsOneWidget, reason: header);
    }
    expect(find.text('CUST-0001'), findsOneWidget);
    expect(find.text('Referral'), findsOneWidget);
    expect(find.text('Website'), findsOneWidget);
    expect(find.text('₹50,000'), findsNWidgets(2));
    expect(find.byIcon(Icons.check_circle_rounded), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RFQ list shows status chips with counts and KPIs', (tester) async {
    await _pump(tester, const RfqListScreen());

    expect(find.text('RFQ-0001'), findsOneWidget);
    expect(find.text('Pending (1)'), findsOneWidget);
    expect(find.text('All (2)'), findsOneWidget);
    expect(find.text('TOTAL RFQS'), findsOneWidget);
    expect(find.text('1 Customer • 1 Lead'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RFQ chip row holds the web Credit and Settle Credit tabs', (tester) async {
    await _pump(tester, const RfqListScreen());
    final chipRow = find.descendant(of: find.byType(ChipFilterBar), matching: find.byType(Scrollable));
    Future<void> openChip(String label) async {
      await tester.scrollUntilVisible(find.text(label), 120, scrollable: chipRow);
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
    }

    // Credit: the web's filters, sub-tabs and ledger rows.
    await openChip('Credit (2)');
    expect(find.text('RFQ-0001'), findsNothing);
    expect(find.text('TOTAL RFQS'), findsOneWidget);
    expect(find.text('Search order #, RFQ #, customer, notes...'), findsOneWidget);
    expect(find.text('All Credit Customers'), findsOneWidget);
    expect(find.text('All Status'), findsOneWidget);
    expect(find.text('Order Payment Details (1)'), findsOneWidget);
    expect(find.text('Credit Updated (1)'), findsOneWidget);
    expect(find.text('SO-0042'), findsOneWidget);
    expect(find.text('PARTIAL'), findsOneWidget);

    await tester.tap(find.text('Credit Updated (1)'));
    await tester.pump();
    expect(find.text('SO-0042'), findsNothing);
    expect(find.text('Credit Limit Update'), findsOneWidget);
    expect(find.text('PAID'), findsOneWidget);

    // A search with no match empties the list.
    await tester.enterText(find.widgetWithText(TextField, 'Search order #, RFQ #, customer, notes...'), 'zzz');
    // The web sends the box to the server after its 350 ms debounce.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('No customer credit updates found.'), findsOneWidget);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(find.text('Credit Limit Update'), findsOneWidget);

    // Settle Credit: only customers with outstanding credit.
    await openChip('Settle Credit (1)');
    expect(find.text('Meena Traders'), findsOneWidget);
    expect(find.text('Clear Account'), findsNothing);
    expect(find.text('Outstanding Credit'), findsOneWidget);
    expect(find.text('Record Payment'), findsOneWidget);

    // Back to the RFQ list.
    await tester.scrollUntilVisible(find.text('All (2)'), -120, scrollable: chipRow);
    await tester.ensureVisible(find.text('All (2)'));
    await tester.pump();
    await tester.tap(find.text('All (2)'));
    await tester.pump();
    expect(find.text('RFQ-0001'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('companies, contacts and agents lists render without exceptions', (tester) async {
    await _pump(tester, const CompaniesListScreen());
    expect(find.text('Apex Builders Ltd'), findsOneWidget);
    expect(find.text('Registered accounts'), findsOneWidget);
    expect(find.text('Inactivity: 30d'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pump(tester, const ContactsScreen());
    expect(find.text('Sathish Constructions'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _pump(tester, const AgentsListScreen());
    expect(find.text('Suresh Agent'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('customer import validation mirrors ImportCustomersModal', () {
    final spec = customerImportSpec(_FakeRepo(), [
      StaffOption({'_id': 's1', 'fullName': 'Priya Sales', 'email': 'priya@rpc.example'}),
    ]);
    final good = <String, dynamic>{
      'name': 'Kumar Traders',
      'mobile': '+91 98765 11111',
      'customerType': 'builder',
      'source': 'Referral',
      'customerDate': '14-11-2026',
      'district': 'coimbatore',
      'assignedTo': 'priya@rpc.example',
    };
    expect(spec.validate(good), isEmpty);
    expect(good['mobile'], '9876511111');
    expect(good['customerType'], 'Builder');
    expect(good['source'], 'referel');
    expect(good['customerDate'], '2026-11-14');
    expect(good['district'], 'Coimbatore');
    expect(good['assignedTo'], 'Priya Sales');
    expect(good['state'], 'Tamil Nadu');

    final sample = <String, dynamic>{
      'name': 'Suresh Kumar',
      'mobile': '9876543210',
      'customerType': 'Builder',
      'source': 'Referral',
    };
    expect(spec.validate(sample).first, startsWith('Sample row'));

    final bad = <String, dynamic>{
      'name': 'X',
      'mobile': '12345',
      'customerType': 'Alien',
      'source': 'tv',
      'gst': 'abc',
    };
    expect(spec.validate(bad).length, greaterThanOrEqualTo(4));
  });
}
