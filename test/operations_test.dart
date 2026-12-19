import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/staff/documents/documents_models.dart';
import 'package:rpc_builders_supply/features/staff/documents/documents_repository.dart';
import 'package:rpc_builders_supply/features/staff/documents/documents_screen.dart';
import 'package:rpc_builders_supply/features/staff/lab/lab_overview_screen.dart';
import 'package:rpc_builders_supply/features/staff/planning/my_tasks_screen.dart';
import 'package:rpc_builders_supply/features/staff/planning/planning_leads_screens.dart';
import 'package:rpc_builders_supply/features/staff/planning/planning_models.dart';
import 'package:rpc_builders_supply/features/staff/planning/planning_overview_screen.dart';
import 'package:rpc_builders_supply/features/staff/planning/planning_repository.dart';
import 'package:rpc_builders_supply/features/staff/reports/ops_kit.dart' show ChartPoint, HorizontalBarChart;
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart' show CartesianChart, ChartTipCard;
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/core/utils/uploads.dart';
import 'package:rpc_builders_supply/features/staff/vehicles/vehicle_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/vehicles/vehicle_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/vehicles/vehicle_models.dart';
import 'package:rpc_builders_supply/features/staff/widgets/date_preset_filter.dart';
import 'package:rpc_builders_supply/features/staff/vehicles/vehicle_repository.dart';
import 'package:rpc_builders_supply/features/staff/vehicles/vehicles_screen.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

final _now = DateTime.now();
String _iso(Duration offset) => _now.add(offset).toUtc().toIso8601String();

/// Vehicles shaped like GET /api/vehicles.
final _vehicles = [
  {
    '_id': '665f00000000000000000001',
    'vehicleId': 'VEH-2026-0001',
    'vehicleName': 'Tata Signa 2823',
    'vehicleNo': 'TN38AB1234',
    'brand': 'Tata',
    'model': 'Signa',
    'vehicleType': 'Tipper',
    'fuelType': 'Diesel',
    'status': 'Active',
    'ownerName': 'RPC Builders Supply',
    'location': 'Main Yard / Site 1',
    'assignedDriver': 'Murugan',
    'driverContact': '9876543210',
    'mileageKm': 48210,
    'tollBalance': 320,
    'tollBalanceMinAlert': 500,
    'insuranceExpiryDate': _iso(const Duration(days: 12)),
    'fcExpiryDate': _iso(const Duration(days: -3)),
    'createdAt': _iso(Duration.zero),
  },
  {
    '_id': '665f00000000000000000002',
    'vehicleId': 'VEH-2026-0002',
    'vehicleName': 'Schwing Stetter Mixer',
    'vehicleNo': 'TN38CD5678',
    'vehicleType': 'Transit Mixer',
    'fuelType': 'Diesel',
    'status': 'Under Maintenance',
    'ownerName': 'RPC Builders Supply',
    'location': 'Site 4 — Saravanampatti',
    'mileageKm': 12000,
    'tollBalance': 2400,
    'createdAt': _iso(const Duration(days: -40)),
  },
];

class _FakeVehicles extends VehiclesRepository {
  _FakeVehicles() : super(ApiClient());

  /// The fields of the last saveVehicle call.
  Json? saved;

  @override
  Future<void> saveVehicle({String? id, required Json fields, Map<String, List<PickedUpload>> files = const {}}) async {
    saved = fields;
  }

  @override
  Future<List<Vehicle>> vehicles({
    String? search,
    String? vehicleType,
    String? status,
    String? expiryStatus,
  }) async => _vehicles.map(Vehicle.new).where((v) => status == null || v.status == status).toList();

  @override
  Future<FleetStats> stats() async => FleetStats({
    'fleet': {'total': 2, 'active': 1, 'underMaintenance': 1, 'idle': 0},
    'alerts': {
      'insuranceExpiring': 1,
      'insuranceExpired': 0,
      'fcExpiring': 0,
      'fcExpired': 1,
      'lowTollVehicles': 1,
      'totalCriticalAlerts': 3,
    },
  });

  @override
  Future<List<VehicleTimelineEntry>> recentTimeline({int limit = 100}) async => [
    VehicleTimelineEntry({
      '_id': 't1',
      'title': 'Fuel Refilled',
      'description': '80 L diesel logged',
      'performedBy': 'Murugan',
      'vehicleNo': 'TN38AB1234',
      'timestamp': _iso(Duration.zero),
      'createdAt': _iso(Duration.zero),
    }),
    VehicleTimelineEntry({
      '_id': 't2',
      'title': 'Vehicle Registered',
      'vehicleNo': 'TN38CD5678',
      'createdAt': _iso(const Duration(days: -40)),
    }),
  ];

  @override
  Future<List<VehicleExpense>> expenses({
    String? vehicleId,
    String? expenseType,
    String? search,
    DateTime? startDate,
    DateTime? endDate,
  }) async => [
    VehicleExpense({
      '_id': 'e1',
      'expenseId': 'EXP-100001',
      'vehicleId': '665f00000000000000000001',
      'vehicleNo': 'TN38AB1234',
      'vehicleName': 'Tata Signa 2823',
      'expenseType': 'Petrol / Fuel',
      'title': 'Diesel top-up at Indian Oil',
      'amount': 8200,
      'fuelLiters': 80,
      'fuelRatePerLiter': 102.5,
      'expenseDate': _iso(const Duration(days: -1)),
      'paymentMode': 'Cash',
    }),
  ];

