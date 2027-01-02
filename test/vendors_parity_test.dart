// Web-parity checks for Vendor Management, Notifications and the Website
// dashboard: vendor dashboard date filter + KPIs, directory toolbar
// (activities / deleted history / export / import), assignment rules,
// notification KPIs / filters / actions and the website module selector.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/order.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/notifications/notifications_screen.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_repository.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_assignment_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_data_tools.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_directory.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_models.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_repository.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendors_screens.dart';
import 'package:rpc_builders_supply/features/staff/website/website_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/website/website_repository.dart';
import 'package:rpc_builders_supply/features/staff/widgets/date_preset_filter.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';

final _now = DateTime.now().toIso8601String();
const _old = '2020-01-15T10:00:00.000Z';

/// Vendors shaped like GET /vendors: three created today, one long ago.
final _vendors = <Json>[
  {
    '_id': 'v1',
    'vendorCode': 'VEN-0001',
    'companyName': 'Sri Murugan Traders',
    'vendorName': 'Murugan K',
    'phone': '9876543210',
    'email': 'murugan@example.com',
    'gstin': '33ABCDE1234F1Z5',
    'district': 'Erode',
    'state': 'Tamil Nadu',
    'pincode': '638001',
    'vendorType': 'Dealer',
    'status': 'active',
    'creditDays': 30,
    'createdAt': _now,
  },
  {
    '_id': 'v2',
    'vendorCode': 'VEN-0002',
    'companyName': 'Kongu Steels',
    'vendorName': 'Senthil',
    'phone': '9123456780',
    'district': 'Coimbatore',
    'status': 'blocked',
    'createdAt': _now,
  },
  {
    '_id': 'v3',
    'vendorCode': 'VEN-0003',
    'companyName': 'New Sand Supply',
    'phone': '9000000001',
    'district': 'Salem',
    'status': 'pending',
    'createdAt': _now,
  },
  {
    '_id': 'v4',
    'vendorCode': 'VEN-0004',
    'companyName': 'Old Bricks Co',
    'phone': '9000000002',
    'district': 'Erode',
    'status': 'inactive',
    'createdAt': _old,
  },
];

/// Orders shaped like GET /orders.
final _orders = <Json>[
  {
    '_id': 'o1',
    'orderNumber': 'ORD-1001',
    'deliveryVendor': 'Sri Murugan Traders',
    'customer': 'Ramesh Kumar',
    'totalAmount': 45000,
    'status': 'Processing',
    'orderDate': _now,
  },
  {'_id': 'o2', 'orderNumber': 'ORD-1002', 'vendorId': 'v1', 'status': 'Delivered', 'orderDate': _now},
  {'_id': 'o3', 'orderNumber': 'ORD-1003', 'customer': 'Walk-in', 'status': 'Pending', 'orderDate': _now},
  {'_id': 'o4', 'orderNumber': 'ORD-0999', 'deliveryVendor': 'Kongu Steels', 'status': 'Pending', 'orderDate': _old},
];

class _FakeVendorRepository extends VendorRepository {
  _FakeVendorRepository() : super(ApiClient());

  @override
  Future<List<VendorRecord>> vendors({String? pincode, num? radiusKm}) async =>
      _vendors.map((v) => VendorRecord(Map<String, dynamic>.from(v))).toList();

  @override
  Future<List<VendorReview>> reviews({String? vendorId}) async => [];

  @override
  Future<List<VendorMaster>> types() async => [
    VendorMaster({'_id': 't1', 'name': 'Dealer', 'status': 'active'}),
  ];

  @override
  Future<List<VendorMaster>> categories() async => [
    VendorMaster({'_id': 'c1', 'code': 'VC-001', 'name': 'A-class', 'status': 'active'}),
  ];

