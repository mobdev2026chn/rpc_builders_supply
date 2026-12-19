import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/rfq_form_logic.dart';
import 'package:rpc_builders_supply/features/staff/crm/rfq_form_screen.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

// The live web Create Customer RFQ page (n4): carts, vendor matching,
// calling-sheet quotes, record prefill and the POST /rfqs body.

final _vendors = <Json>[
  {
    '_id': 'aaaaaaaaaaaaaaaaaaaaaaa1',
    'companyName': 'Kovai Cement Depot',
    'phone': '9000000001',
    'district': 'Coimbatore',
    'vendorType': 'Distributor',
    'productCategory': 'Cement',
  },
  {
    '_id': 'aaaaaaaaaaaaaaaaaaaaaaa2',
    'companyName': 'Chennai Steels',
    'phone': '9000000002',
    'district': 'Chennai',
    'supplyDetails': [
      {
        'category': 'Steel',
        'productNames': ['TMT Bar'],
      },
    ],
  },
  {
    '_id': 'aaaaaaaaaaaaaaaaaaaaaaa3',
    'companyName': 'Agro Sand',
    'district': 'Erode',
    'stockPoints': [
      {'district': 'Coimbatore'},
    ],
  },
];

class _FakeRepo extends CrmRecordsRepository {
  _FakeRepo() : super(ApiClient());

  Json? created;

  @override
  Future<List<Json>> rfqUnitMasters() async => [];

  @override
  Future<List<Json>> rfqGstRateMasters() async => [];

  @override
  Future<List<StaffOption>> staffOptions() async => [
    StaffOption({
      '_id': 'u1',
      'fullName': 'Priya Sales',
      'district': 'Coimbatore',
      'assignedVendors': ['v1', 'v2'],
    }),
    StaffOption({'_id': 'u2', 'fullName': 'Vendor User', 'userType': 'vendor'}),
  ];

  @override
  Future<List<ProductOption>> products() async => [
    ProductOption({'_id': 'p1', 'productName': 'OPC 53', 'category': 'Cement', 'price': 400, 'unit': 'Bags'}),
  ];

  @override
  Future<List<VendorOption>> vendors({String? pincode}) async => _vendors.map(VendorOption.new).toList();

  @override
  Future<List<Json>> savedDeliveryAddresses(Map<String, dynamic> query) async => [];

  @override
  Future<Json> createRfq(Json body) async {
    created = body;
    return {
      'rfq': {'rfqNumber': 'RFQ-0100'},
    };
  }
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('the form opens with two carts and items group into carts in order', () {
    final items = rfqInitialItems();
    expect(items, hasLength(2));
    expect(rfqCarts(items), hasLength(2));
    final first = items.first.cartId;
    final added = rfqAddProductToCart(items, first);
    expect(items.indexOf(added), 1, reason: 'inserted after the cart\'s last item');
    final carts = rfqCarts(items);
    expect(carts.map((c) => c.items.length), [2, 1]);
    expect(carts.first.flat, [0, 1]);
    expect(rfqRemoveItem([RfqFormItem()], 0), 'An RFQ requires at least one product / material line item.');
    expect(
      rfqRemoveCart([RfqFormItem(), RfqFormItem(cartId: 'x')]..removeLast(), 'x'),
      'An RFQ requires at least one cart.',
    );
  });

  test('line, cart and form totals follow the web formulas', () {
    final items = rfqInitialItems();
    items[0]
      ..quantity = 3
      ..price = 333.33;
    rfqRecalc(items[0]);
    items[1]
      ..quantity = 1.5
      ..price = 100
      ..gstPercent = 5;
    rfqRecalc(items[1]);
    expect(items[0].gstAmount, 180);
    expect(items[0].itemTotal, 1179.99);
    expect(rfqCarts(items).first.totalWithGst, 1179.99);
    expect(rfqSubtotal(items), closeTo(1149.99, 1e-9));
    expect(rfqTotalGst(items), closeTo(187.5, 1e-9));
    expect(rfqTotalQuantity(items), 4.5);
    expect(rfqMoney(1234.5), '₹1,234.5');
    expect(rfqMoney(null), '—');
  });

