import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/home/staff_home_screen.dart';
import 'package:rpc_builders_supply/features/staff/orders/orders_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart'
    show CartesianChart, ChartTipCard, InteractiveDonut;
import 'package:rpc_builders_supply/features/staff/widgets/staff_widgets.dart' show StaffAvatar;
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

/// Overview payload shaped like GET /dashboard/overview for a super admin.
final _overview = <String, dynamic>{
  'designation': 'SuperAdmin',
  'isSuperAdmin': true,
  'superAdminSummary': {
    'monthlyRevenueTrend': [
      for (final (m, r, c) in [
        ('Jul', 0, 0),
        ('Aug', 0, 0),
        ('Sep', 1200, 800),
        ('Oct', 52000, 30000),
        ('Nov', 120000, 90000),
        ('Dec', 220000, 140000),
      ])
        {'month': '$m 26', 'revenue': r, 'collected': c},
    ],
    'monthlyLeadsTrend': [
      for (final (m, l) in [('Jul', 2), ('Aug', 5), ('Sep', 40), ('Oct', 120), ('Nov', 360), ('Dec', 30)])
        {'month': '$m 26', 'leads': l},
    ],
    'leadsBySource': [
      {'name': 'website', 'value': 3},
      {'name': 'indiamart', 'value': 9},
    ],
    'topCustomers': [
      {'name': 'Ramesh Kumar', 'ordersCount': 3, 'totalSpent': 182000},
    ],
    'recentActivity': [
      {
        'id': 'lead-1',
        'module': 'CRM Leads',
        'customerName': 'Sathish Constructions',
        'leadId': 'LD-0027',
        'description': 'Website Inquiry • Coimbatore • 9876543210',
        'badge': 'New Lead',
        'badgeColor': 'orange',
        'timestamp': DateTime.now().subtract(const Duration(minutes: 12)).toIso8601String(),
      },
    ],
  },
  'salesPurchase': {
    'kpis': {'totalLeads': 27, 'totalOrders': 6},
    'charts': {
      'ordersByStatus': [
        {'name': 'Pending', 'value': 4},
        {'name': 'Delivered', 'value': 2},
      ],
    },
  },
  'vendor': {
    'kpis': {'totalVendors': 5},
  },
  'website': {
    'kpis': {'totalProducts': 148},
  },
  'hr': {
    'kpis': {'totalEmployees': 21},
  },
};

class _FakeStaffRepository extends StaffRepository {
  _FakeStaffRepository() : super(ApiClient());

  int totalLeads = 27;
  int unread = 3;
  List<Json>? recentActivities;
  List<String>? allowedModules;
  Completer<void>? gate;
  int loads = 0;
  String? startDate;
  String? endDate;

  @override
  Future<Json> dashboardOverview({String? startDate, String? endDate}) async {
    loads++;
    this.startDate = startDate;
    this.endDate = endDate;
    if (gate != null) await gate!.future;
    final sp = _overview['salesPurchase'] as Map<String, dynamic>;
    final sa = _overview['superAdminSummary'] as Map<String, dynamic>;
    return {
      ..._overview,
      'allowedModules': ?allowedModules,
      'superAdminSummary': {
        ...sa,
        if (recentActivities != null) 'recentActivity': recentActivities,
      },
      'salesPurchase': {
        ...sp,
        'kpis': {...(sp['kpis'] as Map<String, dynamic>), 'totalLeads': totalLeads},
      },
    };
  }

  @override
  Future<int> unreadCount() async => unread;
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

/// GET /attendance and /attendance/me-context, for the punch card.
class _PunchApi extends ApiClient {
  _PunchApi({this.allowSelfie = false, this.allowGeolocation = true});