  @override
  Future<ExpenseAnalytics> expenseAnalytics({String? vehicleId}) async => ExpenseAnalytics({
    'summary': {'totalAmount': 8200, 'totalExpensesCount': 1},
    'byCategory': [
      {'_id': 'Petrol / Fuel', 'totalAmount': 8200},
    ],
    'monthlyTrends': [],
  });

  @override
  Future<List<VehicleReminder>> reminders({String? vehicleId}) async => [
    VehicleReminder({
      '_id': 'r1',
      'vehicleId': '665f00000000000000000001',
      'vehicleNo': 'TN38AB1234',
      'vehicleName': 'Tata Signa 2823',
      'reminderType': 'FC_EXPIRY',
      'title': 'FC expired for TN38AB1234',
      'description': 'Fitness certificate expired 3 days ago.',
      'dueDate': _iso(const Duration(days: -3)),
      'status': 'Overdue',
      'severity': 'Critical',
    }),
  ];
}

class _FakeDocuments extends DocumentsRepository {
  _FakeDocuments() : super(ApiClient());

  static final _docs = [
    {
      '_id': 'd1',
      'title': 'Aadhaar - Ravi Kumar',
      'category': 'EMPLOYEE',
      'subType': 'AADHAAR',
      'documentNumber': '1234 5678 9012',
      'entityName': 'Ravi Kumar',
      'fileUrl': 'https://example.com/aadhaar.pdf',
      'fileName': 'aadhaar.pdf',
      'fileType': 'application/pdf',
      'fileSize': 240000,
      'status': 'VERIFIED',
      'createdAt': _iso(const Duration(days: -4)),
    },
    {
      '_id': 'd2',
      'title': 'Insurance Policy 2026',
      'category': 'VEHICLE',
      'subType': 'INSURANCE',
      'entityName': 'TN38AB1234',
      'fileUrl': 'https://example.com/policy.pdf',
      'fileName': 'policy.pdf',
      'fileType': 'application/pdf',
      'fileSize': 512000,
      'status': 'PENDING',
      'expiryDate': _iso(const Duration(days: 12)),
      'createdAt': _iso(const Duration(days: -2)),
    },
  ];

  @override
  Future<DocStats> stats() async => DocStats({
    'totalDocs': 42,
    'totalStorageBytes': 15 * 1024 * 1024,
    'categoryCounts': {'EMPLOYEE': 20, 'VEHICLE': 12, 'CUSTOMER': 5, 'VENDOR': 3, 'ASSET': 2, 'GENERAL': 0},
    'categorySizes': {'EMPLOYEE': 4096000, 'VEHICLE': 2048000},
    'expiringSoon': 1,
    'expired': 0,
  });

  @override
  Future<DocPage> documents({
    String? category,
    String? subType,
    String? entityId,
    String? status,
    String? search,
    int? expiringWithinDays,
    int? page,
    int? limit,
  }) async {
    var items = _docs.map(DocItem.new).toList();
    if (category != null) items = items.where((d) => d.category == category).toList();
    if (status != null) items = items.where((d) => d.status == status).toList();
    if (expiringWithinDays != null) items = items.where((d) => d.expiryState == ExpiryState.soon).toList();
    return DocPage(items, items.length, 1);
  }

  @override
  Future<List<EntityOption>> entities(String category) async => const [];

  @override
  Future<StaffReportStats> staffReportStats() async => StaffReportStats({
    'totalReports': 9,
    'todayReports': 2,
    'byType': {'DAILY_REPORT': 5},
  });

  @override
  Future<(List<StaffReport>, int)> staffReports({
    String? employeeId,
    String? reportType,
    String? status,
    String? search,
    DateTime? startDate,
    DateTime? endDate,
    int? page,
    int? limit,
  }) async => (
    [
      StaffReport({
        '_id': 'sr1',
        'employeeName': 'Ravi Kumar',
        'department': 'Dispatch',
        'reportType': 'ORDER_SHEET',
        'reportDate': _iso(Duration.zero),
        'title': 'Client orders for Monday',
        'summary': 'Three site orders confirmed',
        'status': 'REJECTED',
        'attachments': [
          {'fileUrl': 'https://example.com/a.pdf', 'fileName': 'a.pdf'},
        ],
      }),
    ],
    1,
  );
}

/// Planning records shaped like GET /api/planning/*.
final _planningLeads = [
  {
    '_id': 'l1',
    'leadNumber': 'PL-2026-0001',
    'clientName': 'Rajesh Kumar',
    'phone': '9876543210',
    'email': 'rajesh@example.com',
    'location': 'Coimbatore',
    'buildingType': 'Villa',
    'plotArea': '2400 sq.ft',
    'servicesRequired': ['2D Floor Plan', '3D Elevation & Render', 'Estimation & BOQ'],
    'estimatedBudget': 5000000,
    'priority': 'High',
    'status': 'Site Visit Scheduled',
    'followUps': [
      {'followUpType': 'Phone Call', 'discussionNotes': 'Called', 'status': 'Completed'},
    ],
  },
  {
    '_id': 'l2',
    'leadNumber': 'PL-2026-0002',
    'clientName': 'Meena S',
    'phone': '9000000000',
    'servicesRequired': ['2D Floor Plan'],
    'priority': 'Weird',
    'isConverted': true,
  },
];

