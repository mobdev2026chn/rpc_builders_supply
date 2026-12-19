import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/order.dart';
import 'package:rpc_builders_supply/features/staff/orders/dispatch_screens.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_models.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_flow_screen.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_tracking_screen.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_repository.dart';
import 'package:rpc_builders_supply/features/staff/orders/staff_orders_screens.dart';
import 'package:rpc_builders_supply/features/staff/payments/order_payment_screen.dart';
import 'package:rpc_builders_supply/features/staff/payments/payment_widgets.dart';
import 'package:rpc_builders_supply/features/staff/payments/payments_screen.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

final _now = DateTime.now();
String _iso(Duration ago) => _now.subtract(ago).toIso8601String();

/// Orders shaped like GET /orders.
final _orders = <Json>[
  {
    '_id': 'o1',
    'orderNumber': 'ORD-1001',
    'status': 'Move to Dispatch',
    'customer': 'Ramesh Kumar',
    'customerPhone': '9876543210',
    'customerId': 'c1',
    'product': 'OPC Cement 53 Grade',
    'quantity': '100 Bags',
    'deliveryLocation': 'Coimbatore',
    'totalAmount': 50000,
    'paidAmount': 20000,
    'balanceAmount': 30000,
    'paymentStatus': 'partial',
    'paymentMode': 'upi',
    'createdAt': _iso(const Duration(days: 2)),
    'items': [
      {'name': 'OPC Cement 53 Grade', 'quantity': 100, 'unit': 'Bags', 'price': 423.73, 'gstPercent': 18},
    ],
    'payments': [
      {
        '_id': 'p1',
        'amount': 20000,
        'paymentMode': 'upi',
        'type': 'Order Payment',
        'referenceId': 'UTR123456',
        'paymentDate': _iso(const Duration(days: 1)),
        'collectedBy': 'Super Admin',
      },
    ],
    'pendingPayments': [
      {
        '_id': 'pr1',
        'action': 'add',
        'status': 'pending',
        'amount': 5000,
        'paymentMode': 'cash',
        'requestedByName': 'Priya',
      },
    ],
    'dispatchDetails': {'vehicleNumber': 'TN 38 AB 1234', 'fromAddress': 'RPC Yard, Coimbatore', 'km': '12'},
  },
  {
    '_id': 'o2',
    'orderNumber': 'ORD-1002',
    'status': 'dispatched',
    'customer': 'Sathish Constructions',
    'customerPhone': '9123456780',
    'product': 'TMT Steel 12mm',
    'deliveryLocation': 'Tiruppur',
    'totalAmount': 120000,
    'paidAmount': 120000,
    'balanceAmount': 0,
    'paymentStatus': 'paid',
    'createdAt': _iso(const Duration(days: 4)),
  },
  {
    '_id': 'o3',
    'orderNumber': 'ORD-1003',
    'status': 'delivered',
    'customer': 'Anand Builders',
    'product': 'M-Sand',
    'totalAmount': 8000,
    'paidAmount': 8000,
    'balanceAmount': 0,
    'paymentStatus': 'paid',
    'createdAt': _iso(const Duration(days: 9)),
  },
];

/// Dispatch records shaped like GET /dispatches.
final _dispatches = <Json>[
  {
    '_id': 'd1',
    'orderNumber': 'ORD-1002',
    'orderId': 'o2',
    'customer': 'Sathish Constructions',
    'material': 'TMT Steel 12mm',
    'vehicleNumber': 'TN 38 AB 1234',
    'vendorName': 'Kovai Transports',
    'charges': 1500,
    'status': 'Dispatched',
    'createdAt': _iso(const Duration(days: 1)),
  },
  {
    '_id': 'd2',
    'orderNumber': 'ORD-1003',
    'orderId': 'o3',
    'customer': 'Anand Builders',
    'material': 'M-Sand',
    'vehicleNumber': 'TN 37 CD 9876',
    'status': 'Delivered',
    'createdAt': _iso(const Duration(days: 8)),
  },
];

final _excess = <Json>[
  {
    '_id': 'x1',
    'orderNumber': 'ORD-1002',
    'customerName': 'Sathish Constructions',
    'customerPhone': '9123456780',
    'amountPaid': 125000,
    'totalOrderAmount': 120000,
    'excessAmount': 5000,
    'remainingExcessAmount': 5000,
    'paymentMode': 'upi',
    'status': 'active',
    'createdAt': _iso(const Duration(days: 3)),
  },
];

final _customers = <Json>[
  {
    '_id': 'c1',
    'name': 'Ramesh Kumar',
    'mobile': '+91 98765 43210',
    'creditLimit': 100000,
    'usedCredit': 20000,
    'reminders': [
      {
        '_id': 'r1',
        'title': '[Payment Task] Follow-up for ORD-1001',
        'date': _iso(const Duration(days: 1)),
        'priority': 'High',
      },
    ],
  },
];

final _rfqs = <Json>[
  {
    '_id': 'q1',
    'rfqNumber': 'RFQ-77',
    'customerId': 'c1',
    'creditApprovalStatus': 'pending',
    'totalAmount': 40000,
  },
];

class _FakeOrdersRepository extends OrdersRepository {
  _FakeOrdersRepository() : super(ApiClient());

