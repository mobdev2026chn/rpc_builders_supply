import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/order.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_models.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_repository.dart';
import 'package:rpc_builders_supply/features/staff/payments/order_details_sheet.dart';
import 'package:rpc_builders_supply/features/staff/payments/order_payment_screen.dart';
import 'package:rpc_builders_supply/features/staff/payments/payment_calc.dart';
import 'package:rpc_builders_supply/features/staff/payments/payment_sheets.dart';
import 'package:rpc_builders_supply/features/staff/payments/payment_widgets.dart';
import 'package:rpc_builders_supply/features/staff/payments/payments_screen.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

Order _o(Json j) => Order(j);

final _now = DateTime.now();
String _iso(Duration ago) => _now.subtract(ago).toIso8601String();

final _orders = <Json>[
  {
    '_id': 'o1',
    'orderNumber': 'ORD-1',
    'status': 'Confirmed',
    'customer': 'Ramesh Kumar',
    'customerPhone': '9876543210',
    'customerId': 'c1',
    'product': 'OPC Cement',
    'totalAmount': 50000,
    'paidAmount': 20000,
    'balanceAmount': 30000,
    'createdAt': _iso(const Duration(days: 1)),
  },
  {
    '_id': 'o2',
    'orderNumber': 'ORD-2',
    'status': 'completed',
    'customer': 'Anand Builders',
    'totalAmount': 8000,
    'paidAmount': 8000,
    'balanceAmount': 0,
    'createdAt': _iso(const Duration(days: 2)),
  },
  {
    '_id': 'o3',
    'orderNumber': 'ORD-3',
    'status': 'cancelled',
    'customer': 'Gone Co',
    'totalAmount': 1000,
    'createdAt': _iso(const Duration(days: 3)),
  },
  {
    '_id': 'o4',
    'soNumber': 'SO-4',
    'status': 'Delivered',
    'customer': 'Late Payer',
    'totalAmount': 2000,
    'paidAmount': 500,
    'createdAt': _iso(const Duration(days: 4)),
  },
];

final _excess = <Json>[
  {
    '_id': 'x1',
    'orderNumber': 'ORD-9',
    'customerName': 'Sathish',
    'customerPhone': '9123456780',
    'amountPaid': 12500,
    'totalOrderAmount': 12000,
    'excessAmount': 500,
    'remainingExcessAmount': 0,
    'paymentMode': 'upi',
    'paymentDate': '2026-01-05',
    'paymentTime': '10:30',
  },
];

class _FakeRepo extends OrdersRepository {
  _FakeRepo() : super(ApiClient());

  @override
  Future<List<Order>> orders() async => _orders.map(Order.new).toList();

  @override
  Future<Order> order(String id) async => (await orders()).firstWhere((o) => o.id == id);

  @override
  Future<List<ExcessRecord>> excessPayments({String status = 'active'}) async =>
      _excess.map(ExcessRecord.new).toList();

  @override
  Future<List<PayCustomer>> customers() async => [
    PayCustomer({'_id': 'c1', 'name': 'Ramesh Kumar', 'mobile': '9876543210', 'creditLimit': 100000, 'usedCredit': 0}),
  ];

  @override
  Future<List<Json>> rfqs() async => const [];