final _planningTasks = [
  {
    '_id': 'w1',
    'workOrderNumber': 'WO-2026-0001',
    'projectTitle': 'Villa 2D Plan',
    'jobType': '2D Architectural Floor Plan',
    'status': 'Assigned',
    'priority': 'Medium',
    'deadline': _iso(const Duration(days: 3, hours: 1)),
    'assignedWorker': {'_id': 'u9', 'fullName': 'Arun Draftsman'},
    'adminReferenceDocs': [
      {'name': 'sketch.pdf', 'fileUrl': 'https://example.com/sketch.pdf', 'fileType': 'application/pdf'},
    ],
  },
  {
    '_id': 'w2',
    'workOrderNumber': 'WO-2026-0002',
    'projectTitle': 'Duplex Elevation',
    'jobType': '3D Elevation & Photorealistic Render',
    'status': 'Revision Requested',
    'priority': 'Urgent',
    'deadline': _iso(const Duration(days: -2)),
    'submissions': [
      {'versionNumber': 1, 'reviewStatus': 'Revision Requested', 'adminFeedback': 'Widen the window'},
    ],
  },
  {'_id': 'w3', 'workOrderNumber': 'WO-2026-0003', 'projectTitle': 'Done job', 'status': 'Completed'},
];

class _FakePlanning extends PlanningRepository {
  _FakePlanning() : super(ApiClient());

  @override
  Future<PlanningStats> stats() async => PlanningStats({
    'crm': {'totalLeads': 12, 'newLeads': 3, 'conversionRate': 25, 'todayFollowUpsCount': 2},
    'works': {'totalWorks': 9, 'activeWorks': 4, 'submittedWorks': 1, 'revisionWorks': 2},
  });

  @override
  Future<PlanningPage<PlanningLead>> leads({
    String? search,
    String? status,
    String? priority,
    String? buildingType,
    int page = 1,
    int limit = 30,
  }) async => PlanningPage(_planningLeads.map(PlanningLead.new).toList(), 2, 1);

  @override
  Future<PlanningPage<WorkOrder>> workOrders({
    String? search,
    String? status,
    String? priority,
    String? jobType,
    String? workerId,
    int page = 1,
    int limit = 30,
    bool mine = false,
  }) async => PlanningPage(_planningTasks.map(WorkOrder.new).toList(), 3, 1);
}

/// Vehicles whose expense analytics carry a three-month trend and two categories.
class _TrendVehicles extends _FakeVehicles {
  @override
  Future<ExpenseAnalytics> expenseAnalytics({String? vehicleId}) async => ExpenseAnalytics({
    'summary': {'totalAmount': 33000, 'totalExpensesCount': 3},
    'byCategory': [
      {'_id': 'Fuel', 'totalAmount': 15000},
      {'_id': 'Toll', 'totalAmount': 18000},
    ],
    'monthlyTrends': [
      {
        '_id': {'month': 10, 'year': 2026},
        'totalAmount': 12000,
        'fuelAmount': 5000,
      },
      {
        '_id': {'month': 11, 'year': 2026},
        'totalAmount': 9000,
        'fuelAmount': 4000,
      },
      {
        '_id': {'month': 12, 'year': 2026},
        'totalAmount': 15000,
        'fuelAmount': 6500,
      },
    ],
  });
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<Widget> _app(Widget home, {VehiclesRepository? vehicles}) async {
  final auth = _FakeAuth();
  await auth.debugSignInForTest({
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'roleName': 'SuperAdmin',
  });
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthController>.value(value: auth),
      Provider<VehiclesRepository>.value(value: vehicles ?? _FakeVehicles()),
      Provider<DocumentsRepository>.value(value: _FakeDocuments()),
      Provider<PlanningRepository>.value(value: _FakePlanning()),
    ],
    child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
  );
}