  test('vendor matching: location, product, modes, sorting and labels', () {
    expect(rfqVendorServesLocation(_vendors[2], 'coimbatore'), isTrue, reason: 'stock point district');
    expect(rfqVendorServesLocation(_vendors[1], 'Coimbatore'), isFalse);
    expect(rfqVendorMatchesProduct(_vendors[0], 'Cements', ''), isTrue, reason: 'trailing s ignored');
    expect(rfqVendorMatchesProduct(_vendors[1], '', 'tmt bar'), isTrue);
    expect(rfqVendorMatchesProduct(_vendors[2], '', ''), isTrue);
    expect(rfqVendorSelectable({'status': 'Pending_Approval'}), isFalse);
    expect(rfqVendorSelectable(const {}), isTrue);

    final items = [RfqFormItem()..category = 'Cement'];
    var view = rfqCartVendors(
      cart: rfqCarts(items).first,
      vendors: _vendors,
      pinVendors: const {},
      pincode: '',
      location: 'Coimbatore',
    );
    expect(view.label, 'Coimbatore');
    expect(view.mode, 'matched');
    expect(view.matched.map(rfqVendorId), ['aaaaaaaaaaaaaaaaaaaaaaa1']);
    expect(view.byLocation, hasLength(2));
    expect(view.shown, hasLength(1));
    expect(view.showNotice, isFalse);
    expect(view.optionLabel(_vendors[0]), '🎯 Kovai Cement Depot - Coimbatore');
    expect(view.placeholder, 'Select matching vendor for Coimbatore');

    rfqSetCartFilter(items, items.first.cartId, 'all');
    final pin = {
      'aaaaaaaaaaaaaaaaaaaaaaa2': {
        ..._vendors[1],
        'deliveredToPincode': {'orders': 2},
      },
    };
    view = rfqCartVendors(
      cart: rfqCarts(items).first,
      vendors: rfqMergeVendors(_vendors, pin),
      pinVendors: pin,
      pincode: '600001',
      location: 'Coimbatore',
    );
    expect(view.label, 'Pincode 600001');
    expect(view.matched, isEmpty);
    expect(view.showNotice, isTrue);
    expect(view.shown.map(rfqVendorId).first, 'aaaaaaaaaaaaaaaaaaaaaaa2', reason: 'served pincode sorts first');
    expect(view.optionLabel(_vendors[1]), startsWith('📍 '));
    expect(view.optionLabel(const {'_id': 'z'}), '🏪 Vendor');
  });

  test('Account Company: per-cart setter, carried to new products, cleared', () {
    final items = rfqInitialItems(1);
    final cart = items.first.cartId;
    rfqSetCartAccountCompany(items, cart, {'_id': 'x1', 'companyName': 'RPC Traders'});
    final added = rfqAddProductToCart(items, cart);
    expect((added.accountCompanyId, added.accountCompanyName), ('x1', 'RPC Traders'));
    expect(rfqAccountCompanyLabel(const {}), 'Company');
    rfqSetCartAccountCompany(items, cart, null);
    expect(items.every((e) => e.accountCompanyId.isEmpty && e.accountCompanyName.isEmpty), isTrue);
    expect(rfqCartsError(items), 'Please select an Account Company for Cart #1.');
  });

  test('cart vendor, calling-sheet quotes and Assign Lowest Rate', () {
    final items = rfqInitialItems(1);
    final cart = items.first.cartId;
    rfqAddProductToCart(items, cart);
    rfqUpdateQuote(items, 0, _vendors[0], rate: 410);
    rfqUpdateQuote(items, 0, _vendors[1], rate: 390);
    rfqUpdateQuote(items, 0, _vendors[1], notes: 'Delivery in 2 days');
    expect(items[0].vendorQuotations, hasLength(2));
    expect(items[0].vendorQuotations[1]['rate'], 390, reason: 'a null rate keeps the old one');
    expect(items[0].vendorQuotations[1]['notes'], 'Delivery in 2 days');
    expect(rfqLowestQuote(items[0])!['vendorName'], 'Chennai Steels');

    final (warning, toast) = rfqAssignLowest(items, cart, _vendors);
    expect(warning, isNull);
    expect(toast, 'Assigned "Chennai Steels" to this cart.');
    expect(items.map((e) => e.vendorId), everyElement('aaaaaaaaaaaaaaaaaaaaaaa2'));
    expect(items[0].negotiatedPrice, 390);
    expect(items[1].negotiatedPrice, isNull, reason: 'U only prices the cart\'s first item');
    expect(items[0].vendorQuotations.where((q) => q['isSelected'] == true), hasLength(1));
    expect(rfqAssignLowest(rfqInitialItems(1), 'none', _vendors), (null, null));

    rfqSetCartPurchaseRate(items, cart, 380);
    expect(items.map((e) => e.negotiatedPrice), [380, 380]);
    rfqSelectCartVendor(items, cart, null);
    expect(items.map((e) => e.vendorId), everyElement(''));
  });

