import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/order.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/features/staff/orders/dispatch_form.dart';
import 'package:rpc_builders_supply/features/staff/orders/dispatch_logic.dart';
import 'package:rpc_builders_supply/features/staff/orders/dispatch_order_details.dart';
import 'package:rpc_builders_supply/features/staff/orders/dispatch_screens.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_models.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_tracking_screen.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_repository.dart';
import 'package:rpc_builders_supply/features/staff/orders/tracking_logic.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

// Dispatch Manager (web F1e) and Order Tracking (web G1e) parity: delivery
// charge / distance helpers, vendor scope, search keys, KPI sets, row actions,
// the dispatch form prefill + API bodies, tracking rows and the order details.

final _orders = <Json>[
  {
    '_id': 'o1',
    'orderNumber': 'ORD-1',
    'status': 'Move to Dispatch',
    'customer': 'Ramesh Kumar',
    'customerPhone': '+91 98765 43210',
    'product': 'OPC Cement',
    'quantity': '100 Bags',
    'deliveryLocation': 'Coimbatore',
    'totalAmount': 50000,
    'deliveryVendor': 'Kovai Transports',
    'deliveryPersonPhone': '9123456789',
    'fromAddress': 'Erode',
    'items': [
      {'name': 'OPC Cement', 'quantity': 100, 'price': 400, 'gstPercent': 18},
    ],
  },
  {
    '_id': 'o2',
    'soNumber': 'SO-2',
    'status': 'moved to dispatch',
    'customerName': 'Anand Builders',
    'product': 'M-Sand',
    'deliveryLocation': 'Salem',
    'totalAmount': 8000,
    'deliveryVendor': 'Salem Logistics',
  },
  {'_id': 'o3', 'orderNumber': 'ORD-3', 'status': 'Confirmed', 'customer': 'Priya', 'totalAmount': 100},
];

final _dispatches = <Json>[
  {
    '_id': 'd1',
    'orderNumber': 'ORD-9',
    'orderId': 'o9',
    'customer': 'Gopal Traders',
    'material': 'TMT Steel',
    'vehicleNumber': 'TN 38 AB 1234',
    'vendorName': 'Kovai Transports',
    'vendorType': 'distributor',
    'charges': 1500,
    'km': '45 KM',
    'mobileNumber': '9000000001',
    'deliveryPersonName': 'Ravi',
    'deliveryPersonPhone': '9000000002',
    'dispatchDate': '2026-12-01',
    'status': 'Dispatched',
  },
  {
    '_id': 'd2',
    'orderNumber': 'ORD-8',
    'customer': 'Siva',
    'vendorName': 'Salem Logistics',
    'status': 'Out for Delivery',
  },
  {'_id': 'd3', 'orderNumber': 'ORD-7', 'customer': 'Kannan', 'status': 'Delivered'},
];

final _vendors = <Json>[
  {
    '_id': 'v1',
    'companyName': 'Kovai Transports',
    'district': 'Coimbatore',
    'address': 'Ukkadam',
    'state': 'Tamil Nadu',
    'phone': '+91 90000 11111',
    'vendorType': 'transporter',
    'vehicleNumber': 'TN 66 Z 1',
    'status': 'active',
  },
  {'_id': 'v2', 'companyName': 'Salem Logistics', 'city': 'Salem', 'status': 'active'},
  {'_id': 'v3', 'companyName': 'Blocked Co', 'status': 'blocked'},
];

class _FakeRepo extends OrdersRepository {
  _FakeRepo() : super(ApiClient());

  final calls = <(String, String, Json)>[];

  @override
  Future<List<Order>> orders() async => _orders.map(Order.new).toList();

  @override
  Future<List<DispatchRecord>> dispatches() async => _dispatches.map(DispatchRecord.new).toList();

  @override
  Future<List<VendorOption>> vendorsForSelection() async => _vendors.map(VendorOption.new).toList();

  @override
  Future<String?> calculateDistance(String from, String to) async => '61 KM';

