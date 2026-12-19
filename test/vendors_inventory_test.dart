import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_item_screen.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_models.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_repository.dart';
import 'package:rpc_builders_supply/features/staff/inventory/inventory_screens.dart';
import 'package:rpc_builders_supply/features/staff/inventory/movement_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_assignment_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_models.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendor_repository.dart';
import 'package:rpc_builders_supply/features/staff/vendors/vendors_screens.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

/// Vendor rows shaped like GET /vendors.
final _vendors = [
  {
    '_id': 'v1',
    'vendorCode': 'VEN-0001',
    'companyName': 'Sri Murugan Traders',
    'vendorName': 'Murugan K',
    'phone': '9876543210',
    'district': 'Erode',
    'pincode': '638001',
    'vendorType': 'Dealer',
    'vendorCategory': 'A-class',
    'status': 'active',
    'rating': 4.4,
    'rpcEmployeeRating': 4.5,
    'customerRating': 4.3,
    'supplyDetails': [
      {
        'category': 'Cement',
        'subcategories': ['OPC'],
        'productNames': ['OPC 53 Grade'],
        'supplyType': 'wholesale',
      },
    ],
  },
  {
    '_id': 'v2',
    'vendorCode': 'VEN-0002',
    'companyName': 'Kongu Steels',
    'vendorName': 'Senthil',
    'phone': '9123456780',
    'district': 'Coimbatore',
    'status': 'blocked',
    'blockDetails': {'reason': 'Quality Issues'},
  },
  {
    '_id': 'v3',
    'vendorCode': 'VEN-0003',
    'companyName': 'New Sand Supply',
    'vendorName': 'Arun',
    'phone': '9000000001',
    'district': 'Salem',
    'status': 'pending',
  },
];

/// Inventory rows shaped like GET /inventory.
final _items = [
  {
    '_id': 'i1',
    'sku': 'CEM-OPC-53',
    'name': 'OPC Cement 53 Grade',
    'inventoryType': 'Inward',
    'category': 'Cement',
    'brand': 'Ramco',
    'unit': 'Bags',
    'stockPoint': 'Main Yard',
    'quantity': 40,
    'minStockLevel': 50,
    'reorderLevel': 80,
    'maxStockLevel': 400,
    'status': 'Low Stock',
  },
  {
    '_id': 'i2',
    'sku': 'TL-MIX-01',
    'name': 'Concrete Mixer',
    'inventoryType': 'Outward',
    'category': 'Machinery',
    'unit': 'Nos',
    'stockPoint': 'Site Store',
    'quantity': 3,
    'status': 'Active',
  },
];

final _movements = [
  {
    '_id': 'm1',
    'inventoryId': 'i1',
    'material': 'OPC Cement 53 Grade',
    'movementType': 'Site Issue / Dispatch',
    'quantity': 20,
    'unit': 'Bags',
    'date': '2026-12-01',
    'reference': 'DC-1001',
    'allocatedTo': 'Site Supervisor',
    'location': 'Perundurai site',
  },
];

class _FakeVendorRepository extends VendorRepository {
  _FakeVendorRepository() : super(ApiClient());

  @override
  Future<List<VendorRecord>> vendors({String? pincode, num? radiusKm}) async =>
      _vendors.map((v) => VendorRecord(Map<String, dynamic>.from(v))).toList();

  @override
  Future<List<VendorMaster>> types() async => [
    VendorMaster({'_id': 't1', 'name': 'Dealer', 'status': 'active'}),
  ];

  @override
  Future<List<VendorMaster>> categories() async => [
    VendorMaster({'_id': 'c1', 'code': 'VC-001', 'name': 'A-class', 'status': 'active'}),
    VendorMaster({'_id': 'c2', 'code': 'VC-002', 'name': 'Premium', 'status': 'inactive'}),
  ];