  test('catalogue products: mapping, same-cart exclusion and clearing', () {
    final p = RfqFormProduct.fromJson({
      '_id': 'p1',
      'productName': 'OPC 53',
      'category': {'name': 'Cement'},
      'originalRate': 0,
      'price': 450,
      'pricingUnit': 'Bags',
      'brand': 'UltraTech',
      'specsSummary': '53 Grade',
    });
    expect(p.price, 0, reason: 'originalRate ?? price keeps a 0 originalRate');
    expect(p.category, 'Cement');
    expect(p.unit, 'Bags');
    expect(p.label, 'OPC 53 (UltraTech) — ₹0/Bags');
    expect(RfqFormProduct.fromJson({'name': 'Sand', 'category': null, 'productCategory': 'Agg'}).category, '');

    final items = rfqInitialItems(1);
    rfqAddProductToCart(items, items.first.cartId);
    rfqApplyProduct(items[0], p);
    expect(items[0].specs, '53 Grade');
    expect(rfqProductOptions([p], items, 1), isEmpty);
    expect(rfqProductOptions([p], items, 0), hasLength(1));
    rfqApplyProduct(items[0], null);
    expect(items[0].name, '');
    expect(items[0].productId, '');
  });

  test('record prefill: fields, address format, assignee and saved-address params', () {
    final customer = {
      '_id': 'c1',
      'customerId': 'CUST-0001',
      'name': 'Ramesh',
      'mobile': '9876543210',
      'district': 'coimbatore',
      'address': '12 Main Road, 641001',
      'assignedTo': 'priya sales',
    };
    final f = rfqRecordFields('customer', customer);
    expect(f['location'], 'Coimbatore');
    expect(f['pincode'], '641001');
    expect(f['permanentAddress'], '12 Main Road, Coimbatore, Tamil Nadu - 641001');
    expect(f['customerType'], '');
    expect(rfqRecordOptionLabel('customer', customer), 'Ramesh (9876543210) — CUST-0001');
    expect(rfqLinkedLabel('company', {'name': 'Apex'}), 'Linked Company: Apex (CMP)');

    final company = rfqRecordFields('company', {'name': 'Apex', 'gst': 'X', 'gstin': '33AAA', 'city': 'Chennai'});
    expect(company['gst'], '33AAA');
    expect(company['customerType'], 'Company');
    expect(company['company'], 'Apex');

    final staff = [
      {'_id': 'u1', 'fullName': 'Priya Sales'},
    ];
    expect(rfqResolveAssignee(customer, staff), ('u1', 'Priya Sales'));
    expect(rfqResolveAssignee({'assignedTo': 'agent:Suresh'}, staff), isNull);
    expect(
      rfqResolveAssignee(
        {'assignedTo': 'aaaaaaaaaaaaaaaaaaaaaaaa', 'assignedToName': 'Old Staff'},
        staff,
        idField: 'assignedTo',
        nameFields: const ['assignedToName', 'assignedToEmail'],
      ),
      ('aaaaaaaaaaaaaaaaaaaaaaaa', 'Old Staff'),
    );

    expect(rfqSavedAddressQuery('customer', customer, ''), {
      'sourceType': 'customer',
      'customerId': 'CUST-0001',
      'phone': '9876543210',
    });
    expect(rfqSavedAddressQuery('lead', null, '98 76'), isNull);
    expect(rfqSavedAddressQuery('lead', null, '98765 43'), {'sourceType': 'lead', 'phone': '98765 43'});

    expect(
      rfqStaffList([
        {'_id': 'a', 'isActive': false},
        {'_id': 'b', 'userType': 'vendor'},
        {
          '_id': 'c',
          'fullName': 'Kumar',
          'location': 'Salem',
          'assignedVendors': ['x'],
        },
      ], const []).map(rfqStaffLabel),
      ['Kumar (Salem) • 1 Vendor(s)'],
    );
  });