  @override
  Future<List<Order>> orders() async => _orders.map(Order.new).toList();

  @override
  Future<Order> order(String id) async => (await orders()).firstWhere((o) => o.id == id);

  @override
  Future<int> leadCount() async => 27;

  @override
  Future<List<DispatchRecord>> dispatches() async => _dispatches.map(DispatchRecord.new).toList();

  @override
  Future<List<VendorOption>> vendorsForSelection() async => const [];

  @override
  Future<List<FleetVehicle>> vehicles() async => const [];

  @override
  Future<List<ExcessRecord>> excessPayments({String status = 'active'}) async =>
      _excess.map(ExcessRecord.new).toList();

  @override
  Future<List<PayCustomer>> customers() async => _customers.map(PayCustomer.new).toList();

  @override
  Future<List<Json>> rfqs() async => _rfqs;

  @override
  Future<List<Json>> users() async => [
    {'_id': 'u1', 'fullName': 'Super Admin'},
    {'_id': 'u2', 'fullName': 'Priya Accounts'},
  ];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(936, 4200); // 360 dp wide phone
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
        Provider<OrdersRepository>.value(value: _FakeOrdersRepository()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('dispatch manager lists pending orders and dispatch records', (tester) async {
    await _pump(tester, const DispatchManagerScreen());

    expect(find.text('Dispatch Manager'), findsOneWidget);
    expect(find.text('Pending (1)'), findsOneWidget);
    expect(find.text('Dispatched (1)'), findsOneWidget);
    expect(find.text('Delivered (1)'), findsOneWidget);
    expect(find.textContaining('Ramesh Kumar'), findsWidgets);

    await tester.tap(find.text('Dispatched (1)'));
    await tester.pump();
    expect(find.textContaining('TN 38 AB 1234'), findsWidgets);
    expect(find.text('Out for Delivery'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('orders list renders order cards', (tester) async {
    await _pump(tester, const StaffOrdersScreen());

    expect(find.textContaining('Ramesh Kumar'), findsWidgets);
    expect(find.textContaining('Sathish Constructions'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payment details shows tabs, excess records and activities', (tester) async {
    await _pump(tester, const PaymentsScreen());

    // Tab labels carry the web's count badge.
    int count(String label) => tester.widget<CountTab>(find.widgetWithText(CountTab, label)).count;
    expect(count('Active & In-Progress'), 2);
    expect(count('Completed (Delivered & Paid)'), 1);
    expect(count('Excess Amount'), 1);
    expect(count('Activities'), 2);
    expect(find.text('Pay'), findsOneWidget); // ORD-1001 has a balance; ORD-1002 is settled.
    expect(find.text('Credit: ₹80,000'), findsOneWidget);

    await tester.ensureVisible(find.text('Excess Amount'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excess Amount'));
    await tester.pumpAndSettle();
    expect(find.text('Complete / Settle'), findsOneWidget);

    await tester.ensureVisible(find.text('Activities'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activities'));
    await tester.pumpAndSettle();
    expect(find.textContaining('RFQ #RFQ-77'), findsWidgets);
    expect(find.text('Approve'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('order detail renders the web sections', (tester) async {
    await _pump(tester, const StaffOrderDetailScreen(orderId: 'o1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ORD-1001'), findsWidgets);
    for (final section in [
      'Customer & Destination Site',
      'Dispatch Manager & Fleet Telemetry',
      'Ordered Products & Material Breakdown (',
      'Related Payment Logs (1)',
    ]) {
      await tester.scrollUntilVisible(find.textContaining(section), 400, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining(section), findsWidgets, reason: section);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('order payment page shows summary, waiting request and history', (tester) async {
    await _pump(tester, const OrderPaymentScreen(orderId: 'o1'));
    expect(find.text('Waiting for Accounts approval'), findsOneWidget);
    expect(find.text('Record Payment / Installment'), findsOneWidget);
    expect(find.text('Payment History (1)'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, '40000');
    await tester.pump();
    expect(find.textContaining('Customer Overpayment'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (name, screen) in [
    ('dashboard', const OrdersDashboardScreen()),
    ('flow', const OrderFlowScreen()),
    ('tracking', const OrderTrackingScreen()),
  ]) {
    testWidgets('$name screen renders sample orders', (tester) async {
      await _pump(tester, screen);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  }

  test('payment activities follow the web completion and overdue rules', () {
    final data = PaymentsData(
      orders: _orders.map(Order.new).toList(),
      customers: _customers.map(PayCustomer.new).toList(),
      rfqs: _rfqs,
    );
    final all = buildPaymentActivities(
      data,
      superAdmin: true,
      userId: 'u1',
      userName: 'Super Admin',
      userEmail: '',
    );
    expect(all.length, 2);
    final task = all.firstWhere((a) => !a.isRfq);
    expect(task.category, 'overdue');
    expect(task.targetOrder?.id, 'o1');
    expect(task.totalOutstanding, 30000);
    expect(all.firstWhere((a) => a.isRfq).category, 'upcoming');

    // A staff member who is not assigned to the customer sees nothing.
    final staff = buildPaymentActivities(
      data,
      superAdmin: false,
      userId: 'u9',
      userName: 'Other',
      userEmail: 'o@x.com',
    );
    expect(staff, isEmpty);
  });
}