  @override
  Future<List<Json>> users() async => [
    {'_id': 'u1', 'fullName': 'Super Admin', 'role': {'name': 'SuperAdmin'}},
    {'_id': 'u2', 'fullName': 'Priya', 'designation': 'Accounts'},
    {'_id': 'u3', 'fullName': 'Vendor Guy', 'userType': 'vendor'},
    {'_id': 'u4', 'fullName': 'Left', 'isActive': false},
  ];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(936, 4200);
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
        Provider<OrdersRepository>.value(value: _FakeRepo()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('order figures (computedTotal / Paid / Balance / PayStatus)', () {
    test('total falls back to sellingPrice, paid to Σ payments or advanceAmount', () {
      final a = _o({'totalAmount': 0, 'sellingPrice': 900, 'advanceAmount': 100});
      expect(a.payTotal, 900);
      expect(a.payPaid, 100);
      expect(a.payBalance, 800);
      expect(a.payStatus, 'partial');

      final b = _o({
        'totalAmount': 1000,
        'payments': [
          {'amount': 300},
          {'amount': '200'},
        ],
        'advanceAmount': 999,
      });
      expect(b.payPaid, 500);
      expect(b.payBalance, 500);
    });

    test('status: paid when nothing is due, waiting overrides, raw paid counts', () {
      expect(_o({'totalAmount': 100, 'paidAmount': 100}).payStatus, 'paid');
      expect(_o({'totalAmount': 0, 'paymentStatus': 'paid'}).payStatus, 'paid');
      expect(_o({'totalAmount': 100, 'paidAmount': 0}).payStatus, 'pending');
      expect(
        _o({
          'totalAmount': 100,
          'paidAmount': 100,
          'pendingPayments': [
            {'status': 'pending', 'amount': 5},
          ],
        }).payStatus,
        'waiting',
      );
      // Only an exact "pending" request is open.
      expect(
        _o({
          'totalAmount': 100,
          'paidAmount': 100,
          'pendingPayments': [
            {'status': 'approved'},
          ],
        }).payStatus,
        'paid',
      );
    });

    test('active vs completed: completed status counts, cancelled is dropped, unpaid delivery stays active', () {
      final all = _orders.map(Order.new).toList();
      expect(all.where((o) => o.payActive).map((o) => o.id), ['o1', 'o4']);
      expect(all.where((o) => o.payCompleted).map((o) => o.id), ['o2']);
    });

    test('list date line is the raw orderDate, else createdAt', () {
      expect(_o({'orderDate': '2026-12-01', 'createdAt': '2026-11-01T10:00:00Z'}).payDateLabel, '2026-12-01');
      expect(_o({'createdAt': '2026-11-01T10:00:00'}).payDateLabel, '01 Nov 2026');
      expect(_o({}).payDateLabel, '—');
    });
  });

  test('KPIs use the date range, active orders and active excess', () {
    final all = _orders.map(Order.new).toList();
    final k = PaymentKpis(inRange: all, excess: _excess.map(ExcessRecord.new).toList());
    expect(k.pendingCount, 2); // o1 and o4
    expect(k.receivables, 31500);
    expect(k.collected, 28500);
    expect(k.completedCount, 1);
    expect(k.activeExcess, 500); // remaining 0 → excessAmount
  });

  test('search keys and payment status filter', () {
    final all = _orders.map(Order.new).toList();
    expect(filterPaymentOrders(all, 'so-4', 'all').map((o) => o.id), ['o4']);
    expect(filterPaymentOrders(all, '98765', 'all').map((o) => o.id), ['o1']);
    expect(filterPaymentOrders(all, 'cement', 'all').map((o) => o.id), ['o1']);
    expect(filterPaymentOrders(all, '', 'paid').map((o) => o.id), ['o2']);
    expect(filterPaymentOrders(all, '', 'partial').map((o) => o.id), ['o1', 'o4']);
  });

  test('excess search and date range (paymentDate || createdAt)', () {
    final all = _excess.map(ExcessRecord.new).toList();
    expect(filterExcessRecords(all, 'sathish', null), hasLength(1));
    expect(filterExcessRecords(all, 'nobody', null), isEmpty);
    final jan = DateTimeRange(start: DateTime(2026, 1, 1), end: DateTime(2026, 1, 31));
    final feb = DateTimeRange(start: DateTime(2026, 2, 1), end: DateTime(2026, 2, 28));
    expect(filterExcessRecords(all, '', jan), hasLength(1));
    expect(filterExcessRecords(all, '', feb), isEmpty);
    expect(excessShown(all.first), 0); // remaining ?? excess (0 is kept)
  });

  group('scope', () {
    PayCustomer cust(Json j) => PayCustomer({'_id': 'cx', 'name': 'X', ...j});

    test('assigned id, name, agent name, email and Other Access', () {
      final me = PaymentViewer(
        superAdmin: false,
        id: 'u5',
        name: 'Priya',
        email: 'priya@rpc.com',
        otherAccessUsers: [
          {'_id': 'u7', 'fullName': 'Karthik', 'email': 'karthik@rpc.com'},
        ],
      );
      expect(me.sees(cust({'assignedToUser': 'u5'})), isTrue);
      expect(me.sees(cust({'assignedTo': 'Agent: Priya'})), isTrue);
      expect(me.sees(cust({'staff': {'fullName': 'Priya S'}})), isTrue);
      expect(me.sees(cust({'assignedTo': 'priya@rpc.com'})), isTrue);
      expect(me.sees(cust({'assignedToUser': {'_id': 'u7'}})), isTrue);
      expect(me.sees(cust({'salesPerson': 'karthik'})), isTrue);
      expect(me.sees(cust({'assignedTo': 'Someone Else', 'assignedToUser': 'u9'})), isFalse);
      expect(PaymentViewer(superAdmin: true).sees(cust({})), isTrue);
    });

    test('activities follow the viewer scope and the staff filter', () {
      final data = PaymentsData(
        orders: _orders.map(Order.new).toList(),
        customers: [
          PayCustomer({
            '_id': 'c1',
            'name': 'Ramesh Kumar',
            'mobile': '9876543210',
            'assignedTo': 'Karthik',
            'reminders': [
              {'_id': 'r1', 'title': 'Call', 'dueDateTime': _iso(const Duration(hours: -5))},
            ],
          }),
        ],
      );
      List<PaymentActivity> run({bool admin = false, List<Json> other = const [], String staff = 'all'}) =>
          buildPaymentActivities(
            data,
            superAdmin: admin,
            userId: 'u5',
            userName: 'Priya',
            userEmail: 'p@x.com',
            otherAccessUsers: other,
            staffFilter: staff,
          );
      expect(run(), isEmpty);
      final shared = run(
        other: [
          {'_id': 'u7', 'fullName': 'Karthik'},
        ],
      );
      expect(shared, hasLength(1));
      expect(shared.single.category, 'upcoming');
      expect(shared.single.targetOrder?.id, 'o1');
      expect(shared.single.assigned, 'Karthik');
      expect(run(admin: true, staff: 'karthik'), hasLength(1));
      expect(run(admin: true, staff: 'Priya'), isEmpty);
    });
  });

  test('customer look-ups of the credit column and the modals', () {
    final customers = [
      PayCustomer({'_id': 'a', 'name': 'Ramesh Kumar', 'mobile': '+91 98765 43210', 'email': 'r@x.com', 'userId': 'U1'}),
    ];
    expect(creditCustomerFor(_o({'customerPhone': '9876543210'}), customers)?.id, 'a');
    expect(creditCustomerFor(_o({'customer': ' ramesh kumar '}), customers)?.id, 'a');
    // The credit column does not match by e-mail or user; the modals do.
    expect(creditCustomerFor(_o({'customerEmail': 'r@x.com'}), customers), isNull);
    expect(modalCustomerFor(_o({'customerEmail': 'R@x.com'}), customers)?.id, 'a');
    expect(modalCustomerFor(_o({'userId': 'U1'}), customers)?.id, 'a');
  });

  test('staff options: active non-vendor users labelled with their role', () {
    final opts = staffOptionsFrom([
      {'fullName': 'A', 'role': {'name': 'Sales'}},
      {'name': 'B', 'designation': 'Accounts'},
      {'fullName': 'C'},
      {'fullName': 'V', 'userType': 'vendor'},
      {'fullName': 'I', 'isActive': false},
    ]);
    expect(opts.map((o) => o.label), ['A (Sales)', 'B (Accounts)', 'C (Staff)']);
  });

  test('settle body keeps refund fields only for a refund', () {
    expect(settleExcessBody(type: 'refund', refundMode: 'UPI', refundRef: 'R1', notes: 'n'), {
      'settlementType': 'refund',
      'refundMode': 'UPI',
      'refundRef': 'R1',
      'settlementNotes': 'n',
    });
    expect(settleExcessBody(type: 'direct_settlement', refundMode: 'UPI', refundRef: 'R1', notes: ''), {
      'settlementType': 'direct_settlement',
      'settlementNotes': '',
    });
  });

  test('task defaults', () {
    final d = paymentTaskDefaults(_o({'_id': 'o1', 'orderNumber': 'ORD-1', 'totalAmount': 123456, 'paidAmount': 0}));
    expect(d.title, 'Follow-up for payment balance (₹1,23,456)');
    expect(d.description, 'Payment follow-up for ORD-1, Outstanding Balance: ₹1,23,456.');
    final p = paymentTaskDefaults(_o({'_id': 'abc', 'totalAmount': 10, 'paidAmount': 10}));
    expect(p.title, 'Payment Follow-up - Order #abc');
    expect(p.description, 'Payment follow-up for Order #abc.');
  });

  test('payment mode labels, request summaries and modal credit', () {
    expect(paymentModeLabel('cash'), 'Cash');
    expect(paymentModeLabel('upi payment'), 'Upi Payment');
    expect(paymentModeLabel('', 'Credit Payment'), 'Credit');
    expect(paymentModeLabel('GPay'), 'Online Payment');
    expect(PaymentRequest({'action': 'edit', 'previousAmount': 1500, 'amount': 123456.4}).summary,
        'Change payment ₹1,500 → ₹1,23,456');
    final o = _o({
      'creditTerms': {'creditLimit': 5000},
    });
    expect(paymentCreditOf(o, null), (limit: 5000, available: 5000));
    expect(
      paymentCreditOf(o, PayCustomer({'creditLimit': 20000, 'usedCredit': 5000})),
      (limit: 20000, available: 20000), // availableCredit ?? creditLimit
    );
    expect(paymentCreditOf(o, PayCustomer({'creditLimit': 0, 'availableCredit': 0})), (limit: 5000, available: 0));
    expect(paymentHistoryDate(LedgerPayment({'date': '2026-03-07'})), '3/7/2026');
  });

  test('order details modal figures and product lines', () {
    final o = _o({
      'totalAmount': 1,
      'items': [
        {'name': 'Cement', 'quantity': '10 Bags', 'unit': 'Bags', 'price': 100, 'gstPercent': 18},
      ],
    });
    final f = OrderModalFigures(o);
    expect(f.subtotal, 1000);
    expect(f.totalGst, 180);
    expect(f.total, 1180);
    final items = orderModalItems(o, f.total);
    expect(items.single.quantityLabel.trim(), '10 Bags');
    expect(items.single.shownTotal, 1180);

    final bare = _o({'product': 'M-Sand', 'totalAmount': 5000, 'paidAmount': 1000, 'status': 'Out for Delivery'});
    final g = OrderModalFigures(bare);
    expect(g.total, 5000);
    expect(g.balance, 4000);
    expect(orderModalItems(bare, g.total).single.name, 'M-Sand');
    expect(orderModalPayments(bare, g, 'Ravi').single['recordedBy'], 'Accounts Staff');
    expect(orderModalStage(bare.raw), 4);
    expect(orderModalStatus({'status': 'moved to dispatch'}).$1, 'Move to Dispatch');
  });

  testWidgets('payment details: KPIs, tabs, card actions and product details sheet', (tester) async {
    await _pump(tester, const PaymentsScreen());
    await tester.pumpAndSettle();

    expect(find.text('Unpaid / Pending Orders'), findsOneWidget);
    expect(find.text('₹31,500'), findsOneWidget);
    expect(find.text('₹28,500'), findsOneWidget);
    int count(String label) => tester.widget<CountTab>(find.widgetWithText(CountTab, label)).count;
    expect(count('Active & In-Progress'), 2);
    expect(count('Completed (Delivered & Paid)'), 1);
    expect(find.text('Product Details'), findsNWidgets(2));
    expect(find.text('Open Order Details'), findsNothing);

    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    expect(find.text('Record Payment / Installment'), findsOneWidget);
    expect(find.text('Add Payment Task / Reminder'), findsOneWidget);
    expect(find.text('Add Customer Payment Note'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Product Details').first);
    await tester.pumpAndSettle();
    expect(find.text('Order Details — ORD-1'), findsOneWidget);
    expect(find.text('Ordered Products & Material Breakdown'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payment details: excess wallet and activities staff filter', (tester) async {
    await _pump(tester, const PaymentsScreen());
    await tester.pumpAndSettle();
    // The tab bar scrolls on a phone: bring each tab into view before tapping it.
    await tester.ensureVisible(find.text('Excess Amount'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excess Amount'));
    await tester.pumpAndSettle();
    expect(find.text('Excess Amount Wallet:'), findsOneWidget);
    expect(find.text('Active Excess'), findsOneWidget);
    expect(find.text('+ ₹0'), findsOneWidget);
    expect(find.text('2026-01-05 · 10:30'), findsOneWidget);
    expect(find.text('No Proof'), findsOneWidget);

    await tester.ensureVisible(find.text('Activities'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activities'));
    await tester.pumpAndSettle();
    expect(find.text('Filter by Assigned Staff'), findsOneWidget);
    expect(find.text('No upcoming payment activities found.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('order payment page: web summary, credit line and history', (tester) async {
    await _pump(tester, const OrderPaymentScreen(orderId: 'o1'));
    await tester.pumpAndSettle();
    expect(find.text('Update Payment Status - ORD-1'), findsOneWidget);
    expect(find.textContaining('Credit Limit: ₹1,00,000'), findsOneWidget);
    expect(find.text('₹50,000'), findsOneWidget);
    expect(find.text('₹30,000'), findsOneWidget);
    expect(find.text('Use Credit Limit'), findsOneWidget);
    expect(find.text('Payment History (0)'), findsOneWidget);
    expect(find.text('No payment history recorded yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