  @override
  Future<List<Json>> activities({int page = 1, int limit = 50}) async => [
    {
      'title': 'Vendor Updated',
      'action': 'updated',
      'timestamp': _now,
      'vendor': {'companyName': 'Sri Murugan Traders', 'district': 'Erode'},
      'description': 'Credit days changed to 30',
      'performedBy': {'name': 'Super Admin', 'role': 'SuperAdmin'},
    },
  ];

  @override
  Future<List<DistrictAssignment>> districtAssignments() async => [
    DistrictAssignment({
      'district': 'Erode',
      'vendorCount': 2,
      'assignedUsers': [
        {'_id': 'u1', 'fullName': 'Super Admin'},
        {'_id': 'u2', 'fullName': 'Priya Sales'},
      ],
      'categoryAssignments': [
        {
          'category': 'Cement',
          'vendorCount': 1,
          'assignedUsers': [
            {'_id': 'u2', 'fullName': 'Priya Sales'},
          ],
        },
      ],
    }),
  ];

  @override
  Future<List<StaffOption>> staffOptions() async => [
    StaffOption({'_id': 'u2', 'fullName': 'Priya Sales', 'roleName': 'Sales Executive', 'location': 'Erode'}),
  ];
}

class _FakeOrdersRepository extends OrdersRepository {
  _FakeOrdersRepository() : super(ApiClient());

  @override
  Future<List<Order>> orders() async => _orders.map((o) => Order(Map<String, dynamic>.from(o))).toList();
}

class _FakeStaffRepository extends StaffRepository {
  _FakeStaffRepository() : super(ApiClient());

  final _items = <Json>[
    {
      '_id': 'n1',
      'title': 'Credit limit change requested',
      'message': 'Available credit for Ramesh Kumar needs approval.',
      'type': 'warning',
      'category': 'customer',
      'action': 'updated',
      'read': false,
      'approval': {'type': 'customer_available_credit', 'status': 'pending'},
      'performedBy': {'name': 'Priya', 'formatted': 'Priya (Sales Executive)'},
      'createdAt': _now,
    },
    {
      '_id': 'n2',
      'title': 'Follow-up reminder due',
      'message': 'Call back the lead.',
      'type': 'info',
      'category': 'lead',
      'action': 'reminder_due',
      'recordType': 'Lead',
      'recordId': 'l1',
      'read': false,
      'createdAt': _now,
    },
    {
      '_id': 'n3',
      'title': 'Order delivered',
      'message': 'ORD-1001 was delivered.',
      'type': 'success',
      'category': 'order',
      'read': true,
      'createdAt': _now,
    },
  ];

  bool? lastRead;
  String? lastCategory;
  String? lastSearch;
  final deleted = <String>[];
  int cleared = 0;
  (String, String)? resolved;

  @override
  Future<NotificationPage> notifications({
    int page = 1,
    int limit = 20,
    bool? read,
    String? search,
    String? category,
  }) async {
    if (limit == 10) {
      lastRead = read;
      lastCategory = category;
      lastSearch = search;
    }
    final rows = _items
        .where((n) => (read == null || n['read'] == read) && (category == null || n['category'] == category))
        .map(AppNotification.new)
        .toList();
    return NotificationPage(rows, rows.length, 1, 1);
  }

  @override
  Future<int> unreadCount() async => _items.where((n) => n['read'] != true).length;

  @override
  Future<void> markNotificationRead(String id) async {}

  @override
  Future<void> deleteNotification(String id) async {
    deleted.add(id);
    _items.removeWhere((n) => n['_id'] == id);
  }

  @override
  Future<int> clearAllNotifications() async {
    cleared++;
    final n = _items.length;
    _items.clear();
    return n;
  }

  @override
  Future<String> resolveNotificationCredit(String id, String decision) async {
    resolved = (id, decision);
    return 'Credit change request approved.';
  }
}

