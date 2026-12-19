import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/order.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_widgets.dart' show CrmKpiCard;
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/features/staff/orders/dispatch_screens.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_actions.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_export.dart';
import 'package:rpc_builders_supply/features/staff/orders/order_models.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_list_logic.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_repository.dart';
import 'package:rpc_builders_supply/features/staff/orders/staff_orders_screens.dart';
import 'package:rpc_builders_supply/features/staff/payments/payments_screen.dart';
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart'
    show CartesianChart, ChartKind, ChartTipCard, InteractiveDonut;
import 'package:rpc_builders_supply/features/staff/widgets/date_preset_filter.dart';
import 'package:rpc_builders_supply/features/staff/widgets/panel_form.dart' show ChipFilterBar;
import 'package:rpc_builders_supply/state/auth_controller.dart';

// Web-parity features of Order Management & Payments: the dashboard date /
// module filters and KPI set, list export / deleted history / status select /
// vendor rating, the mandatory rating after delivery, dispatch history & map,
// and the Payment Details export & filter labels.

final _now = DateTime.now();
String _day(int daysAgo, [int hour = 0]) =>
    DateTime(_now.year, _now.month, _now.day - daysAgo, hour, 30).toIso8601String();

final _orders = <Json>[
  {
    '_id': 'o1',
    'orderNumber': 'ORD-2001',
    'status': 'Confirmed',
    'customer': 'Ramesh Kumar',
    'product': 'OPC Cement 53 Grade',
    'totalAmount': 50000,
    'subtotal': 42373,
    'totalGst': 7627,
    'paidAmount': 0,
    'createdAt': _day(0),
  },
  {
    '_id': 'o2',
    'orderNumber': 'ORD-2002',
    'status': 'Delivered',
    'customer': 'Anand Builders',
    'product': 'M-Sand',
    'totalAmount': 5000,
    'paidAmount': 5000,
    'balanceAmount': 0,
    'deliveryVendor': 'Kovai Transports',
    'deliveryVendorId': 'v1',
    'createdAt': _day(0),
    'payments': [
      {'_id': 'p1', 'amount': 5000, 'paymentMode': 'cash'},
    ],
  },
  {
    '_id': 'o3',
    'orderNumber': 'ORD-2003',
    'status': 'Cancelled',
    'customer': 'Sathish Constructions',
    'totalAmount': 3000,
    'createdAt': _day(0),
  },
  {
    '_id': 'o4',
    'orderNumber': 'ORD-2004',
    'status': 'In Transit',
    'customer': 'Priya Homes',
    'totalAmount': 20000,
    'createdAt': _day(2, 10),
  },
  {
    '_id': 'o5',
    'orderNumber': 'ORD-2005',
    'status': 'Delivered',
    'customer': 'Kumar & Co',
    'totalAmount': 7000,
    'paidAmount': 7000,
    'balanceAmount': 0,
    'deliveryVendor': 'Salem Logistics',
    'deliveryVendorId': 'v2',
    'createdAt': _day(0),
  },
  {
    '_id': 'o6',
    'orderNumber': 'ORD-2006',
    'status': 'Move to Dispatch',
    'customer': 'Gopal Traders',
    'totalAmount': 9000,
    'createdAt': _day(10),
    'dispatchDetails': {
      'coordinates': {'lat': 11.0168, 'lon': 76.9558},
    },
  },
];

final _vendors = <Json>[
  {'_id': 'v1', 'companyName': 'Kovai Transports', 'status': 'active'},
  {
    '_id': 'v2',
    'companyName': 'Salem Logistics',
    'status': 'active',
    'reviews': [
      {'ratingSource': 'rpc_employee', 'orderId': 'ORD-2005', 'rating': 4},
    ],
  },
];

class _FakeOrdersRepository extends OrdersRepository {
  _FakeOrdersRepository() : super(ApiClient());

  final rated = <(String, Json)>[];
  final statusCalls = <(String, Json)>[];

  @override
  Future<String> updateOrderStatus(String id, Json body) async {
    statusCalls.add((id, body));
    return 'Order status updated';
  }