  @override
  Future<VendorRecord> vendor(String id) async => VendorRecord({
    ...Map<String, dynamic>.from(_vendors.first),
    'dob': '1980-12-12',
    'reviews': _reviews,
    'assignedOrders': [
      {
        '_id': 'o1',
        'orderNumber': 'ORD-0042',
        'customer': 'Ramesh Kumar',
        'product': 'OPC 53 Grade',
        'status': 'dispatched',
      },
    ],
    'completedOrders': const [],
    'vehicles': [
      {'vehicleNumber': 'TN 33 AB 1234', 'vehicleType': 'Tipper 10 Wheeler', 'vehicleCapacity': '10 Tons'},
    ],
    'documents': [
      {'name': 'GST certificate.pdf', 'url': 'https://example.com/gst.pdf', 'fileType': 'pdf', 'size': 20480},
    ],
  });

  @override
  Future<Json> vendorOrders(String id) async => {'assignedOrders': const [], 'completedOrders': const []};

  @override
  Future<Json> rateNegotiations(String id) async => {
    'negotiations': [
      {
        'id': 'n1',
        'sourceType': 'RFQ',
        'sourceNumber': 'RFQ-0009',
        'productName': 'OPC 53 Grade',
        'originalVendorRate': 390,
        'proposedRate': 370,
        'finalNegotiatedRate': 375,
        'status': 'accepted',
      },
    ],
    'counts': {'total': 1, 'accepted': 1, 'pending': 0, 'rejected': 0},
  };

  @override
  Future<List<VendorReview>> reviews({String? vendorId}) async => _reviews.map(VendorReview.new).toList();

  @override
  Future<String> nextVendorCode() async => 'VEN-0004';

  @override
  Future<List<Json>> productCategories() async => [
    {
      'name': 'Cement',
      'subcategories': [
        {'name': 'OPC'},
      ],
    },
  ];

  @override
  Future<List<Json>> products() async => [
    {
      'productName': 'OPC 53 Grade',
      'productCategory': 'Cement',
      'subCategory': 'OPC',
      'wholesaleStockLimit': 100,
    },
  ];

  @override
  Future<List<String>> taluks({String? district}) async => ['Erode', 'Perundurai'];

  @override
  Future<List<Json>> activeCustomers() async => const [];