/// Products shaped like GET /products.
final _products = <Json>[
  {
    '_id': 'p1',
    'productName': 'Ambuja Cement Super',
    'productCategory': 'Cement',
    'originalRate': 450,
    'isActive': true,
    'isDeal': true,
  },
  {
    '_id': 'p2',
    'productName': 'TMT Bar 12mm',
    'productCategory': 'Steel',
    'originalRate': 72000,
    'isActive': true,
    'isDeal': false,
  },
  {
    '_id': 'p3',
    'productName': 'M-Sand',
    'productCategory': 'Sand',
    'originalRate': 1200,
    'isActive': false,
    'isDeal': false,
  },
];

class _FakeWebsiteRepository extends WebsiteRepository {
  _FakeWebsiteRepository() : super(ApiClient());

  @override
  Future<List<WebsiteProduct>> products() async => _products.map(WebsiteProduct.new).toList();

  @override
  Future<List<ProductCategory>> productCategories() async => [
    ProductCategory({'_id': 'c1', 'name': 'Cement', 'isActive': true, 'subcategories': []}),
  ];

  @override
  Future<List<Json>> dashboardBlogs() async => [
    {'_id': 'b1', 'title': 'Choosing cement', 'isPublished': true, 'status': 'published'},
    {'_id': 'b2', 'title': 'TMT grades', 'isPublished': true},
    {'_id': 'b3', 'title': 'Draft post', 'isPublished': false, 'status': 'draft'},
  ];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<_FakeStaffRepository> _pump(WidgetTester tester, Widget home, {double height = 2600}) async {
  tester.view.physicalSize = Size(1080, height);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _FakeAuth();
  await auth.debugSignInForTest({
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'roleName': 'SuperAdmin',
  });
  final staff = _FakeStaffRepository();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<ApiClient>.value(value: ApiClient()),
        Provider<VendorRepository>.value(value: _FakeVendorRepository()),
        Provider<OrdersRepository>.value(value: _FakeOrdersRepository()),
        Provider<StaffRepository>.value(value: staff),
        Provider<WebsiteRepository>.value(value: _FakeWebsiteRepository()),
        // Signed-out session, so the centre starts no socket or polling timer.
        ChangeNotifierProvider(create: (_) => NotificationCenter(_FakeAuth(), staff)),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return staff;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('vendor dashboard', () {
    test('stats follow the web rules for the selected date range', () {
      final vendors = _vendors.map((v) => VendorRecord(Map<String, dynamic>.from(v))).toList();
      final today = VendorDashboardStats(
        vendors: vendors,
        orders: _orders,
        range: DatePresetValue.today,
        isSuperAdmin: true,
      );
      expect(today.total, 3); // the 2020 vendor is outside Today
      expect(today.active, 1);
      expect(today.blocked, 1);
      expect(today.pending, 1);
      expect(today.inactive, 0);
      // o3 has no vendor, o4 is old: o1 (open) + o2 (delivered).
      expect(today.vendorOrders.map((o) => o.orderNumber), ['ORD-1001', 'ORD-1002']);
      expect(today.currentOrders.map((o) => o.orderNumber), ['ORD-1001']);

      final wide = VendorDashboardStats(
        vendors: vendors,
        orders: _orders,
        range: DatePresetValue(DatePreset.custom, DateTimeRange(start: DateTime(2019), end: DateTime.now())),
        isSuperAdmin: true,
      );
      expect(wide.total, 4);
      expect(wide.inactive, 1);
      expect(wide.vendorOrders.length, 3);
      expect(wide.currentOrders.map((o) => o.orderNumber), ['ORD-1001', 'ORD-0999']);

      expect(VendorOrderRow({'_id': '64ab12cd34ef567890abcdef'}).orderNumber, 'SO-ABCDEF');
      expect(
        VendorOrderRow({
          'vendorQuotations': [
            {'vendorId': 'v9'},
          ],
        }).hasVendor,
        isTrue,
      );
    });

    test('a vendor login sees only its own and assigned vendors, like the web', () {
      final own = {'_id': 'v1', 'companyName': 'Own Co'};
      final assigned = {'_id': 'v2', 'assignedToUser': 'u9'};
      final viaOtherAccess = {
        '_id': 'v3',
        'assignedUsers': [
          {'_id': 'u5', 'fullName': 'Ravi'},
        ],
      };
      final other = {'_id': 'v4', 'companyName': 'Someone Else'};
      final vendorUser = {
        '_id': 'u9',
        'fullName': 'Vendor User',
        'userType': 'vendor',
        'vendorId': 'v1',
        'otherAccessUsers': [
          {'_id': 'u5', 'fullName': 'Ravi'},
        ],
      };
      bool sees(Json v, Json? u, {bool admin = false}) => vendorVisibleTo(v, u, isSuperAdmin: admin);
      expect(sees(own, vendorUser), isTrue);
      expect(sees(assigned, vendorUser), isTrue);
      expect(sees(viaOtherAccess, vendorUser), isTrue);
      expect(sees(other, vendorUser), isFalse);
      // Staff logins and super admins see every vendor; no user sees none.
      expect(sees(other, {'_id': 'u2', 'fullName': 'Sales Staff'}), isTrue);
      expect(sees(other, null, admin: true), isTrue);
      expect(sees(other, null), isFalse);

      final stats = VendorDashboardStats(
        vendors: [own, assigned, viaOtherAccess, other].map((v) => VendorRecord({...v, 'createdAt': _now})).toList(),
        orders: const [],
        range: DatePresetValue.today,
        isSuperAdmin: false,
        user: vendorUser,
      );
      expect(stats.total, 3);
    });

    testWidgets('shows the date filter, KPIs, current vendor orders and summary', (tester) async {
      await _pump(tester, const VendorDashboardScreen(), height: 9000);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Today ('), findsOneWidget);
      expect(find.text('TOTAL VENDORS'), findsOneWidget);
      expect(find.text('Registered vendors'), findsOneWidget);
      expect(find.text('Approved & active'), findsOneWidget);
      expect(find.text('BLOCKED VENDORS'), findsOneWidget);
      expect(find.text('2 total vendor orders'), findsOneWidget);
      expect(find.text('Vendor Status Distribution'), findsOneWidget);
      expect(find.text('ORD-1001'), findsOneWidget);
      expect(find.text('ORD-1002'), findsNothing); // delivered
      expect(find.text('View Orders'), findsOneWidget);
      expect(find.text('Vendors Summary'), findsOneWidget);
      expect(find.text('Manage Vendors'), findsOneWidget);
      expect(find.text('Old Bricks Co'), findsNothing); // created in 2020, outside Today
      expect(find.text('Vendor performance matrix'), findsNothing); // not on the web page
      expect(find.text('Upcoming birthdays'), findsNothing);
      expect(find.text('Vendor Applications'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('vendors directory', () {
    final rows = <Json>[
      {'_id': 'a', 'companyName': 'Alpha', 'status': 'active', 'vendorType': 'Dealer', 'gstin': '33ABCDE1234F1Z5'},
      {'_id': 'b', 'companyName': 'Beta', 'status': 'accepted', 'district': 'Erode', 'vendorCategory': 'A-class'},
      {'_id': 'c', 'companyName': 'Gamma', 'status': 'pending', 'email': 'gamma@x.com'},
      {'_id': 'd', 'companyName': 'Delta', 'status': 'blocked', 'stockPoints': [{'pincode': '638001'}]},
      {'_id': 'e', 'companyName': 'Eps', 'userId': {'_id': 'u9'}},
    ];
    List<String> names(List<Json> list) => [for (final v in list) v['companyName'] as String];

    test('directory filters, search keys and status rules follow the web', () {
      List<String> run(VendorDirectoryFilter f) =>
          names(vendorDirectoryRows<Json>(rows, (v) => v, f, vendorLogin: false));
      // "All Status" hides pending applications; a missing status counts as active.
      expect(run(VendorDirectoryFilter()), ['Alpha', 'Beta', 'Delta', 'Eps']);
      expect(run(VendorDirectoryFilter(status: 'active')), ['Alpha', 'Beta', 'Eps']);
      expect(run(VendorDirectoryFilter(status: 'pending')), ['Gamma']);
      expect(run(VendorDirectoryFilter(type: 'dealer')), ['Alpha']);
      expect(run(VendorDirectoryFilter(gst: 'no')), ['Beta', 'Delta', 'Eps']);
      expect(run(VendorDirectoryFilter(category: 'a-cl')), ['Beta']);
      expect(run(VendorDirectoryFilter(district: 'erode')), ['Beta']);
      expect(run(VendorDirectoryFilter(search: '638001')), ['Delta']); // stock point pincode
      expect(run(VendorDirectoryFilter(search: '33abcde')), ['Alpha']); // GST
    });

    test('a vendor login sees only its own record and applications', () {
      final user = <String, dynamic>{'_id': 'u9', 'vendorId': 'a', 'email': 'GAMMA@x.com'};
      expect(
        names(vendorDirectoryRows<Json>(rows, (v) => v, VendorDirectoryFilter(), vendorLogin: true, user: user)),
        ['Alpha', 'Eps'],
      );
      expect(names(vendorApplicationRows<Json>(rows, (v) => v, '', vendorLogin: true, user: user)), ['Gamma']);
      expect(names(vendorApplicationRows<Json>(rows, (v) => v, 'zzz', vendorLogin: false)), isEmpty);
    });

    test('reachable customers: same pincode first, then nearest within the radius', () {
      final customers = <Json>[
        {'name': 'Far', 'pincode': '600001', 'district': 'Chennai'},
        {'name': 'Near', 'pincode': '638011'}, // no location: pincode prefix rule
        {'name': 'Same', 'pincode': '638001'},
      ];
      final found = reachableCustomers(
        customers,
        pincode: '638001',
        district: 'Erode',
        locationUrl: '',
        radiusKm: 25,
      );
      expect([for (final r in found) r.name], ['Same', 'Near']);
      expect(found.first.exactPin, isTrue);
      expect(found[1].distanceKm, 10); // first four digits match
      // Same district centre: 0 km by coordinates.
      expect(vendorCustomerDistance({'district': 'Erode'}, {'district': 'Erode'}), 0);
    });

    test('detail page helpers follow c4e', () {
      final v = normalizeVendorDetail({'vendorName': 'Murugan', 'mobileNumber1': '98', 'city': 'Salem'});
      expect(v['companyName'], 'Murugan');
      expect(v['phone'], '98');
      expect(v['district'], 'Salem');
      expect(vendorDetailStatusTag('inactive'), isA<Widget>());
      final points = vendorStockPoints({'address': 'Main road', 'pincode': '638001'});
      expect(points.single['location'], 'Primary Stock Point');
      expect(points.single['address'], 'Main road');
      final supply = vendorSupplyRows({
        'productMappings': [
          {'category': 'Cement', 'subCategory': 'OPC', 'productName': 'OPC 53'},
          {'category': 'Cement', 'subCategory': 'PPC', 'productName': 'OPC 53'},
        ],
      });
      expect(supply.single['subcategories'], ['OPC', 'PPC']);
      expect(supply.single['productNames'], ['OPC 53']);
      final negotiations = <Json>[
        {'productName': 'Cement', 'status': 'accepted', 'remarks': 'urgent'},
        {'productName': 'Steel', 'status': 'pending'},
      ];
      expect(filterVendorNegotiations(negotiations, status: 'pending').single['productName'], 'Steel');
      expect(filterVendorNegotiations(negotiations, query: 'URGENT').single['productName'], 'Cement');
      expect(vendorDate('2026-12-05T10:00:00.000Z'), '05 Dec 2026');
      expect(vendorDate('soon'), 'soon');
    });

    test('list status tags use the web colours and labels', () {
      expect(VendorStatuses.label('pending'), 'Pending');
      expect(VendorStatuses.color('pending'), const Color(0xFFD48806));
      expect(VendorStatuses.label('on_hold'), 'on hold');
    });

    test('export rows use the web columns and file name', () {
      final headers = [for (final (label, _) in vendorExportColumns) label];
      expect(headers.length, 21);
      expect(headers.first, 'Vendor ID');
      expect(headers, containsAll(['GSTIN', 'Credit Limit (₹)', 'Commission (%)', 'Created Date']));
      final row = vendorExportRows([_vendors.first]).single;
      expect(row[0], 'VEN-0001');
      expect(row[headers.indexOf('Status')], 'ACTIVE');
      expect(row[headers.indexOf('Credit Days')], 30);
      expect(row[headers.indexOf('Credit Limit (₹)')], '0');
      expect(vendorExportFileBase(DateTime(2026, 12, 11)), 'RPC_Vendors_Directory_20261211');
    });

    test('import rows are validated like the web', () {
      expect(
        validateVendorImportRow({'companyName': '', 'phone': '12345', 'district': 'Mumbai'}),
        containsAll([
          'Company Name is required',
          'Phone must be 10 digits starting 6-9',
          '"Mumbai" is not a Tamil Nadu district',
        ]),
      );
      final ok = <String, dynamic>{'companyName': 'Kaveri Cements', 'phone': '+91 98765 43210', 'district': 'erode'};
      expect(validateVendorImportRow(ok), isEmpty);
      expect(ok['phone'], '9876543210');
      expect(ok['district'], 'Erode');
    });

    testWidgets('toolbar offers activities, deleted history, export and import', (tester) async {
      await _pump(tester, const VendorsScreen());

      expect(find.text('Vendor Activities'), findsOneWidget);
      expect(find.text('Deleted History'), findsOneWidget);
      expect(find.text('Export'), findsOneWidget);
      expect(find.text('Import'), findsOneWidget);
      expect(find.text('All Status'), findsOneWidget);
      expect(find.text('GST: 33ABCDE1234F1Z5'), findsOneWidget);

      await tester.tap(find.text('Vendor Activities'));
      await tester.pumpAndSettle();
      expect(find.text('Vendor Activities Timeline'), findsOneWidget);
      expect(find.text('Showing 1 recent activity logs across assigned vendors:'), findsOneWidget);
      expect(find.text('Credit days changed to 30'), findsOneWidget);
      expect(find.text('By: Super Admin (SuperAdmin)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('vendor assignment rules', () {
    test('rules are built from district and category assignments', () async {
      final rules = VendorRule.fromAssignments(await _FakeVendorRepository().districtAssignments());
      expect(rules.length, 2);
      final district = rules.firstWhere((r) => r.isDistrict);
      expect(district.district, 'Erode');
      expect(district.userIds, ['u1', 'u2']);
      final category = rules.firstWhere((r) => !r.isDistrict);
      expect(category.category, 'Cement');
      expect(category.userNames, 'Priya Sales');
    });

    testWidgets('lists the rules with KPIs, filters and the create action', (tester) async {
      await _pump(tester, const VendorAssignmentScreen(), height: 5000);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('TOTAL RULES'), findsOneWidget);
      expect(find.text('DISTRICT RULES'), findsOneWidget);
      expect(find.text('CATEGORY RULES'), findsOneWidget);
      expect(find.text('VENDORS COVERED'), findsOneWidget);
      expect(find.text('All Scopes'), findsOneWidget);
      expect(find.text('All Districts'), findsOneWidget);
      expect(find.text('District-Wide'), findsOneWidget);
      expect(find.text('District + Category'), findsOneWidget);
      expect(find.text('Create Assignment Rule'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('notifications', () {
    testWidgets('KPIs, filters, credit approval and row actions', (tester) async {
      final repo = await _pump(tester, const NotificationsScreen());
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Lead Requests'), findsOneWidget);
      await tester.tap(find.text('Credit Requests'));
      await tester.pumpAndSettle();

      expect(find.text('Credit limit change requested'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget); // super admin, pending credit approval
      expect(find.text('Decline'), findsOneWidget);
      expect(find.text('By: Priya (Sales Executive)'), findsOneWidget);
      expect(find.text('Search notifications…'), findsOneWidget);

      // Delete one.
      await tester.tap(find.byTooltip('Delete').first);
      await tester.pumpAndSettle();
      expect(repo.deleted, ['n1']);
      expect(find.text('Credit limit change requested'), findsNothing);

      // Switch to Notifications tab for general alerts + category filter.
      final generalTab = find.descendant(of: find.byType(InkWell), matching: find.text('Notifications'));
      await tester.ensureVisible(generalTab);
      await tester.pumpAndSettle();
      await tester.tap(generalTab);
      await tester.pumpAndSettle();
      expect(find.text('View Lead'), findsOneWidget);

      // Status → Read sends read=true.
      await tester.tap(find.byTooltip('Status'));
      await tester.pumpAndSettle();
      // Each status option has its icon.
      Finder optionIcon(String label, IconData icon) =>
          find.descendant(of: find.widgetWithText(PopupMenuItem<String>, label), matching: find.byIcon(icon));
      expect(optionIcon('Unread', Icons.mark_email_unread_outlined), findsOneWidget);
      expect(optionIcon('Read', Icons.check_circle_outline_rounded), findsOneWidget);
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Read'));
      await tester.pumpAndSettle();
      expect(repo.lastRead, isTrue);
      expect(find.text('Follow-up reminder due'), findsNothing);
      expect(find.text('Order delivered'), findsOneWidget);

      // Category filter.
      await tester.tap(find.byTooltip('Category'));
      await tester.pumpAndSettle();
      // Each category option has the icon its notifications use.
      expect(optionIcon('Lead', Icons.person_add_alt_1_outlined), findsOneWidget);
      expect(optionIcon('Dispatch', Icons.local_shipping_outlined), findsOneWidget);
      expect(optionIcon('User', Icons.person_outline_rounded), findsOneWidget);
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Order'));
      await tester.pumpAndSettle();
      expect(repo.lastCategory, 'order');
      // The button now shows the chosen category's icon.
      expect(
        find.descendant(of: find.byTooltip('Category'), matching: find.byIcon(Icons.shopping_bag_outlined)),
        findsOneWidget,
      );

      // Clear all, after confirming.
      await tester.tap(find.byTooltip('Clear All'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Clear All'));
      await tester.pumpAndSettle();
      expect(repo.cleared, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('admins accept a pending credit change', (tester) async {
      final repo = await _pump(tester, const NotificationsScreen());
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Credit Requests'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      expect(repo.resolved, ('n1', 'accept'));
      expect(tester.takeException(), isNull);
    });
  });

  group('website dashboard', () {
    testWidgets('module selector switches the KPIs', (tester) async {
      await _pump(tester, const WebsiteDashboardScreen(), height: 6000);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('All Modules'), findsOneWidget);
      expect(find.text('View Live Website'), findsOneWidget);
      expect(find.text('Total Blogs'), findsOneWidget);
      expect(find.text('Published & draft articles'), findsOneWidget);
      expect(find.text('Total Products'), findsOneWidget);

      Future<void> pick(String module) async {
        await tester.tap(find.text('Module'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(MenuItemButton, module));
        await tester.pumpAndSettle();
      }

      await pick('Products');
      expect(find.text('Catalog Value'), findsOneWidget);
      expect(find.text('₹73,650'), findsOneWidget);
      expect(find.text('Total Blogs'), findsNothing);

      await pick('Blogs');
      expect(find.text('Total Blogs'), findsOneWidget);
      expect(find.text('Active Blogs'), findsOneWidget);
      expect(find.text('Visible on website'), findsOneWidget);

      await pick('Deals of the Day');
      expect(find.text('Deal Products'), findsOneWidget);
      expect(find.text('Deal Value'), findsOneWidget);
      expect(find.text('₹450'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