  @override
  Future<List<Order>> orders() async => _orders.map(Order.new).toList();

  @override
  Future<Order> order(String id) async => (await orders()).firstWhere((o) => o.id == id);

  @override
  Future<List<DispatchRecord>> dispatches() async => const [];

  @override
  Future<List<VendorOption>> vendorsForSelection() async => _vendors.map(VendorOption.new).toList();

  @override
  Future<void> rateVendor(String vendorId, Json body) async => rated.add((vendorId, body));

  @override
  Future<List<ExcessRecord>> excessPayments({String status = 'active'}) async => const [];

  @override
  Future<List<PayCustomer>> customers() async => const [];

  @override
  Future<List<Json>> rfqs() async => const [];

  @override
  Future<List<Json>> users() async => const [];
}

class _FakeCrmRepo extends CrmRecordsRepository {
  _FakeCrmRepo() : super(ApiClient());

  final asked = <(String, String)>[];

  @override
  Future<List<Json>> deletedRecords(String entityType, {String module = 'crm-sales'}) async {
    asked.add((entityType, module));
    return const [];
  }
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home, {_FakeOrdersRepository? repo, _FakeCrmRepo? crm}) async {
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
        Provider<OrdersRepository>.value(value: repo ?? _FakeOrdersRepository()),
        Provider<CrmRecordsRepository>.value(value: crm ?? _FakeCrmRepo()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// The value shown on the dashboard KPI card titled [title].
String _kpi(WidgetTester tester, String title) =>
    tester.widget<CrmKpiCard>(find.byWidgetPredicate((w) => w is CrmKpiCard && w.title == title)).value;

List<String> _kpiTitles(WidgetTester tester) =>
    tester.widgetList<CrmKpiCard>(find.byType(CrmKpiCard)).map((k) => k.title).toList();

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('dashboard', () {
    test('stats follow the date range and module rules of the web dashboard', () {
      final all = _orders.map(Order.new).toList();
      final today = OrderStats(all, date: DatePresetValue.today);
      expect(today.total, 4); // o4 (2 days ago) and o6 (10 days ago) are outside Today.
      expect(today.dispatchQueue, 3); // non-cancelled
      expect(today.tracked, 2); // the two delivered orders
      expect(today.revenue, 62000); // cancelled excluded
      expect(today.queue, 1); // Confirmed / Processing only

      final week = OrderStats(all, date: const DatePresetValue(DatePreset.lastWeek), module: 'tracking');
      expect(week.orders.map((o) => o.id), ['o2', 'o4', 'o5']);
      expect(week.inTransit, 1);
      expect(week.dispatchQueue, 4, reason: 'KPI counts the whole date range, not the module view');

      final dispatch = OrderStats(all, module: 'dispatch');
      expect(dispatch.orders.any((o) => o.id == 'o3'), isFalse);
      expect(dispatch.total, 5);
    });

    testWidgets('defaults to Today with five KPIs and switches date range and module', (tester) async {
      await _pump(tester, const OrdersDashboardScreen());
      await tester.pumpAndSettle();

      expect(find.textContaining('Today ('), findsOneWidget);
      expect(find.byTooltip('Module'), findsOneWidget);
      expect(find.text('All Modules'), findsOneWidget);
      // Date and Module share one line.
      expect(tester.getCenter(find.textContaining('Today (')).dy, tester.getCenter(find.text('All Modules')).dy);
      expect(_kpiTitles(tester), ['Total Orders', 'Dispatch Queue', 'Order Tracking', 'Delivered', 'Order Value']);
      expect(_kpi(tester, 'Total Orders'), '4');
      expect(_kpi(tester, 'Dispatch Queue'), '3');
      expect(_kpi(tester, 'Order Tracking'), '2');
      expect(_kpi(tester, 'Order Value'), '₹62,000');
      expect(find.text('Net confirmed sales value'), findsOneWidget);
      expect(find.text('4 Orders'), findsOneWidget);
      expect(find.text('To Dispatch'), findsNothing);
      expect(find.text('Book, edit & approve SOs'), findsOneWidget);
      expect(find.text('Live 7-stage order status'), findsOneWidget);

      // Last Week brings in the order from two days ago.
      await tester.tap(find.textContaining('Today ('));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last Week'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Last Week:'), findsOneWidget);
      expect(_kpi(tester, 'Total Orders'), '5');
      expect(_kpi(tester, 'Order Value'), '₹82,000');

      // Dispatch Manager module: four tiles, cancelled orders dropped.
      await tester.tap(find.text('All Modules'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dispatch Manager').last);
      await tester.pumpAndSettle();
      expect(_kpiTitles(tester), ['Dispatch Queue', 'Order Value', 'In Transit', 'Pending Dispatch']);
      expect(_kpi(tester, 'Dispatch Queue'), '4');
      expect(_kpi(tester, 'Pending Dispatch'), '1');

      // Order Tracking module.
      await tester.tap(find.text('Dispatch Manager').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Order Tracking').last);
      await tester.pumpAndSettle();
      expect(_kpiTitles(tester), ['Tracked Shipments', 'Order Value', 'In Transit', 'Delivered']);
      expect(_kpi(tester, 'Tracked Shipments'), '3');
      expect(find.text('Orders with active/completed transit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('status donut and weekly chart answer a tap; the weekly toggle swaps the plotted series',
        (tester) async {
      await _pump(tester, const OrdersDashboardScreen());
      await tester.pumpAndSettle();

      // Today: Delivered 2, Pending 1, Cancelled 1. 3 o'clock lies in Delivered (the first half).
      await tester.tapAt(tester.getCenter(find.byType(InteractiveDonut)) + const Offset(52, 0));
      await tester.pumpAndSettle();
      expect(find.text('50.0%'), findsOneWidget);
      expect(find.text('2 (50%)'), findsWidgets, reason: 'legend (and fulfillment row): value and share');

      final chart = find.byType(CartesianChart);
      // The section title on top, so the toggle above the chart is in view too.
      await tester.ensureVisible(find.text('Weekly Orders & Revenue'));
      await tester.pumpAndSettle();
      expect(tester.widget<CartesianChart>(chart).kind, ChartKind.bars);
      expect(tester.widget<CartesianChart>(chart).series.single.name, 'Orders');

      // Today's slot (Mon → Sun); [axis] is the width of the value-axis labels.
      final today = DateTime.now().weekday - 1;
      Future<void> tapToday(double axis) async {
        final box = tester.getRect(chart);
        final slot = (box.width - axis - 14) / 7;
        await tester.tapAt(Offset(box.left + axis + 8 + slot * (today + 0.5), box.top + 90));
        await tester.pumpAndSettle();
      }

      Finder inTip(String text) => find.descendant(of: find.byType(ChartTipCard), matching: find.text(text));
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

      // Both figures, as the web tooltip: revenue net of the cancelled order, all 4 orders.
      await tapToday(10.5);
      expect(inTip(days[today]), findsOneWidget);
      expect(inTip('₹62,000'), findsOneWidget);
      expect(inTip('Revenue (₹)'), findsOneWidget);
      expect(inTip('4'), findsOneWidget);
      expect(inTip('Orders'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Revenue (₹)'));
      await tester.pumpAndSettle();
      final revenue = tester.widget<CartesianChart>(chart);
      expect(revenue.kind, ChartKind.area);
      expect(revenue.series.single.name, 'Revenue (₹)');
      expect(revenue.series.single.values[today], 62000);
      expect(revenue.axisFormat!(60000), '₹60K');
      expect(find.byType(ChartTipCard), findsNothing);

      await tapToday(42);
      expect(inTip(days[today]), findsOneWidget);
      expect(inTip('₹62,000'), findsOneWidget);
      expect(inTip('4'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Orders'));
      await tester.pumpAndSettle();
      expect(tester.widget<CartesianChart>(chart).kind, ChartKind.bars);
      expect(tester.takeException(), isNull);
    });
  });

  group('orders list', () {
    testWidgets('export menu, deleted history, Base/GST line and status select', (tester) async {
      final crm = _FakeCrmRepo();
      final repo = _FakeOrdersRepository();
      await _pump(tester, const StaffOrdersScreen(), crm: crm, repo: repo);
      await tester.pumpAndSettle();

      expect(find.text('Base: ₹42,373  GST: ₹7,627'), findsOneWidget);

      await tester.tap(find.byTooltip('Export'));
      await tester.pumpAndSettle();
      expect(find.text('Export as Excel (.xlsx)'), findsOneWidget);
      expect(find.text('Export as CSV (.csv)'), findsOneWidget);
      await tester.tapAt(const Offset(10, 300));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Deleted Orders History'));
      await tester.pumpAndSettle();
      expect(find.text('Deleted Orders History'), findsWidgets);
      expect(crm.asked, [('order', 'order-management')]);
      await tester.tapAt(const Offset(10, 20));
      await tester.pumpAndSettle();

      // Row "Order Status" select: current status + next stage + Cancelled (super admin).
      await tester.tap(
        find.descendant(of: find.widgetWithText(StaffOrderCard, 'ORD-2001'), matching: find.byTooltip('Order Status')),
      );
      await tester.pumpAndSettle();
      // ORD-2006's own status tag also reads "Move to Dispatch"; the menu entry is the last one.
      expect(find.text('Move to Dispatch'), findsNWidgets(2));
      expect(find.text('Cancelled'), findsOneWidget);
      // Like the web select, picking the next stage PATCHes straight away (no confirm dialog).
      await tester.tap(find.text('Move to Dispatch').last);
      await tester.pumpAndSettle();
      expect(repo.statusCalls.single.$1, 'o1');
      expect(repo.statusCalls.single.$2['status'], 'move to dispatch'); // the u3 option value
      expect(find.text('Order ORD-2001 moved to Dispatch Manager!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('delivered orders offer Rate Vendor or show the staff rating', (tester) async {
      await _pump(tester, const StaffOrdersScreen());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('All Orders History ('));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('All Orders History ('));
      await tester.pumpAndSettle();

      Future<void> openMenu(String orderNo) async {
        await tester.tap(
          find.descendant(of: find.widgetWithText(StaffOrderCard, orderNo), matching: find.byIcon(Icons.more_vert)),
        );
        await tester.pumpAndSettle();
      }

      await openMenu('ORD-2002');
      expect(find.text('Rate Vendor'), findsOneWidget);
      expect(find.text('Delete Order'), findsOneWidget);
      await tester.tapAt(const Offset(10, 300));
      await tester.pumpAndSettle();

      await openMenu('ORD-2005');
      expect(find.text('Vendor Rated (4★)'), findsOneWidget);
      expect(find.text('Rate Vendor'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('order detail lists related payment logs with their status', (tester) async {
      await _pump(tester, const StaffOrderDetailScreen(orderId: 'o2'));
      await tester.pumpAndSettle();
      // Web T6 is one scrolling page (no tabs); the payment logs card sits at the bottom.
      await tester.scrollUntilVisible(find.text('Related Payment Logs (1)'), 400, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Related Payment Logs (1)'), findsOneWidget);
      expect(find.text('partial'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('vendor rating', () {
    Future<void> openRating(
      WidgetTester tester,
      _FakeOrdersRepository repo,
      Json order, {
      bool mandatory = false,
    }) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => rateOrderVendor(context, Order(order), mandatory: mandatory),
                child: const Text('Rate'),
              ),
            ),
          ),
        ),
        repo: repo,
      );
      await tester.tap(find.text('Rate'));
      await tester.pumpAndSettle();
    }

    const notice = 'This order was delivered — please submit the rating & review to continue.';

    testWidgets('after delivery the rating cannot be skipped until submitted', (tester) async {
      final repo = _FakeOrdersRepository();
      await openRating(tester, repo, _orders[1], mandatory: true);

      expect(find.text('Order Rating & Review'), findsOneWidget);
      expect(find.text(notice), findsOneWidget);
      expect(find.text('Order ID: ORD-2002 · Vendor: Kovai Transports'), findsOneWidget);
      expect(find.text('Skip for now'), findsNothing);

      // Neither a tap outside nor Back closes it.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.state<NavigatorState>(find.byType(Navigator).last).maybePop();
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);

      await tester.ensureVisible(find.text('Submit Review'));
      await tester.tap(find.text('Submit Review'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsNothing);
      expect(repo.rated.single.$1, 'v1');
      expect(repo.rated.single.$2['orderId'], 'ORD-2002');
      expect(repo.rated.single.$2['ratingSource'], 'rpc_employee');
      expect(find.text('Rating saved for Kovai Transports.'), findsOneWidget);
    });

    testWidgets('an order already rated by staff is not asked again', (tester) async {
      final repo = _FakeOrdersRepository();
      await openRating(tester, repo, _orders[4], mandatory: true);
      expect(find.text('Order Rating & Review'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the optional rating can be skipped', (tester) async {
      await openRating(tester, _FakeOrdersRepository(), _orders[1]);
      expect(find.text('Order Rating & Review'), findsOneWidget);
      expect(find.text(notice), findsNothing);
      await tester.ensureVisible(find.text('Skip for now'));
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      expect(find.text('Order Rating & Review'), findsNothing);
    });
  });

  testWidgets('dispatch manager: deleted dispatch history and OpenStreetMap', (tester) async {
    final crm = _FakeCrmRepo();
    await _pump(tester, const DispatchManagerScreen(), crm: crm);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Deleted Dispatch History'));
    await tester.pumpAndSettle();
    expect(crm.asked, [('dispatch', 'order-management')]);
    await tester.tapAt(const Offset(10, 20));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('View on OpenStreetMap'), findsOneWidget);
    expect(find.text('Dispatch Order'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('OpenStreetMap link and CSV text match the web', () {
    expect(
      const LatLon(11.0168, 76.9558).osmUrl,
      'https://www.openstreetmap.org/?mlat=11.0168&mlon=76.9558#map=16/11.0168/76.9558',
    );
    expect(
      csvText(
        ['A', 'B'],
        [
          ['x "y"', 5],
        ],
      ),
      '"A","B"\n"x ""y""","5"',
    );
  });

  testWidgets('payment details: web filter labels and Export', (tester) async {
    await _pump(tester, const PaymentsScreen());
    await tester.pumpAndSettle();
    expect(find.text('All Payment Status'), findsOneWidget);
    final bar = tester.widget<ChipFilterBar>(find.byType(ChipFilterBar).first);
    expect(bar.options.map(bar.labelOf!), [
      'All Payment Status',
      'Pending Only',
      'Partial Only',
      'Paid Only',
      'Waiting for Approval',
    ]);
    expect(find.byTooltip('Export'), findsOneWidget);
    expect(find.textContaining('Showing data between'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('orders list logic (D\$e)', () {
    ListOrder row(Json raw) => ListOrder(Order(raw));

    test('totals are rebuilt from priced items with the 18% GST default', () {
      final o = row({
        '_id': 'a',
        'totalAmount': 1,
        'paidAmount': 500,
        'items': [
          {'quantity': 10, 'price': 100},
          {'quantity': 0, 'negotiatedPrice': 200, 'gstPercent': 5},
        ],
      });
      expect(o.subtotal, 1200);
      expect(o.totalGst, 190);
      expect(o.totalAmount, 1390);
      expect(o.balanceAmount, 890);
      expect(o.paymentStatus, 'partial');
      expect(o.paymentBadge, 'PARTIAL');

      final bare = row({'_id': 'b', 'sellingPrice': 5000, 'createdAt': '2026-12-01T10:00:00Z'});
      expect(bare.shownTotal, 5000);
      expect(bare.paymentBadge, 'UNPAID');
      expect(bare.orderDate, '2026-12-01');
      expect(bare.orderIdLabel, 'B');
    });

    test('payment badge: failed, waiting, paid and on credit', () {
      expect(row({'totalAmount': 100, 'paymentStatus': 'failed'}).paymentBadge, 'FAILED');
      final waiting = row({
        'totalAmount': 100,
        'pendingPayments': [
          {'status': 'pending', 'amount': 40},
        ],
      });
      expect(waiting.paymentBadge, 'WAITING');
      expect(waiting.waitingAmount, 40);
      expect(row({'totalAmount': 100, 'paidAmount': 100}).paymentBadge, 'PAID IN FULL');
      expect(row({'totalAmount': 100, 'creditAmount': 100}).paymentBadge, 'ON CREDIT');
    });

    test('status select options follow E\$e per role', () {
      final admin = OrdersListViewer(user: const {'roleName': 'SuperAdmin'}, isSuperAdmin: true);
      expect(admin.statusOptions('Confirmed'), ['confirmed', 'move to dispatch', 'cancelled']);
      expect(admin.statusOptions('Delivered'), isEmpty);
      final staff = OrdersListViewer(user: const {'roleName': 'Sales Executive'}, isSuperAdmin: false);
      expect(staff.statusOptions('pending'), ['pending', 'confirmed']);
      final dispatch = OrdersListViewer(user: const {'roleName': 'Dispatch Manager'}, isSuperAdmin: false);
      expect(dispatch.statusOptions('Move to Dispatch'), ['move to dispatch', 'dispatched']);
      expect(dispatch.statusOptions('Confirmed'), ['confirmed']);
    });

    test('status moves are forward-only, one step at a time', () {
      final o = row({'status': 'Confirmed'});
      expect(statusMoveWarning(o, 'Move to Dispatch', isAdmin: false), isNull);
      expect(statusMoveWarning(o, 'Confirmed', isAdmin: false), '');
      expect(statusMoveWarning(o, 'Pending', isAdmin: false), contains('cannot be moved backwards'));
      expect(statusMoveWarning(o, 'Dispatched', isAdmin: false), contains('The next valid status is "Move to Dispatch"'));
      expect(statusMoveWarning(o, 'Out for Delivery', isAdmin: false), contains('before "Dispatched"'));
      expect(statusMoveWarning(o, 'Cancelled', isAdmin: false), contains('Only Superadmin'));
      expect(statusMoveWarning(o, 'Cancelled', isAdmin: true), isNull);
      expect(statusMoveWarning(row({'status': 'Delivered'}), 'Cancelled', isAdmin: true), contains('No Return Policy'));
    });

    test('scope, tabs, search, date range and KPI totals', () {
      final rows = [
        row({'_id': '1', 'status': 'Confirmed', 'customer': 'Ramesh', 'totalAmount': 100, 'orderDate': '2026-12-01'}),
        row({'_id': '2', 'status': 'Dispatched', 'deliveryVendor': 'Kovai Transports', 'totalAmount': 200}),
        row({'_id': '3', 'status': 'Delivered', 'totalAmount': 300, 'paidAmount': 300}),
        row({'_id': '4', 'status': 'canceled', 'totalAmount': 50}),
      ];
      final dispatch = OrdersListViewer(user: const {'roleName': 'Dispatch Manager'}, isSuperAdmin: false);
      expect(dispatch.scope(rows, const []).map((o) => o.id), ['2', '3']);
      final vendor = OrdersListViewer(
        user: const {'_id': 'u9', 'roleName': 'Vendor', 'fullName': 'Kovai Transports'},
        isSuperAdmin: false,
      );
      expect(vendor.scope(rows, const []).map((o) => o.id), ['2']);

      expect(tabRows(rows, tab: 'active', history: 'all').map((o) => o.id), ['1', '2']);
      expect(tabRows(rows, tab: 'all', history: 'all').map((o) => o.id), ['3', '4']);
      expect(tabRows(rows, tab: 'all', history: 'cancelled').map((o) => o.id), ['4']);

      expect(filterRows(rows, query: 'kovai').map((o) => o.id), ['2']);
      final dec1 = DateTime(2026, 12, 1);
      expect(filterRows(rows, range: DateTimeRange(start: dec1, end: dec1)).map((o) => o.id), ['1']);

      final t = listTotals(rows);
      expect(t.total, 650);
      expect(t.paid, 300);
      expect(t.balance, 350);
    });
  });
}