/// A KPI card breakdown line: [label] and [value] in the same row.
bool _kpiRow(String label, String value) => find
    .ancestor(of: find.text(label), matching: find.byType(Row))
    .evaluate()
    .any((row) => find.descendant(of: find.byWidget(row.widget), matching: find.text(value)).evaluate().isNotEmpty);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('vehicles list renders fleet cards, expenses and reminders', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _app(const VehiclesScreen()));
    await _settle(tester);

    expect(find.text('Vehicle Management'), findsOneWidget);
    expect(find.text('Vehicle Directory'), findsOneWidget);
    expect(find.text('Tata Signa 2823'), findsOneWidget);
    expect(find.text('TN38AB1234'), findsOneWidget);
    expect(find.text('Schwing Stetter Mixer'), findsOneWidget);
    expect(find.text('Tata Signa • Tipper • Diesel'), findsOneWidget);
    expect(find.text('Owner: RPC Builders Supply'), findsNWidgets(2));
    expect(find.text('1-2 of 2'), findsOneWidget);
    expect(find.text('FC: Expired'), findsOneWidget);
    expect(find.text('FC: -'), findsOneWidget);
    // The directory table has no "• Low" (only the dashboard table does).
    expect(find.text('₹320'), findsOneWidget);
    expect(find.textContaining('• Low'), findsNothing);
    expect(find.text('All Vehicle Types'), findsOneWidget);
    expect(find.text('All Statuses'), findsOneWidget);
    expect(find.text('Register Vehicle'), findsOneWidget);

    await tester.tap(find.text('Expense Tracker'));
    await _settle(tester);
    expect(find.text('Diesel top-up at Indian Oil'), findsOneWidget);
    expect(find.text('80 Litres @ ₹102.5/L • Station'), findsOneWidget);
    expect(find.text('TOTAL EXPENDITURE'), findsOneWidget);
    expect(find.text('ACTIVE VEHICLES RECORDED'), findsOneWidget);
    expect(find.text('All Expenses'), findsOneWidget);
    expect(find.text('Fuel (Petrol / Diesel)'), findsOneWidget);
    expect(find.text('Record Expense'), findsOneWidget);
    // The live tracker has no category chart.
    expect(find.text('Spend by Category'), findsNothing);

    final remindersTab = find.widgetWithText(Tab, 'Reminders & Alerts');
    await tester.ensureVisible(remindersTab);
    await tester.tap(remindersTab);
    await _settle(tester);
    expect(find.text('FC expired for TN38AB1234'), findsOneWidget);
    expect(find.text('CRITICAL ALERTS'), findsOneWidget);
    expect(find.text('All Alerts (1)'), findsOneWidget);
    expect(find.text('TOTAL PENDING ALERTS'), findsOneWidget);
    expect(find.text('FC EXPIRY'), findsOneWidget);
    expect(find.text('Log Renewal'), findsOneWidget);
    expect(find.text('Resolve'), findsOneWidget);
    expect(find.text('Check & Sync Expiries'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vehicle dashboard follows the Today preset like the web', (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _app(const VehicleDashboardScreen()));
    await _settle(tester);

    expect(find.text('Vehicle Management'), findsOneWidget);
    expect(find.textContaining('Attention Required:'), findsOneWidget);
    expect(find.textContaining('Insurance Expiries: 1, FC Expiries: 1, Low FASTag Balance: 1'), findsOneWidget);
    expect(find.textContaining('Today ('), findsOneWidget);
    // Only the vehicle created today counts.
    expect(find.text('Total Fleet Size'), findsOneWidget);
    expect(_kpiRow('Active', '1'), isTrue);
    expect(_kpiRow('Service', '0'), isTrue);
    expect(_kpiRow('Low Fastag', '1'), isTrue);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('1/1 Active'), findsOneWidget);
    expect(find.text('3 Alerts'), findsOneWidget);
    expect(find.text('View All (1)'), findsOneWidget);
    expect(find.text('Schwing Stetter Mixer'), findsNothing);
    expect(find.text('₹320 • Low'), findsOneWidget);
    expect(find.text('Tipper • Diesel • Main Yard / Site 1'), findsOneWidget);
    // Timeline events carry no amount, so the spend card reads ₹0.
    expect(find.text('Fleet Operating Spend'), findsOneWidget);
    expect(_kpiRow('Fuel', '₹0'), isTrue);
    expect(find.text('Fuel Refilled'), findsOneWidget);
    expect(find.text('Vehicle Registered'), findsNothing);
    expect(find.textContaining('• by Murugan'), findsOneWidget);
    expect(find.text('Expense Category Split'), findsOneWidget);
    expect(find.text('Sync Expiries'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vehicle dashboard charts: ₹ trend tooltip and category donut readout', (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _app(const VehicleDashboardScreen(), vehicles: _TrendVehicles()));
    await _settle(tester);

    // Two series: a legend, and no tooltip until a tap.
    final chart = find.byType(CartesianChart);
    expect(chart, findsOneWidget);
    expect(find.descendant(of: chart, matching: find.text('Total')), findsOneWidget);
    expect(find.descendant(of: chart, matching: find.text('Fuel')), findsOneWidget);
    final tip = find.byType(ChartTipCard);
    expect(tip, findsNothing);

    // Tap the last month: its label and both values in full rupees.
    final box = tester.getRect(chart);
    await tester.tapAt(Offset(box.right - 20, box.top + 60));
    await tester.pump();
    expect(find.descendant(of: tip, matching: find.text('12/2026')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('₹15,000')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('₹6,500')), findsOneWidget);

    // Category split: value and share per legend entry; tapping one shows it in the centre.
    final toll = find.text('Toll · ₹18,000 · 55%');
    expect(find.text('Fuel · ₹15,000 · 45%'), findsOneWidget);
    expect(toll, findsOneWidget);
    expect(find.text('₹33,000'), findsOneWidget);
    await tester.tap(toll);
    await tester.pump();
    expect(find.text('₹18,000'), findsOneWidget);
    expect(find.text('54.5%'), findsOneWidget);
    expect(find.text('₹33,000'), findsNothing);
    // A second tap on the same entry goes back to the total.
    await tester.tap(toll);
    await tester.pump();
    expect(find.text('₹33,000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('horizontal bar rows show value and share and a tap tooltip', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.panel(dark: false),
        home: const Scaffold(
          body: HorizontalBarChart(
            seriesName: 'Count',
            showShare: true,
            points: [ChartPoint('Pending', 30), ChartPoint('Completed', 10)],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('30 · 75%'), findsOneWidget);
    expect(find.text('10 · 25%'), findsOneWidget);

    await tester.tap(find.text('Pending'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Count', findRichText: true), findsOneWidget);
    expect(find.textContaining('of total', findRichText: true), findsOneWidget);
    // Let the tooltip time out.
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('register vehicle uses the web modal\'s four tabs', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final repo = _FakeVehicles();
    await tester.pumpWidget(await _app(const VehicleFormScreen(), vehicles: repo));
    await _settle(tester);

    for (final tab in [
      'General Details',
      'Insurance & FC Compliance',
      'Purchase & FASTag / Toll',
      'Documents & Attachments',
    ]) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(find.text('Cancel'), findsOneWidget);

    // From another tab, a missing required field brings General Details back.
    await tester.ensureVisible(find.text('Insurance & FC Compliance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Insurance & FC Compliance'));
    await tester.pumpAndSettle();
    expect(find.text('Insurance Details'), findsOneWidget);
    expect(find.text('Vehicle Name (Brand & Model)'), findsNothing);
    await tester.tap(find.text('Register Vehicle'));
    await tester.pumpAndSettle();
    expect(find.text('Vehicle Name (Brand & Model) is required'), findsOneWidget);
    expect(find.text('Vehicle Registration No. is required'), findsOneWidget);
    expect(repo.saved, isNull);

    Finder field(String label) => find.ancestor(of: find.textContaining(label), matching: find.byType(TextField));
    await tester.enterText(field('Vehicle Name').first, 'Tata Prima 2830.K');
    await tester.enterText(field('Vehicle Registration No.').first, 'TN 37 CW 9821');
    await tester.tap(find.text('Register Vehicle'));
    await tester.pumpAndSettle();
    expect(repo.saved, containsPair('vehicleName', 'Tata Prima 2830.K'));
    expect(repo.saved, containsPair('vehicleType', 'Heavy Truck'));
    expect(repo.saved, containsPair('ownerName', 'RPC Builders Supply'));
    expect(repo.saved, containsPair('tollBalanceMinAlert', '500'));
  });

  group('vehicle management formulas (live web)', () {
    final now = DateTime.now();
    String at(int days) => now.add(Duration(days: days)).toIso8601String();
    Vehicle v(String status, {String? createdAt, String? updatedAt}) =>
        Vehicle({'status': status, 'createdAt': ?createdAt, 'updatedAt': ?updatedAt});

    test('fleet KPIs count the vehicles in the date preset (createdAt || updatedAt)', () {
      final vehicles = [
        v('Active', createdAt: at(0)),
        v('Under Maintenance', updatedAt: at(0)),
        v('Idle / Parked', createdAt: at(-40)),
        v('service', createdAt: at(0)),
      ];
      final today = FleetDashboardStats(vehicles: vehicles, activity: const [], range: DatePresetValue.today);
      expect([today.total, today.active, today.underMaintenance, today.idle], [3, 1, 2, 0]);
      expect(today.availability, 33);

      final wide = FleetDashboardStats(
        vehicles: vehicles,
        activity: const [],
        range: DatePresetValue(
          DatePreset.custom,
          DateTimeRange(start: now.subtract(const Duration(days: 60)), end: now),
        ),
      );
      expect([wide.total, wide.active, wide.underMaintenance, wide.idle], [4, 1, 2, 1]);
      expect(wide.availability, 25);
      expect(
        FleetDashboardStats(vehicles: const [], activity: const [], range: DatePresetValue.today).availability,
        0,
      );
    });

    test('operating spend sums timeline amounts by category || type', () {
      final s = FleetDashboardStats(
        vehicles: const [],
        activity: [
          VehicleTimelineEntry({'amount': 100, 'category': 'Fuel refill', 'createdAt': at(0)}),
          VehicleTimelineEntry({'amount': 50, 'type': 'Service', 'date': at(0)}),
          VehicleTimelineEntry({'amount': 30, 'category': 'Toll', 'createdAt': at(0)}),
          VehicleTimelineEntry({'amount': 999, 'category': 'Fuel', 'createdAt': at(-40)}),
        ],
        range: DatePresetValue.today,
      );
      expect([s.totalSpent, s.fuelSpent, s.serviceSpent], [180, 100, 50]);
      expect(s.activity, hasLength(3));
    });

    test('charts fall back to the web placeholders without analytics', () {
      final s = FleetDashboardStats(vehicles: const [], activity: const [], range: DatePresetValue.today);
      expect(fleetTrend(null, s).map((p) => p.name), ['Prev 3M', 'Prev 2M', 'Current']);
      expect(fleetCategorySplit(null, s).map((p) => p.value), [100, 50]);
      final a = ExpenseAnalytics({
        'byCategory': [],
        'monthlyTrends': [
          {
            '_id': {'month': 11, 'year': 2026},
            'totalAmount': 900,
            'fuelAmount': 400,
            'serviceAmount': 100,
          },
        ],
      });
      expect(fleetTrend(a, s).single, (name: '11/2026', total: 900, fuel: 400, service: 100));
      expect(fleetCategorySplit(a, s), isEmpty);
    });

    test('expense tracker total prefers the analytics total; average uses it', () {
      final items = [
        VehicleExpense({'amount': 100, 'vehicleNo': 'A'}),
        VehicleExpense({'amount': 200, 'vehicleNo': 'A'}),
        VehicleExpense({'amount': 50, 'vehicleNo': 'B'}),
      ];
      final withAnalytics = ExpenseTotals(
        ExpenseAnalytics({
          'summary': {'totalAmount': 9001},
        }),
        items,
      );
      expect([withAnalytics.total, withAnalytics.records, withAnalytics.vehiclesRecorded], [9001, 3, 2]);
      expect(withAnalytics.average, 3000);
      final listOnly = ExpenseTotals(ExpenseAnalytics({'summary': {'totalAmount': 0}}), items);
      expect([listOnly.total, listOnly.average], [350, 117]);
      expect(ExpenseTotals(null, const []).average, 0);
    });

    test('reminder counts treat anything but Resolved as pending', () {
      VehicleReminder r(String type, String severity, String status, {String no = 'TN01'}) => VehicleReminder({
        'reminderType': type,
        'severity': severity,
        'status': status,
        'title': '$type alert',
        'vehicleNo': no,
      });
      final board = ReminderBoard([
        r('INSURANCE_EXPIRY', 'Critical', 'Overdue'),
        r('FC_EXPIRY', 'High', 'Resolved'),
        r('LOW_TOLL_BALANCE', 'High', 'Due Soon', no: 'TN38XY0001'),
        r('NEXT_SERVICE_DUE', 'Medium', 'Dismissed'),
      ]);
      expect([board.critical, board.high, board.pending], [1, 1, 3]);
      expect(board.tabCount(null), 4);
      expect(board.tabCount('FC_EXPIRY'), 0);
      expect(board.tabCount('NEXT_SERVICE_DUE'), 1);
      expect(board.filter(status: 'Resolved').single.reminderType, 'FC_EXPIRY');
      expect(board.filter(search: 'tn38').single.reminderType, 'LOW_TOLL_BALANCE');
      expect(board.filter(type: 'INSURANCE_EXPIRY', severity: 'High'), isEmpty);
    });

    test('validity bar and tag colours', () {
      expect(validityPercent(null), 0);
      expect(validityPercent(-2), 100);
      expect(validityPercent(0), 100);
      expect(validityPercent(12), 10);
      expect(validityPercent(200), 55);
      expect(validityPercent(800), 100);
      expect(expenseTypeTagColor('Toll / FASTag Recharge'), 'cyan');
      expect(expenseTypeTagColor('Toll / FASTag Recharge', withToll: false), 'blue');
      expect(expenseTypeTagColor('FC Renewal'), 'green');
      expect(reminderTypeTagColor('INSURANCE_EXPIRY'), 'volcano');
      expect(severityTagColor('Medium'), 'gold');
    });
  });

  testWidgets('documents hub shows the web KPIs, category cards and repository; tabs show their KPIs', (tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _app(const DocumentManagementScreen()));
    await _settle(tester);

    expect(find.text('Document Management'), findsOneWidget);
    expect(find.text('TOTAL ARCHIVED DOCUMENTS'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('15 MB'), findsOneWidget);
    expect(find.text('On Cloud'), findsOneWidget);
    // The live hub has no "Expiry Alerts" section.
    expect(find.text('Expiry Alerts'), findsNothing);
    expect(find.text('Document Categories & Submodules'), findsOneWidget);
    expect(find.text('Employee Documents'), findsWidgets);
    expect(find.text('Storage: Logs & Tables', findRichText: true), findsOneWidget);
    expect(find.text('Files: 20', findRichText: true), findsOneWidget);
    expect(find.text('Showing 2 of 2 documents'), findsOneWidget);
    expect(find.text('Aadhaar - Ravi Kumar'), findsOneWidget);
    expect(find.text('Insurance Policy 2026'), findsWidgets);
    expect(find.text('Upload Documents'), findsOneWidget);

    final vehicleTab = find.widgetWithText(Tab, 'Vehicle Documents');
    await tester.ensureVisible(vehicleTab);
    await tester.tap(vehicleTab);
    await _settle(tester);
    expect(find.text('Upload Vehicle Doc'), findsOneWidget);
    expect(find.text('EXPIRING SOON'), findsOneWidget);
    expect(find.text('Within 30d'), findsOneWidget);
    expect(find.textContaining('12d ·'), findsWidgets);
    expect(find.text('All Verification Status'), findsOneWidget);

    final reportsTab = find.widgetWithText(Tab, 'Staff Reports');
    await tester.ensureVisible(reportsTab);
    await tester.tap(reportsTab);
    await _settle(tester);
    expect(find.text('New Staff Report'), findsOneWidget);
    expect(find.text('TOTAL REPORTS LOGGED'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('Client orders for Monday'), findsOneWidget);
    expect(find.text('Revision Req.'), findsOneWidget);
    expect(find.text('1 file'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('document management formulas (live web)', () {
    final now = DateTime(2026, 12, 14, 10);
    DocItem doc(Map<String, dynamic> j) => DocItem(j);

    test('byte formatter matches the web (0 KB, trimmed decimals)', () {
      expect(docSizeLabel(0), '0 KB');
      expect(docSizeLabel(null), '0 KB');
      expect(docSizeLabel(500), '500 Bytes');
      expect(docSizeLabel(1536), '1.5 KB');
      expect(docSizeLabel(240000), '234.38 KB');
      expect(docSizeLabel(15 * 1024 * 1024), '15 MB');
    });

    test('en-IN dates', () {
      expect(docLocaleDate(DateTime(2026, 1, 5)), '5/1/2026');
      expect(docLocaleDateTime(DateTime(2026, 1, 5, 15, 4, 5)), '5/1/2026, 3:04:05 pm');
    });

    test('vehicle tab: expired / within 30 days / valid by ceil(days)', () {
      final items = [
        doc({'expiryDate': now.subtract(const Duration(days: 3)).toIso8601String()}),
        doc({'expiryDate': now.add(const Duration(days: 30)).toIso8601String()}),
        doc({'expiryDate': now.add(const Duration(days: 30, hours: 1)).toIso8601String()}),
        doc({}),
      ];
      final k = docTabKpis('VEHICLE', items, 0, now);
      expect(k.map((e) => e.$2), [4, 1, 1, 1]);
      expect(k.map((e) => e.$1), ['Total Documents', 'Valid Documents', 'Expiring Soon', 'Expired']);
    });

    test('customer tab: media by record fileType, LOGO counts as image', () {
      final items = [
        doc({'fileType': 'video/mp4'}),
        doc({'fileType': 'image/png'}),
        doc({'fileType': 'application/pdf', 'subType': 'LOGO'}),
        doc({'fileType': 'application/pdf'}),
      ];
      expect(docTabKpis('CUSTOMER', items, 7).map((e) => e.$2), [7, 1, 2, 1]);
    });

    test('employee / vendor / asset tab counts', () {
      final items = [
        doc({'status': 'VERIFIED', 'subType': 'INVOICE'}),
        doc({'status': 'PENDING', 'subType': 'WARRANTY'}),
        doc({'status': 'REJECTED', 'subType': 'MAINTENANCE_LOG'}),
        doc({'status': 'VERIFIED', 'subType': 'ASSET_IMAGE'}),
      ];
      expect(docTabKpis('EMPLOYEE', items, 0).map((e) => e.$2), [4, 2, 1, 1]);
      expect(docTabKpis('ASSET', items, 0).map((e) => e.$2), [4, 1, 2, 1]);
      expect(docVendorStatusTag('EXPIRED'), ('Pending', 'warning'));
      expect(docTypeTag('VEHICLE', 'UNKNOWN'), ('Other', 'default'));
      expect(docTypeTag('EMPLOYEE', 'EDUCATIONAL_CERTIFICATE').$1, 'Degree / Certificate');
    });

    test('staff report KPIs fall back to the loaded rows like the web', () {
      final rows = [
        StaffReport({'reportType': 'DAILY_REPORT'}),
        StaffReport({'reportType': 'ORDER_SHEET'}),
        StaffReport({'reportType': 'WEEKLY_SCHEDULE'}),
      ];
      expect(staffReportKpis(null, rows).map((e) => e.$2), [3, 0, 1, 2]);
      final stats = StaffReportStats({
        'totalReports': 40,
        'todayReports': 3,
        'byType': {'DAILY_REPORT': 0, 'WEEKLY_SCHEDULE': 0, 'ORDER_SHEET': 0},
      });
      // `??` keeps a 0 daily count; `||` replaces a 0 weekly+orders sum.
      expect(staffReportKpis(stats, rows).map((e) => e.$2), [40, 3, 0, 2]);
      expect(staffReportStatusTag('REJECTED'), ('Revision Req.', 'error'));
      expect(staffReportTypeLabel('OTHER'), 'OTHER');
    });
  });

  testWidgets('planning overview shows the web stat cards, workspaces and recent rows only', (tester) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _app(const PlanningOverviewScreen()));
    await _settle(tester);

    expect(find.text('Architect & Planning Services Hub'), findsOneWidget);
    expect(find.text('Total Planning Leads'), findsOneWidget);
    expect(find.text('(3 new)'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text("Today's Scheduled Follow-ups"), findsOneWidget);
    expect(find.text('Active Job Work Orders'), findsOneWidget);
    expect(find.text('(9 total)'), findsOneWidget);
    expect(find.text('Revisions Pending:'), findsOneWidget);
    expect(find.text('Launch Worker Portal'), findsOneWidget);
    expect(find.text('View All (12)'), findsOneWidget);
    expect(find.text('View All (9)'), findsOneWidget);
    // Raw status text, first two services + "+1", Follow Up action.
    expect(find.text('Site Visit Scheduled'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('Follow Up'), findsNWidgets(2));
    expect(find.text('Arun Draftsman'), findsNothing);
    expect(find.textContaining('Assigned To: Arun Draftsman'), findsOneWidget);
    // The mobile-only pipeline chart is gone.
    expect(find.text('Pipeline Snapshot'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('planning leads kanban groups leads into the eight web stages', (tester) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _app(const PlanningLeadsScreen()));
    await _settle(tester);

    expect(find.text('Planning CRM Leads & Follow-ups'), findsOneWidget);
    expect(find.text('Kanban Board'), findsOneWidget);
    expect(find.text('No leads in New Lead'), findsNothing); // l2 has no status → "New" column
    expect(find.text('No leads in Contacted'), findsOneWidget);
    expect(find.text('Est. Budget: ₹50,00,000'), findsOneWidget);
    expect(find.text('Log (1)'), findsOneWidget);
    expect(find.text('Project Assigned'), findsOneWidget);
    expect(find.text('Low'), findsOneWidget); // unknown priority shows "Low"

    await tester.tap(find.text('Table View'));
    await _settle(tester);
    expect(find.text('Site Visit'), findsOneWidget);
    expect(find.text('Budget: N/A'), findsOneWidget);
    expect(find.text('1-2 of 2 leads'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('job worker portal counts the loaded page and shows the worker labels', (tester) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(await _app(const MyTasksScreen()));
    await _settle(tester);

    expect(find.text('Job Work Person Portal'), findsOneWidget);
    expect(find.text('New Assigned'), findsOneWidget);
    expect(find.text('Revision Needed'), findsOneWidget);
    expect(find.text('Approved / Done'), findsOneWidget);
    expect(find.text('Revision Feedback from Admin:'), findsOneWidget);
    expect(find.text('View Files (1)'), findsOneWidget);
    expect(find.text('No docs attached'), findsNWidgets(2));
    expect(find.text('Start Working'), findsOneWidget);
    expect(find.text('Upload & Submit'), findsNWidgets(2));
    expect(find.text('in 3 days'), findsOneWidget);
    expect(find.text('2 days ago'), findsOneWidget);
    expect(find.text('1-3 of 3 assigned tasks'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lab shows only the web "under development" page', (tester) async {
    await tester.pumpWidget(await _app(const LabOverviewScreen()));
    await _settle(tester);
    expect(find.text('UNDER DEVELOPMENT'), findsOneWidget);
    expect(
      find.text('The Lab Module is currently under active development and will be available in an upcoming release.'),
      findsOneWidget,
    );
    expect(find.text('Return to Dashboard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('planning formulas (live web)', () {
    test('tags follow the web switch statements', () {
      expect(leadStatusTag('Requirement Analysis'), ('Requirements', 'geekblue'));
      expect(leadStatusTag('Odd'), ('Odd', 'default'));
      expect(overviewLeadStatusColor('Site Visit Scheduled'), 'processing');
      expect(priorityTag(''), ('Low', '#52c41a'));
      expect(workStatusTag('Submitted'), ('Submitted for Review', 'blue'));
      expect(workStatusTag('Cancelled'), ('Assigned', 'default'));
      expect(workStatusColorName('On Hold'), 'warning');
      expect(workStatusColorName('On Hold', onHold: false), 'default');
      expect(workerStatusTag('Submitted'), ('Under Admin Review', 'blue'));
      expect(leadFormStatusLabel('New'), 'New Lead');
      expect(leadFormStatusLabel('Requirement Analysis'), 'Requirement Analysis');
    });

    test('worker KPIs, kanban columns and overdue rule', () {
      final tasks = _planningTasks.map(WorkOrder.new).toList();
      final k = MyTaskKpis.of(tasks);
      expect([k.active, k.revisions, k.review, k.done], [1, 1, 0, 1]);
      expect(tasks[1].isOverdue, isTrue);
      expect(WorkOrder({'status': 'Approved', 'deadline': _iso(const Duration(days: -1))}).isOverdue, isFalse);
      expect(WorkOrder({'status': 'Approved', 'deadline': _iso(const Duration(days: -1))}).deadlinePassed, isTrue);
      final cols = kanbanColumns(_planningLeads.map(PlanningLead.new).toList());
      expect(cols.keys.length, 8);
      expect(cols['New']!.single.leadNumber, 'PL-2026-0002');
      expect(cols['Site Visit Scheduled']!.single.leadNumber, 'PL-2026-0001');
    });

    test('dayjs fromNow and file size', () {
      final now = DateTime(2026, 12, 15, 12);
      expect(dayjsFromNow(now.add(const Duration(seconds: 20)), now: now), 'in a few seconds');
      expect(dayjsFromNow(now.subtract(const Duration(minutes: 30)), now: now), '30 minutes ago');
      expect(dayjsFromNow(now.add(const Duration(minutes: 89, seconds: 40)), now: now), 'in an hour');
      expect(dayjsFromNow(now.add(const Duration(hours: 30)), now: now), 'in a day');
      expect(dayjsFromNow(now.add(const Duration(days: 3)), now: now), 'in 3 days');
      expect(dayjsFromNow(now.subtract(const Duration(days: 40)), now: now), 'a month ago');
      expect(dayjsFromNow(now.add(const Duration(days: 100)), now: now), 'in 3 months');
      expect(dayjsFromNow(now.subtract(const Duration(days: 800)), now: now), '2 years ago');
      expect(planningFileMb(0), '');
      expect(planningFileMb(1572864), '1.50 MB');
    });
  });
}