  test('POST /rfqs body mirrors the web onFinish payload', () {
    final items = rfqInitialItems();
    items[0]
      ..name = ' OPC 53 '
      ..price = 400
      ..quantity = 10
      ..vendorId = 'aaaaaaaaaaaaaaaaaaaaaaa1'
      ..vendorName = 'Kovai Cement Depot';
    rfqRecalc(items[0]);
    items[1].name = 'Sand';
    expect(rfqItemsError(items), 'Please select an Account Company for Cart #1.');
    rfqSetCartAccountCompany(items, items[0].cartId, {'_id': '${'b' * 23}1', 'companyName': 'RPC Traders '});
    rfqSetCartAccountCompany(items, items[1].cartId, {'id': 'ac2', 'name': 'Second Co'});
    expect(rfqItemsError(items), 'Please select a Registered Vendor for Cart #2.');
    items[1].vendorId = 'v2';
    expect(rfqItemsError(items), isNull);
    final body = rfqCreatePayload(
      v: const RfqFormValues(
        customerName: 'Apex ',
        phone: '9876543210',
        exactDeliveryAddress: 'Site 4',
        pincode: '641001',
        gst: '33aaa',
        assignedTo: 'Priya Sales',
        assignedToUser: 'u1',
      ),
      items: items,
      intake: 'company',
      status: 'existing',
      record: {'_id': 'co1', 'companyId': 'COMP-0001', 'name': 'Apex Builders'},
    );
    expect(body['location'], 'Tamil Nadu');
    expect(body['deliveryPincode'], '641001');
    expect(body['customerType'], 'Company');
    expect(body['company'], 'Apex Builders');
    expect(body['companyName'], 'Apex');
    expect(body['gst'], '33AAA');
    expect(body['companyId'], 'COMP-0001');
    expect(body['companyRef'], 'co1');
    expect(body.containsKey('customerId'), isFalse);
    expect(body.containsKey('password'), isFalse);
    final lines = asJsonList(body['items']);
    expect(lines.map((e) => e['cartNumber']), [1, 2]);
    expect(lines[0]['vendor'], 'aaaaaaaaaaaaaaaaaaaaaaa1');
    expect(lines[0]['gstAmount'], 720);
    expect(lines[1]['category'], 'General Material');
    expect(lines[1].containsKey('vendor'), isFalse);
    expect(lines[0]['accountCompanyId'], '${'b' * 23}1');
    expect(lines[0]['accountCompanyName'], 'RPC Traders');
    expect(lines[1].containsKey('accountCompanyId'), isFalse);
    expect(lines[1]['accountCompanyName'], 'Second Co');
    expect(body['subtotal'], 4000);
    expect(body['grandTotal'], 4720);

    items[1].quantity = null;
    expect(rfqItemsError(items), 'Please enter a valid quantity greater than 0 for all items in the materials list.');
    items[1].name = '';
    expect(rfqItemsError(items), 'Please specify a product / material name for each row in the materials list.');
    expect(
      rfqCreatedToast({
        'customerCreated': true,
        'userCreated': true,
        'rfq': {'rfqNumber': 'R1'},
      }),
      'Customer profile & portal account created! RFQ #R1 registered.',
    );
    expect(
      rfqSuccessRefs('customer', {
        'rfq': {'rfqNumber': 'R1', 'customerId': 'CUST-9'},
      }, null),
      'RFQ: R1 · Customer: CUST-9',
    );
  });

  testWidgets('the screen renders the web sections, carts and submit checks', (tester) async {
    tester.view.physicalSize = const Size(1080, 16000);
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
        child: MaterialApp(theme: AppTheme.panel(dark: false), home: const RfqFormScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Customer Details'), findsOneWidget);
    expect(find.text('Quotation Parameters'), findsOneWidget);
    expect(find.text('Requested Materials & Products'), findsOneWidget);
    expect(find.text('2 Carts · 2 Products'), findsOneWidget);
    expect(find.text('Cart #1'), findsOneWidget);
    expect(find.text('Cart #2'), findsOneWidget);
    expect(find.text('Add another cart'), findsOneWidget);
    expect(find.text('Each product cart creates an individual order'), findsOneWidget);

    await tester.tap(find.text('Submit RFQ'));
    await tester.pump();
    expect(find.text('Please select a customer from the database'), findsOneWidget);
    expect(find.text('Please select assigned staff'), findsOneWidget);
    expect(find.text('District / Location is required'), findsOneWidget);
    expect(find.text('Delivery pincode is required'), findsOneWidget);
    expect(repo.created, isNull);

    await tester.tap(find.text('Add another cart'));
    await tester.pump();
    expect(find.text('3 Carts · 3 Products'), findsOneWidget);
  });
}