  @override
  Future<String> updateOrderStatus(String id, Json body) async {
    calls.add(('status', id, body));
    return 'ok';
  }

  @override
  Future<void> createDispatch(Json body) async => calls.add(('create', '', body));

  @override
  Future<void> updateDispatch(String id, Json body) async => calls.add(('update', id, body));
}

class _FakeCrm extends CrmRecordsRepository {
  _FakeCrm() : super(ApiClient());
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home, {_FakeRepo? repo, Json? user}) async {
  tester.view.physicalSize = const Size(1080, 5200);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  final auth = _FakeAuth();
  await auth.debugSignInForTest(
    user ??
        {
          '_id': 'u1',
          'fullName': 'Super Admin',
          'email': 'superadmin@rpcbuilders.com',
          'roleName': 'SuperAdmin',
        },
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<ApiClient>.value(value: ApiClient()),
        Provider<OrdersRepository>.value(value: repo ?? _FakeRepo()),
        Provider<CrmRecordsRepository>.value(value: _FakeCrm()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('helpers', () {
    test('initial delivery charge follows the web priority (h6)', () {
      expect(initialDeliveryCharge({'deliveryCharge': 900, 'charges': 50}), 900);
      expect(initialDeliveryCharge({'deliveryCharge': 0, 'dispatchDetails': {'charges': '700'}}), 700);
      expect(initialDeliveryCharge({'transportCharge': 650, 'negotiatedPrice': 1}), 650);
      expect(
        initialDeliveryCharge({
          'deliveryVendor': 'Kovai',
          'vendorQuotations': [
            {'vendorName': 'Other', 'amount': 100, 'isSelected': true},
            {'vendorName': 'kovai', 'rate': 1200},
          ],
        }),
        1200,
      );
      expect(
        initialDeliveryCharge({
          'vendorQuotations': [
            {'vendorName': 'Other', 'amount': 300, 'isSelected': true},
          ],
        }),
        300,
      );
      expect(
        initialDeliveryCharge({
          'items': [
            {'negotiatedPrice': 200},
            {'negotiatedPrice': '50'},
          ],
        }),
        250,
      );
      expect(initialDeliveryCharge({}), 0);
    });

    test('distance estimate mirrors Gy / Uy', () {
      expect(estimateKm('', ''), '20 KM');
      expect(estimateKm('', 'Some village'), '25 KM');
      expect(estimateKm('Erode', ''), '1 KM');
      final km = roadEstimateKm(11.0168, 76.9558, 11.341, 77.7172)!;
      expect(km, inInclusiveRange(100, 125));
      expect(estimateKm('Coimbatore yard', 'Erode site'), '$km KM');
      expect(estimateKm('Plot A', 'plot a'), '5 KM');
      expect(estimateKm('Plot A', 'Plot B'), '25 KM');
      expect(parseCoordinates('11.3410, 77.7172'), (11.341, 77.7172));
      expect(estimateKm('11.341, 77.7172', '11.3411, 77.7173'), '8 KM');
    });

    test('products come from noOfProducts, item names or the product (Bt)', () {
      expect(
        dispatchProducts([
          {
            'noOfProducts': ['A', 'B'],
          },
          {
            'items': [
              {'name': 'B'},
              {'name': 'C'},
            ],
          },
          {'material': 'D'},
        ]),
        ['A', 'B', 'C', 'D'],
      );
      expect(dispatchMaxDeliveryCharge(const []), isNull);
      expect(dispatchMaxDeliveryCharge([{'totalAmount': 129.8}]), 129.8);
      expect(dispatchMaxDeliveryCharge([{'sellingPrice': 100.4}, {'subtotal': 29.4}]), 129.8);
      expect(dispatchMaxDeliveryCharge([{'totalAmount': 0}]), 0);
    });
  });

  group('scope, search and KPIs', () {
    test('a vendor login only sees its own deliveries; admins and dispatch see all', () {
      final vendorUser = DispatchViewer(
        user: {'_id': 'u9', 'fullName': 'Kovai Transports', 'roleName': 'Vendor'},
        isSuperAdmin: false,
      );
      expect(vendorUser.isVendor, isTrue);
      expect(vendorUser.seesAll, isFalse);
      final mine = scopeDispatchOrders(_orders, vendorUser, _vendors);
      expect(mine.map((o) => o['_id']), ['o1']);
      expect(scopeDispatchRecords(_dispatches, vendorUser, _vendors).map((d) => d['_id']), ['d1']);

      // Linked through the vendor's assignedToUser.
      final assigned = DispatchViewer(user: {'_id': 'u7', 'fullName': 'Mani', 'vendorId': 'x'}, isSuperAdmin: false);
      final vendors = [
        ..._vendors,
        {'_id': 'v2', 'companyName': 'Salem Logistics', 'assignedToUser': 'u7'},
      ];
      expect(scopeDispatchOrders(_orders, assigned, vendors).map((o) => o['_id']), ['o2']);

      for (final role in ['Dispatch Manager', 'admin', 'Sales Executive']) {
        final v = DispatchViewer(user: {'_id': 'u1', 'roleName': role}, isSuperAdmin: false);
        expect(scopeDispatchOrders(_orders, v, _vendors).length, 3, reason: role);
      }
    });

    test('search keys follow the web tabs', () {
      final o2 = {..._orders[1], 'orderNumber': orderNumberOf(_orders[1])};
      expect(pendingMatches(o2, 'so-2'), isTrue);
      expect(pendingMatches(o2, 'anand'), isTrue);
      expect(pendingMatches(o2, 'salem'), isTrue); // deliveryLocation
      expect(pendingMatches(o2, 'logistics'), isFalse); // vendor is not searched
      expect(recordMatches(_dispatches[0], 'tn 38'), isTrue);
      expect(recordMatches(_dispatches[0], 'kovai'), isTrue);
      expect(recordMatches(_dispatches[2], 'customer'), isFalse);
      expect(recordMatches(_dispatches[1], 'out for'), isTrue);
    });

    test('KPI counts, row actions and status moves', () {
      final counts = DispatchCounts(_orders.where(isPendingDispatch).toList(), _dispatches);
      expect([counts.pending, counts.dispatched, counts.outForDelivery, counts.delivered, counts.total], [
        2,
        2,
        1,
        1,
        3,
      ]);

      final dispatched = RecordActions(_dispatches[0], canUpdate: true, canDelete: false);
      expect([dispatched.outForDelivery, dispatched.markDelivered, dispatched.edit], [true, false, true]);
      expect(dispatched.statusOptions, ['Dispatched', 'Out for Delivery']);
      final ofd = RecordActions(_dispatches[1], canUpdate: true, canDelete: true);
      expect([ofd.outForDelivery, ofd.markDelivered, ofd.edit, ofd.delete], [false, true, true, true]);
      final delivered = RecordActions(_dispatches[2], canUpdate: true, canDelete: false);
      expect(delivered.edit, isFalse);
      expect(RecordActions(_dispatches[0], canUpdate: false, canDelete: false).viewOnly, isTrue);

      expect(dispatchMoveFor(_dispatches[2], 'Out for Delivery'), DispatchMove.sealed);
      expect(dispatchMoveFor({'status': 'In Transit'}, 'Out for Delivery'), DispatchMove.notYetDispatched);
      expect(dispatchMoveFor({'status': 'Dispatch Queue'}, 'Dispatched'), DispatchMove.openDispatchForm);
      expect(dispatchMoveFor(_dispatches[1], 'Delivered'), DispatchMove.uploadProof);
      expect(dispatchMoveFor(_dispatches[0], 'Out for Delivery'), DispatchMove.update);
    });
  });

  group('dispatch form', () {
    test('prefill follows Vt / Ht and the negotiation list follows Ft', () {
      final single = DispatchPrefill.single({..._orders[0]});
      expect(single.vendorName, 'Kovai Transports');
      expect(single.vendorType, 'distributor');
      expect(single.location, 'Coimbatore');
      expect(single.mobileNumber, '9876543210');
      expect(single.personPhone, '9123456789');
      expect(single.products, ['OPC Cement']);
      expect(single.km, estimateKm('Erode', 'Coimbatore'));

      final bulk = DispatchPrefill.bulk([
        {..._orders[0]},
        {..._orders[1]},
      ]);
      expect(bulk.location, 'Coimbatore / Salem');
      expect(bulk.personPhone, '');
      expect(bulk.products, ['OPC Cement', 'M-Sand']);

      final rows = buildNegotiationRows({
        ..._orders[0],
        'deliveryCharge': 800,
        'vendorQuotations': [
          {'vendorId': 'v2', 'vendorName': 'Salem Logistics', 'amount': 950},
        ],
      }, _vendors);
      expect(rows.map((r) => r.vendorName), ['Kovai Transports', 'Salem Logistics']);
      expect(rows[0].isSelected, isTrue);
      expect(rows[0].amount, 800);
      expect(rows[1].amount, 950);
      expect(rows[1].isSelected, isFalse);
      expect(rows[0].phone, '+91 90000 11111');
      final quotes = quotationsFromRows(rows, rows[1]);
      expect(quotes.map((q) => (q['vendorName'], q['isSelected'])), [
        ('Kovai Transports', false),
        ('Salem Logistics', true),
      ]);
    });

    test('Dispatch Manager bodies match the web submit', () {
      final v = DispatchValues(
        vendorName: 'Kovai Transports',
        vendorId: 'v1',
        vendorType: 'transporter',
        vehicleNumber: 'tn 66 z 1',
        fromAddress: 'Ukkadam',
        location: 'Coimbatore',
        km: '61 KM',
        mobileNumber: '9000011111',
        charges: 800,
        personName: 'Ravi',
        personPhone: '9000000002',
        comments: '',
        products: const ['OPC Cement'],
        quotes: const [],
      );
      final status = v.managerStatusBody(orderNumber: 'ORD-1');
      expect(status['status'], 'Dispatched');
      expect(status.containsKey('userRole'), isFalse);
      expect(status['deliveryVendor'], 'Kovai Transports');
      expect(asJson(status['dispatchDetails'])['agentRole'], 'Supplier');
      expect(asJson(status['dispatchDetails']).containsKey('vendorId'), isFalse);
      expect(asJson(status['dispatchDetails'])['vehicleNumber'], 'tn 66 z 1');

      final record = v.dispatchRecordBody(
        orderNumber: 'ORD-1',
        orderId: '64b7f0c2a1b2c3d4e5f60718',
        customer: '',
        quantity: '',
        material: 'OPC',
        status: 'Dispatched',
        fallbackQuotes: [
          {'vendorName': 'X', 'amount': 1},
        ],
      );
      expect(record['customer'], 'Customer');
      expect(record['quantity'], '1 Load');
      expect(record['material'], 'OPC Cement');
      expect(record['deliveryVendorId'], 'v1');
      expect(record['driver'], 'Driver (9000011111)');
      expect(record['pod'], 'Pending');
      expect(record['vendorQuotations'], [
        {'vendorName': 'X', 'amount': 1},
      ]);

      final ordersPage = v.orderStatusBody(userRole: 'superadmin');
      expect(ordersPage['status'], 'dispatched');
      expect(ordersPage['userRole'], 'superadmin');
      expect(ordersPage['location'], 'Coimbatore');
    });

    testWidgets('shows the web rules and sends the dispatch', (tester) async {
      final repo = _FakeRepo();
      await _pump(tester, const DispatchManagerScreen(), repo: repo);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dispatch').first);
      await tester.pumpAndSettle();
      expect(find.text('Dispatch Order: ORD-1'), findsOneWidget);
      expect(find.text('Assigned Vendor: Kovai Transports · Agreed Rate: ₹0'), findsOneWidget);
      expect(find.text('61 KM'), findsOneWidget); // server distance replaces the estimate
      expect(find.text('Max allowed: ₹50,000'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Delivery Person Name *'), 'Ravi');
      await tester.enterText(find.widgetWithText(TextFormField, 'Vehicle Number *'), 'TN 66 Z 1');
      await tester.enterText(find.widgetWithText(TextFormField, 'Delivery Charge (₹)'), '60000');
      await tester.tap(find.text('Confirm Dispatch'));
      await tester.pumpAndSettle();
      expect(find.text('Delivery charge cannot exceed Order Amount (₹50,000)'), findsOneWidget);
      expect(repo.calls, isEmpty);

      await tester.enterText(find.widgetWithText(TextFormField, 'Delivery Charge (₹)'), '500');
      await tester.tap(find.text('Confirm Dispatch'));
      await tester.pumpAndSettle();

      final status = repo.calls.firstWhere((c) => c.$1 == 'status');
      expect(status.$2, 'o1');
      expect(status.$3['status'], 'Dispatched');
      expect(status.$3['charges'], 500);
      expect(status.$3['orderNumber'], 'ORD-1');
      expect(asJson(status.$3['dispatchDetails'])['deliveryPersonPhone'], '9123456789');
      final create = repo.calls.firstWhere((c) => c.$1 == 'create');
      expect(create.$3['orderNumber'], 'ORD-1');
      expect(create.$3['status'], 'Dispatched');
      expect(create.$3['deliveryVendorId'], 'v1');
      expect(find.text('Order ORD-1 dispatched successfully!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Delivery Charge helper reflects ₹129.8 max allowed and ₹0 cap', (tester) async {
      await _pump(
        tester,
        DispatchFormScreen(
          title: 'Dispatch Order: SO-2026-000129',
          orders: [Order({'_id': 'o129', 'orderNumber': 'SO-2026-000129', 'totalAmount': 129.8})],
          strict: true,
          onSubmit: (_) async => 'ok',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Max allowed: ₹129.8'), findsOneWidget);

      await _pump(
        tester,
        DispatchFormScreen(
          title: 'Dispatch Order: SO-ZERO',
          orders: [Order({'_id': 'o0', 'orderNumber': 'SO-ZERO', 'totalAmount': 0})],
          strict: true,
          onSubmit: (_) async => 'ok',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Order Amount is ₹0 — Delivery Charge cannot exceed ₹0.'), findsOneWidget);
    });
  });

  group('dispatch manager page', () {
    testWidgets('KPI captions, record columns and the vendor portal scope', (tester) async {
      await _pump(tester, const DispatchManagerScreen());
      await tester.pumpAndSettle();
      for (final t in ['Awaiting dispatch', 'Currently dispatched', 'Successfully delivered', 'All dispatch records']) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('Pending (2)'), findsOneWidget);
      expect(find.text('Dispatched (2)'), findsOneWidget);
      expect(find.text('Delivered (1)'), findsOneWidget);

      await tester.tap(find.text('Dispatched (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Ravi'), findsOneWidget);
      expect(find.text('01 Dec 2026'), findsOneWidget);
      expect(find.text('Mark as Delivered'), findsOneWidget); // out for delivery record
      expect(find.text('Out for Delivery'), findsWidgets);

      await tester.tap(find.text('Product Details').first);
      await tester.pumpAndSettle();
      expect(find.text('Order Details — ORD-9'), findsOneWidget);
      expect(find.text('Close Order Details'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('vendor logins see the portal tag and only their deliveries', (tester) async {
      await _pump(
        tester,
        const DispatchManagerScreen(),
        user: {
          '_id': 'u9',
          'fullName': 'Kovai Transports',
          'email': 'k@x.in',
          'roleName': 'Vendor',
          // A vendor login still needs the page permission to open the Dispatch Manager.
          'permissions': [
            {
              'module': 'order-management',
              'actions': {'view': true, 'create': false, 'update': true, 'delete': false},
              'submodules': [
                {
                  'key': 'orders-dispatch',
                  'actions': {'view': true, 'create': false, 'update': true, 'delete': false},
                },
              ],
            },
          ],
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('Vendor Portal: Assigned Deliveries Only'), findsOneWidget);
      expect(find.text('Pending (1)'), findsOneWidget);
      expect(find.text('Dispatched (1)'), findsOneWidget);
      expect(find.text('Delivered (0)'), findsOneWidget);
    });
  });

  group('order tracking', () {
    test('rows, payment status and filters follow G1e', () {
      final now = DateTime(2026, 12, 14, 12);
      final rows = [
        TrackingRow({
          '_id': '64b7f0c2a1b2c3d4e5f6abcd',
          'status': 'despatch the order',
          'totalAmount': 1000,
          'paidAmount': 1000,
          'updatedAt': DateTime(2026, 12, 10, 9).toIso8601String(),
        }, now: now),
        TrackingRow({
          '_id': 'x2',
          'orderNumber': 'ORD-2',
          'customer': 'Anand',
          'status': 'In Transit',
          'totalAmount': 500,
          'paymentStatus': 'partial',
          'pendingPayments': [
            {'status': 'pending', 'amount': 100},
          ],
        }, now: now),
      ];
      expect(rows[0].orderNumber, 'SO-F6ABCD');
      expect(rows[0].customer, '—');
      expect(rows[0].stage, 'Dispatched');
      expect(rows[0].paymentStatus, 'Paid');
      expect(rows[1].stage, 'Pending');
      expect(rows[1].paymentStatus, 'Waiting');
      expect(trackingPayment('', 0, 0), 'Pending');
      expect(trackingPayment('unknown', 100, 40), 'Partial');

      expect(filterTracking(rows, query: 'waiting').map((r) => r.id), ['x2']);
      expect(filterTracking(rows, stage: 'Dispatched').map((r) => r.id), [rows[0].id]);
      // From − 1 day … to + 1 day.
      final range = DateTimeRange(start: DateTime(2026, 12, 11), end: DateTime(2026, 12, 12));
      expect(filterTracking(rows, range: range).map((r) => r.id), [rows[0].id]);
      final later = DateTimeRange(start: DateTime(2026, 12, 12), end: DateTime(2026, 12, 13));
      expect(filterTracking(rows, range: later), isEmpty);
    });

    testWidgets('cards open the order details and page by 10', (tester) async {
      await _pump(tester, const OrderTrackingScreen());
      await tester.pumpAndSettle();
      expect(find.text('Live Tracking & Updates'), findsOneWidget);
      expect(find.text('1-3 of 3 orders'), findsOneWidget);
      expect(find.byTooltip('Export'), findsOneWidget);
      await tester.tap(find.text('ORD-1'));
      await tester.pumpAndSettle();
      expect(find.text('Order Details — ORD-1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('order details math follows t3', () {
    final m = OrderDetailsMath({
      'status': 'Out for Delivery',
      'items': [
        {'name': 'Cement', 'quantity': '10 Bags', 'price': 100},
      ],
      'paidAmount': 500,
    });
    expect(m.subtotal, 1000);
    expect(m.totalGst, 180);
    expect(m.total, 1180);
    expect(m.balance, 680);
    expect(m.stage, 4);
    expect(m.paymentLogs.single['paymentStatus'], 'partial');
    expect(m.paymentLogs.single['recordedBy'], 'Accounts Staff');
    expect(m.lines.single.quantityLabel.trim(), '10 Bags');

    final bare = OrderDetailsMath({'totalAmount': 900, 'product': 'Sand', 'status': 'weird'});
    expect(bare.total, 900);
    expect(bare.stage, 0);
    expect(bare.statusTag.$1, 'weird');
    expect(bare.lines.single.itemTotal(bare.total), 1062);
    expect(bare.paymentLogs, isEmpty);
    expect(bare.paymentTag.$1, 'PAYMENT PENDING');
  });
}