  final bool allowSelfie;
  final bool allowGeolocation;
  final gets = <String>[];
  final posts = <(String, Object?)>[];
  Json? todayRecord;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    gets.add(path);
    return switch (path) {
      '/attendance/me-context' => {
        'success': true,
        'data': {
          'employee': {
            'employeeId': 'EMP-004',
            'firstName': 'Travis',
            'lastName': 'Head',
            'designation': 'Dispatch',
            'branch': 'Geniebox',
          },
          'branches': <Json>[],
          'shift': {'allowSelfie': allowSelfie, 'allowGeolocation': allowGeolocation},
        },
      },
      '/attendance' => {'success': true, 'data': [?todayRecord]},
      _ => {'success': true, 'data': <Json>[]},
    };
  }

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) async {
    posts.add((path, body));
    final map = asJson(body);
    final now = DateTime.now();
    final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    if (path == '/attendance/punch-in') {
      todayRecord = {
        'employeeId': map['employeeId'],
        'attendanceDate': today,
        'checkInTime': map['checkInTime'] ?? '09:00',
      };
      return {'success': true, 'data': todayRecord};
    }
    if (path == '/attendance/punch-out') {
      todayRecord = {
        ...?todayRecord,
        'checkOutTime': map['checkOutTime'] ?? '18:00',
        'totalWorkingHours': 9,
      };
      return {'success': true, 'data': todayRecord};
    }
    return {'success': true, 'data': <String, dynamic>{}};
  }
}

/// A Dispatch Executive, as /auth/panel/me returns one.
const _dispatchUser = {
  '_id': 'u4',
  'fullName': 'Travis Head',
  'roleName': 'Dispatch Executive',
  'designation': 'Dispatch',
  'employeeId': 'EMP-004',
};