  @override
  Future<List<DistrictAssignment>> districtAssignments() async => [
    DistrictAssignment({
      'district': 'Erode',
      'vendorCount': 1,
      'assignedUser': {'_id': 'u1', 'fullName': 'Super Admin'},
      'categoryAssignments': [
        {
          'category': 'Cement',
          'vendorCount': 1,
          'vendors': [
            {'_id': 'v1', 'companyName': 'Sri Murugan Traders', 'phone': '9876543210', 'status': 'active'},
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

final _reviews = <Json>[
  {
    '_id': 'r1',
    'vendorId': 'v1',
    'vendorName': 'Sri Murugan Traders',
    'ratingSource': 'rpc_employee',
    'rating': 5,
    'comment': 'On-time delivery and good quality.',
    'reviewer': {'name': 'Super Admin', 'role': 'SuperAdmin'},
    'createdAt': '2026-12-02T10:00:00.000Z',
  },
  {
    '_id': 'r2',
    'vendorId': 'v1',
    'vendorName': 'Sri Murugan Traders',
    'ratingSource': 'customer',
    'rating': 2,
    'customerName': 'Ramesh Kumar',
    'comment': 'Bags were damaged.',
    'isComplaint': true,
    'createdAt': '2026-12-03T10:00:00.000Z',
  },
];

class _FakeInventoryRepository extends InventoryRepository {
  _FakeInventoryRepository() : super(ApiClient());

  @override
  Future<List<StockItem>> items() async =>
      _items.map((i) => StockItem(Map<String, dynamic>.from(i))).toList();

  @override
  Future<StockItem> item(String id) async => StockItem(
    Map<String, dynamic>.from(_items.firstWhere((i) => i['_id'] == id, orElse: () => _items.first)),
  );

  @override
  Future<List<StockMovement>> movements({String? inventoryId, String? movementType}) async =>
      _movements.map((m) => StockMovement(Map<String, dynamic>.from(m))).toList();

  @override
  Future<List<InventoryCategory>> categories() async => [
    InventoryCategory({
      '_id': 'ic1',
      'name': 'Cement',
      'subcategories': [
        {'name': 'OPC'},
      ],
    }),
  ];

  @override
  Future<List<String>> brands() async => ['Ramco', 'UltraTech'];

  @override
  Future<List<String>> stockPoints() async => ['Main Yard', 'Site Store'];

  @override
  Future<List<String>> units() async => ['Bags', 'Nos'];

  @override
  Future<List<(num, String)>> gstRates() async => defaultGstRates;
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 2.6;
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
        Provider<ApiClient>.value(value: ApiClient()),
        Provider<VendorRepository>.value(value: _FakeVendorRepository()),
        Provider<InventoryRepository>.value(value: _FakeInventoryRepository()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('vendor list shows directory cards, hides pending applications, and lists them on their tab', (
    tester,
  ) async {
    await _pump(tester, const VendorsScreen());

    expect(find.text('Sri Murugan Traders'), findsOneWidget);
    expect(find.text('Kongu Steels'), findsOneWidget);
    // "All" excludes pending applications, like Vendors.jsx.
    expect(find.text('New Sand Supply'), findsNothing);
    expect(find.text('Add Vendor'), findsOneWidget);

    // The three d5 tabs scroll on a phone: bring "Vendor Applications" into view.
    await tester.ensureVisible(find.text('Vendor Applications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vendor Applications'));
    await tester.pumpAndSettle();
    expect(find.text('New Sand Supply'), findsOneWidget);
    expect(find.text('Pending Review'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inventory list shows items with stock levels and the movements tab', (tester) async {
    await _pump(tester, const InventoryScreen());

    expect(find.text('OPC Cement 53 Grade'), findsOneWidget);
    expect(find.text('Concrete Mixer'), findsOneWidget);
    expect(find.text('TOTAL ITEMS'), findsOneWidget); // CrmKpi uppercases, like the web KPI cards
    expect(find.text('Low'), findsOneWidget); // 40 ≤ min 50
    expect(find.text('Create Inventory'), findsOneWidget);

    await tester.tap(find.text('Stocks'));
    await tester.pumpAndSettle();
    expect(find.textContaining('DC-1001'), findsOneWidget);
    expect(find.text('Record Stock Movement'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Smoke tests: every other screen renders its sample data without layout errors.
  final screens = <String, (Widget, String)>{
    'vendor detail': (const VendorDetailScreen(vendorId: 'v1'), 'Weighted Rating'),
    'vendor dashboard': (const VendorDashboardScreen(), 'Vendors Summary'),
    'vendor form': (const VendorFormScreen(), 'VEN-0004'),
    'vendor edit form': (const VendorFormScreen(vendorId: 'v1'), 'Save Changes'),
    'vendor assignments': (const VendorAssignmentScreen(), 'Erode'),
    'inventory item': (const InventoryItemScreen(itemId: 'i1'), 'Current Balance'),
    'inventory form': (const InventoryFormScreen(itemId: 'i1'), 'Update Inventory'),
    'movement form': (const MovementFormScreen(itemId: 'i1', type: 'Purchase Inward'), 'Record Movement'),
    'inventory dashboard': (const InventoryDashboardScreen(), 'Asset Capital Allocation by Category'),
  };
  for (final MapEntry(key: name, value: (screen, text)) in screens.entries) {
    testWidgets('$name renders', (tester) async {
      await _pump(tester, screen);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining(text), findsWidgets, reason: name);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('vendor form steps through every section', (tester) async {
    await _pump(tester, const VendorFormScreen(vendorId: 'v1'));
    for (final step in [
      'Commercial Terms, Status & Reference',
      'Primary / Head Office Address',
      'Supply line 1',
      'Vehicle 1',
      'Upload Documents',
    ]) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text(step), findsOneWidget, reason: step);
      expect(tester.takeException(), isNull, reason: step);
    }
    expect(find.text('GST certificate.pdf'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
  });
}