/// The bottom sheet's copy of [text] (the dashboard behind it may show the
/// same words).
Finder _inSheet(String text) => find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<_FakeStaffRepository> pumpDashboard(
    WidgetTester tester, {
    int totalLeads = 27,
    int unread = 3,
    List<Json>? recentActivities,
    Duration wait = const Duration(seconds: 2),
  }) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final auth = _FakeAuth();
    // Signed-in super admin, as /auth/panel/me returns it.
    await auth.debugSignInForTest({
      '_id': 'u1',
      'fullName': 'Super Admin',
      'email': 'superadmin@rpcbuilders.com',
      'roleName': 'SuperAdmin',
    });
    final api = ApiClient();
    final repo = _FakeStaffRepository()
      ..totalLeads = totalLeads
      ..unread = unread
      ..recentActivities = recentActivities;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<AuthController>.value(value: auth),
          Provider<StaffRepository>.value(value: repo),
          ChangeNotifierProvider(create: (_) => ThemeController()),
          ChangeNotifierProvider(create: (_) => NotificationCenter(auth, repo)),
        ],
        child: MaterialApp(theme: AppTheme.panel(dark: false), home: const StaffHomeScreen()),
      ),
    );
    await tester.pump();
    // By default, let the blocks reveal and their numbers finish counting up.
    await tester.pump(wait);
    return repo;
  }

  Future<void> pickView(WidgetTester tester, String label) async {
    await tester.tap(find.text('Overview').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.ensureVisible(_inSheet(label));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(_inSheet(label));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('super admin overview shows the web module cards and panels without overflow', (tester) async {
    final repo = await pumpDashboard(tester);

    for (final label in [
      'CRM & Sales',
      'Order Management',
      'Vendor Management',
      'Website Management',
      'HR Management',
      'Account Management',
      'Inventory Management',
      'Vehicle Management',
      'User Management',
      'Revenue & collections',
      'Lead intake',
      'Orders by status',
      'Lead sources',
      'Top clients',
      'Recent activity',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // Modules hidden from the menu (hiddenMenuModules) get no card.
    for (final hidden in ['Documents', 'Architect & Planning', 'Lab Management']) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    // Every module card shows its figure (the "Coming soon" demo scope is off).
    expect(find.text('27'), findsOneWidget, reason: 'CRM & Sales → leads');
    expect(find.text('148'), findsOneWidget, reason: 'Website Management → products');
    expect(find.text('Products'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('IndiaMART'), findsOneWidget, reason: 'lead source label');
    expect(find.text('Sathish Constructions · #LD-0027'), findsOneWidget);
    expect(find.text('12 minutes ago'), findsOneWidget, reason: 'web relative time');
    // The web's date filter (Today by default); no Refresh button.
    expect(find.textContaining('Today ('), findsOneWidget);
    expect(find.text('Refresh'), findsNothing);
    expect(find.byType(RefreshIndicator), findsOneWidget);
    // Today's dates go to the server.
    final now = DateTime.now();
    expect(repo.startDate, DateTime(now.year, now.month, now.day).toUtc().toIso8601String());
    expect(DateTime.parse(repo.endDate!).toLocal().day, now.day);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview charts answer a tap with the web tooltip figures', (tester) async {
    await pumpDashboard(tester);
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Finder inTip(String text) => find.descendant(of: find.byType(ChartTipCard), matching: find.text(text));

    // Revenue & collections: the month, then each series in formatCurrency.
    final revenue = tester.getRect(find.byType(CartesianChart).first);
    await tester.tapAt(Offset(revenue.right - 12, revenue.top + 80));
    await settle();
    expect(find.byType(ChartTipCard), findsOneWidget);
    expect(inTip('Dec 26'), findsOneWidget);
    expect(inTip('₹2,20,000'), findsOneWidget);
    expect(inTip('Invoiced'), findsOneWidget);
    expect(inTip('₹1,40,000'), findsOneWidget);
    expect(inTip('Collected'), findsOneWidget);

    // Lead intake: "N leads" (the revenue tooltip closes).
    final leads = tester.getRect(find.byType(CartesianChart).at(1));
    await tester.tapAt(Offset(leads.right - 12, leads.top + 120));
    await settle();
    expect(find.byType(ChartTipCard), findsOneWidget);
    expect(inTip('30 leads'), findsOneWidget);
    expect(inTip('New leads'), findsOneWidget);

    // Orders by status: the slice at 3 o'clock is Pending (4 of 6).
    await tester.tapAt(tester.getCenter(find.byType(InteractiveDonut)) + const Offset(75, 0));
    await settle();
    expect(find.text('66.7%'), findsOneWidget);
    // Its legend row selects a slice too.
    await tester.tap(find.text('Delivered'));
    await settle();
    expect(find.text('33.3%'), findsOneWidget);
    expect(find.text('66.7%'), findsNothing);

    // Lead sources: the source, "9 inquiries" and its share.
    await tester.tap(find.text('IndiaMART'));
    await settle();
    expect(find.textContaining('9 inquiries'), findsOneWidget);
    expect(find.textContaining('75%  of all inquiries'), findsOneWidget);
    // Let the tooltip time out.
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('picking a date range reloads the figures for it', (tester) async {
    final repo = await pumpDashboard(tester);

    await tester.tap(find.textContaining('Today ('));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    for (final label in ['Today', 'Last Week', 'This Month', 'This Year', 'Custom']) {
      expect(_inSheet(label), findsOneWidget, reason: label);
    }

    // Hold the answer so the loading state can be checked.
    repo
      ..totalLeads = 41
      ..gate = Completer<void>();
    await tester.tap(_inSheet('This Month'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final now = DateTime.now();
    expect(repo.startDate, DateTime(now.year, now.month).toUtc().toIso8601String());
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('This Month: 01 '), findsOneWidget);
    expect(find.text('27'), findsOneWidget, reason: 'the old figures stay until the new ones arrive');

    repo.gate!.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('41'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a custom range applies only once both dates are set', (tester) async {
    await pumpDashboard(tester);

    await tester.tap(find.textContaining('Today ('));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(_inSheet('Custom'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(_inSheet('From Date'), findsOneWidget);
    expect(_inSheet('To Date'), findsOneWidget);
    final apply = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'));
    expect(apply.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pulling down reloads the figures and counts them to the new values', (tester) async {
    final repo = await pumpDashboard(tester);
    final before = repo.loads;

    // Hold the next answer so the loading state can be checked.
    repo
      ..totalLeads = 41
      ..gate = Completer<void>();
    // The test screen is very tall; the pull must pass a sixth of its height.
    await tester.fling(find.text('Revenue & collections'), const Offset(0, 1200), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(repo.loads, before + 1);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(find.text('27'), findsOneWidget, reason: 'the old figures stay until the new ones arrive');

    repo.gate!.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(find.text('41'), findsOneWidget);
    expect(find.text('27'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dashboard picker lists the web views and opens each one', (tester) async {
    await pumpDashboard(tester);

    await tester.tap(find.text('Overview').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    for (final label in [
      'Overview',
      'CRM & Sales',
      'Order Management',
      'Vendor Management',
      'Website Management',
      'HR Management',
      'Account Management',
      'Inventory Management',
      'Vehicle Management',
      'User Management',
    ]) {
      expect(_inSheet(label), findsOneWidget, reason: label);
    }
    // The modules hidden from the menu are not offered here either.
    for (final hidden in ['Documents', 'Architect & Planning', 'Lab Management']) {
      expect(_inSheet(hidden), findsNothing, reason: hidden);
    }
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // A module: its own dashboard, under the picker.
    await pickView(tester, 'Order Management');
    expect(find.text('Coming soon — available in an upcoming update'), findsNothing);
    expect(find.byType(OrdersDashboardScreen), findsOneWidget);
    // One bar only: the module's own bar is left out under the picker.
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Order Management Dashboard'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a figure counts up to its value, written plain like the web card', (tester) async {
    await pumpDashboard(tester, totalLeads: 1000, wait: const Duration(milliseconds: 150));
    expect(find.text('1000'), findsNothing, reason: 'still counting');
    await tester.pump(const Duration(seconds: 2));
    // The web puts the raw number in the card: no thousands separator.
    expect(find.text('1000'), findsOneWidget);
    expect(find.text('1,000'), findsNothing);
  });

  testWidgets('a failed first load shows the web alert with Retry', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final auth = _FakeAuth();
    await auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Super Admin', 'roleName': 'SuperAdmin'});
    final repo = _FailingStaffRepository();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: ApiClient()),
          ChangeNotifierProvider<AuthController>.value(value: auth),
          Provider<StaffRepository>.value(value: repo),
          ChangeNotifierProvider(create: (_) => ThemeController()),
          ChangeNotifierProvider(create: (_) => NotificationCenter(auth, repo)),
        ],
        child: MaterialApp(theme: AppTheme.panel(dark: false), home: const StaffHomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text("Couldn't load dashboard data"), findsOneWidget);
    expect(find.text("The server didn't respond. Check your connection and try again."), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('greeting with wave emoji stays on a single line', (tester) async {
    await pumpDashboard(tester);
    final greetingFinder = find.textContaining('Super Admin 👋');
    expect(greetingFinder, findsOneWidget);
    final greetingText = tester.widget<Text>(greetingFinder);
    expect(greetingText.maxLines, 1);
    expect(find.ancestor(of: greetingFinder, matching: find.byType(FittedBox)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('app bar 99+ notification badge stays clear of profile avatar', (tester) async {
    await pumpDashboard(tester, unread: 150);
    final badgeRect = tester.getRect(find.text('99+'));
    final avatarRect = tester.getRect(find.byType(StaffAvatar));
    final appBarRect = tester.getRect(find.byType(AppBar));
    expect(badgeRect.right, lessThan(avatarRect.left));
    expect(badgeRect.top, greaterThanOrEqualTo(appBarRect.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent activity caps box to 4 items and scrolls to show all', (tester) async {
    final activities = [
      for (var i = 1; i <= 8; i++)
        {
          'id': 'lead-$i',
          'module': 'CRM Leads',
          'customerName': 'Activity Lead $i',
          'leadId': 'LD-000$i',
          'description': 'Website Inquiry • Coimbatore • 987654321$i',
          'badge': 'Untouched',
          'badgeColor': 'orange',
          'timestamp': DateTime.now().subtract(Duration(minutes: i * 5)).toIso8601String(),
        },
    ];
    await pumpDashboard(tester, recentActivities: activities);

    final listFinder = find.descendant(
      of: find.byType(ConstrainedBox),
      matching: find.byType(ListView),
    ).last;
    final boxRect = tester.getRect(listFinder);
    expect(boxRect.height, lessThanOrEqualTo(305));
    expect(find.text('Activity Lead 1 · #LD-0001'), findsOneWidget);
    expect(find.text('Activity Lead 8 · #LD-0008'), findsNothing);

    await tester.dragUntilVisible(
      find.text('Activity Lead 8 · #LD-0008'),
      listFinder,
      const Offset(0, -150),
    );
    expect(find.text('Activity Lead 8 · #LD-0008'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('punch card (the web AdminDashboard EmployeePunchCard)', () {
    Future<_PunchApi> pumpStaff(WidgetTester tester, StaffRepository repo, {_PunchApi? customApi}) async {
      // A phone screen, so an overflow shows.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      final auth = _FakeAuth();
      await auth.debugSignInForTest(_dispatchUser);
      final api = customApi ?? _PunchApi();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<ApiClient>.value(value: api),
            ChangeNotifierProvider<AuthController>.value(value: auth),
            Provider<StaffRepository>.value(value: repo),
            ChangeNotifierProvider(create: (_) => ThemeController()),
            ChangeNotifierProvider(create: (_) => NotificationCenter(auth, repo)),
          ],
          child: MaterialApp(theme: AppTheme.panel(dark: false), home: const StaffHomeScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      return api;
    }

    testWidgets('a staff member punches and takes breaks from the Dashboard, on every view', (tester) async {
      final api = await pumpStaff(tester, _FakeStaffRepository()..allowedModules = ['order-management']);
      expect(find.text('Punch In'), findsOneWidget);
      expect(find.text('Start Break'), findsOneWidget);
      expect(find.text('Leave Request'), findsOneWidget);
      expect(api.gets, containsAll(['/attendance', '/attendance/me-context']));

      // A module's dashboard keeps the card above it.
      await pickView(tester, 'Order Management');
      expect(find.byType(OrdersDashboardScreen), findsOneWidget);
      expect(find.text('Punch In'), findsOneWidget);
      expect(find.text('Start Break'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the card shows even when the figures fail to load', (tester) async {
      await pumpStaff(tester, _FailingStaffRepository());
      expect(find.text("Couldn't load dashboard data"), findsOneWidget);
      expect(find.text('Punch In'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('super admin gets no card, as on the web', (tester) async {
      await pumpDashboard(tester);
      expect(find.text('Punch In'), findsNothing);
      expect(find.text('Start Break'), findsNothing);
    });

    testWidgets('Allow Geolocation and Allow Selfie off: Punch In and Punch Out need neither location nor selfie', (
      tester,
    ) async {
      final api = await pumpStaff(
        tester,
        _FakeStaffRepository()..allowedModules = ['order-management'],
        customApi: _PunchApi(allowSelfie: false, allowGeolocation: false),
      );

      await tester.tap(find.text('Punch In'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(api.posts.length, 1);
      expect(api.posts[0].$1, '/attendance/punch-in');
      final inBody = api.posts[0].$2 as Map;
      expect(inBody['employeeId'], 'EMP-004');
      expect(inBody.containsKey('latitude'), isFalse);
      expect(inBody.containsKey('longitude'), isFalse);
      expect(api.gets.where((p) => p.contains('/attendance/face')), isEmpty);
      expect(find.text('Punch Out'), findsOneWidget);

      await tester.tap(find.text('Punch Out'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(api.posts.length, 2);
      expect(api.posts[1].$1, '/attendance/punch-out');
      final outBody = api.posts[1].$2 as Map;
      expect(outBody['employeeId'], 'EMP-004');
      expect(outBody.containsKey('latitude'), isFalse);
      expect(outBody.containsKey('longitude'), isFalse);
      expect(api.gets.where((p) => p.contains('/attendance/face')), isEmpty);
      expect(find.text('Punched Out'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FailingStaffRepository extends StaffRepository {
  _FailingStaffRepository() : super(ApiClient());

  @override
  Future<Json> dashboardOverview({String? startDate, String? endDate}) async => throw ApiException('down');

  @override
  Future<int> unreadCount() async => 0;
}
