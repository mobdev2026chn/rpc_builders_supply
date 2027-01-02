import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/features/staff/permissions.dart';
import 'package:rpc_builders_supply/features/staff/staff_nav.dart';
import 'package:rpc_builders_supply/features/staff/widgets/staff_widgets.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('drawer scrolls down to the last opened bottom entry and highlights it', (tester) async {
    tester.view.physicalSize = const Size(1080, 1800);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final auth = _FakeAuth();
    await auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Super Admin', 'roleName': 'SuperAdmin'});

    // System Settings is the last entry of the super-admin menu.
    staffNavSelection.value = ModuleKeys.settings;
    final scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: MaterialApp(
          theme: AppTheme.panel(dark: false),
          home: Scaffold(key: scaffoldKey, drawer: const StaffDrawer(), body: const SizedBox()),
        ),
      ),
    );
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).last);
    expect(scrollable.position.pixels, greaterThan(0), reason: 'drawer should have scrolled down');

    final settings = find.text('System Settings');
    expect(settings, findsOneWidget);
    final rect = tester.getRect(settings);
    expect(rect.bottom, lessThanOrEqualTo(tester.view.physicalSize.height / tester.view.devicePixelRatio));
    expect(tester.takeException(), isNull);

    // A sub-menu entry expands its module.
    staffNavSelection.value = '${ModuleKeys.crm}/agents';
    scaffoldKey.currentState!.closeDrawer();
    await tester.pumpAndSettle();
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Agent Management'), findsOneWidget);
  });

  testWidgets('drawer hides Documents, Planning, Lab and Payment Details for now', (tester) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final auth = _FakeAuth();
    await auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Super Admin', 'roleName': 'SuperAdmin'});
    staffNavSelection.value = '';
    final scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: MaterialApp(
          theme: AppTheme.panel(dark: false),
          home: Scaffold(key: scaffoldKey, drawer: const StaffDrawer(), body: const SizedBox()),
        ),
      ),
    );
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();

    for (final hidden in ['Documents', 'Architect & Planning', 'Lab Management', 'Payment Details']) {
      expect(find.text(hidden, skipOffstage: false), findsNothing, reason: '$hidden should be hidden');
    }
    for (final shown in ['CRM & Sales', 'Order Management', 'Vendor Management', 'Inventory Management', 'Vehicle Management', 'HR Management', 'Account Management', 'OverAll Reports']) {
      expect(find.text(shown), findsWidgets, reason: '$shown should still show');
    }
    // ADDITIONAL MODULES only held Payment Details for super admins.
    expect(find.text('ADDITIONAL MODULES', skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back from a page opened from the menu returns to the menu, not the bare dashboard', (tester) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final auth = _FakeAuth();
    await auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Super Admin', 'roleName': 'SuperAdmin'});
    staffNavSelection.value = '';
    final scaffoldKey = GlobalKey<ScaffoldState>();
    final router = GoRouter(
      initialLocation: '/staff',
      routes: [
        GoRoute(
          path: '/staff',
          builder: (_, _) => Scaffold(key: scaffoldKey, drawer: const StaffDrawer(), body: const Text('Dashboard body')),
        ),
        GoRoute(
          path: findNavModule(ModuleKeys.reports)!.mobileRoute,
          builder: (_, _) => Scaffold(appBar: AppBar(), body: const Text('Reports page')),
        ),
        GoRoute(
          path: '/staff/orders/tracking',
          builder: (_, _) => Scaffold(appBar: AppBar(), body: const Text('Tracking page')),
        ),
      ],
    );
    router.routerDelegate.addListener(() => markStaffNavFromRouter(router));
    addTearDown(router.dispose);
    addTearDown(() => staffNavSelection.value = 'dashboard');
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: MaterialApp.router(theme: AppTheme.panel(dark: false), routerConfig: router),
      ),
    );
    FontWeight? weight(String label) => tester.widget<Text>(find.text(label).last).style?.fontWeight;

    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.text('OverAll Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Reports page'), findsOneWidget);
    expect(scaffoldKey.currentState!.isDrawerOpen, isFalse);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Reports page'), findsNothing);
    expect(scaffoldKey.currentState!.isDrawerOpen, isTrue);
    // The menu that opens again highlights the page just left.
    expect(weight('OverAll Reports'), FontWeight.w700);

    // The same for a sub-menu entry: its group is open and the entry marked.
    await tester.tap(find.text('Order Management').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order Tracking'));
    await tester.pumpAndSettle();
    expect(find.text('Tracking page'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(scaffoldKey.currentState!.isDrawerOpen, isTrue);
    expect(weight('Order Tracking'), FontWeight.w700);
    expect(weight('OverAll Reports'), FontWeight.w500);
    expect(tester.takeException(), isNull);
  });

  group('menu grouping (web AdminLayout ewe)', () {
    Map<String, dynamic> view(String module) => {
      'module': module,
      'actions': {'view': true, 'create': false, 'update': false, 'delete': false},
    };
    Permissions perms(List<String> modules) => Permissions.of(
      AppUser({'_id': 'u2', 'fullName': 'Staff', 'role': {'name': 'Custom', 'permissions': modules.map(view).toList()}},
          SessionType.staff),
    );

    test('single-page module buckets follow the order their first module has in the menu', () {
      final p = perms(['notification-management', 'reports']);
      expect(buildNavGroups(p).map((g) => g.title), [
        'HR MANAGEMENT', // attendance self-service: every staff user has it
        'BUSINESS MONITORING', // Analytics & Reports comes first in the menu
        'BUSINESS ADMINISTRATION', // Notifications
      ]);
    });

    test('hidden menu modules are left out for every user', () {
      expect(hiddenMenuModules, {
        ModuleKeys.documents,
        ModuleKeys.planning,
        ModuleKeys.lab,
        ModuleKeys.payments,
      });
      final p = perms([
        'document-management',
        'planning-module',
        'lab-module',
        'payment-transactions',
        'reports',
      ]);
      final groups = buildNavGroups(p);
      // HR stays: its attendance self-service is open to every staff user.
      expect(groups.map((g) => g.title), ['HR MANAGEMENT', 'BUSINESS MONITORING']);
      expect(groups.expand((g) => g.modules).map((m) => m.key), [ModuleKeys.hr, ModuleKeys.reports]);
      // The entries themselves (and their routes) are kept.
      for (final key in hiddenMenuModules) {
        expect(findNavModule(key), isNotNull);
      }
    });

    test('vehicle sub-menu labels match the web', () {
      expect(findNavModule(ModuleKeys.vehicles)!.children.map((c) => c.label), ['Dashboard', 'Vehicle']);
    });

    test('super admin nav groups & module order match the web sidebar', () {
      final p = Permissions.of(AppUser({'_id': 'u1', 'fullName': 'Admin', 'roleName': 'SuperAdmin'}, SessionType.staff));
      final groups = buildNavGroups(p);
      expect(groups.map((g) => g.title), [
        'BUSINESS FLOW',
        'BUSINESS CONTROL',
        'BUSINESS MONITORING',
        'BUSINESS ADMINISTRATION',
      ]);
      expect(groups[1].modules.map((m) => m.label), ['Inventory Management', 'Vehicle Management']);
      expect(groups[2].modules.map((m) => m.label), ['HR Management', 'Account Management', 'OverAll Reports']);
    });

    test('HR sub-menu matches the web including Salary', () {
      final hr = findNavModule(ModuleKeys.hr)!;
      expect(hr.children.map((c) => c.label), [
        'Dashboard',
        'Employees',
        'Interviews',
        'Attendance',
        'Request',
        'Salary',
        'Assets',
        'HR Settings',
      ]);
      expect(hr.children.map((c) => c.mobileRoute), [
        '/staff/hr',
        '/staff/hr/employees',
        '/staff/hr/interviews',
        '/staff/hr/attendance',
        '/staff/hr/requests',
        '/staff/hr/salary',
        '/staff/hr/assets',
        '/staff/hr/settings',
      ]);
    });
  });

  testWidgets('pages pushed from outside the menu are highlighted in it, sub-menus too', (tester) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    addTearDown(() => staffNavSelection.value = 'dashboard');

    final auth = _FakeAuth();
    await auth.debugSignInForTest({'_id': 'u1', 'fullName': 'Super Admin', 'roleName': 'SuperAdmin'});
    staffNavSelection.value = 'dashboard';
    final scaffoldKey = GlobalKey<ScaffoldState>();
    Widget page(String text) => Scaffold(appBar: AppBar(), body: Text(text));
    final router = GoRouter(
      initialLocation: '/staff',
      routes: [
        GoRoute(
          path: '/staff',
          builder: (_, _) => Scaffold(key: scaffoldKey, drawer: const StaffDrawer(), body: const Text('Dashboard body')),
        ),
        GoRoute(path: '/staff/settings/integrations/:id', builder: (_, _) => page('Integration page')),
        GoRoute(path: '/staff/orders/flow', builder: (_, _) => page('Order flow page')),
      ],
    );
    // As the app does (app.dart).
    router.routerDelegate.addListener(() => markStaffNavFromRouter(router));
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: MaterialApp.router(theme: AppTheme.panel(dark: false), routerConfig: router),
      ),
    );

    Future<FontWeight?> weightInMenu(String label) async {
      scaffoldKey.currentState!.openDrawer();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      final weight = tester.widget<Text>(find.text(label)).style?.fontWeight;
      scaffoldKey.currentState!.closeDrawer();
      await tester.pumpAndSettle();
      return weight;
    }

    // Opened by a link (a push), not from the menu; then back to the dashboard.
    router.push('/staff/settings/integrations/whatsapp');
    await tester.pumpAndSettle();
    expect(staffNavSelection.value, ModuleKeys.settings);
    router.pop();
    await tester.pumpAndSettle();
    expect(await weightInMenu('System Settings'), FontWeight.w700, reason: 'highlighted');

    // A sub-menu page: its module opens with the entry highlighted.
    router.push('/staff/orders/flow');
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(staffNavSelection.value, '${ModuleKeys.orders}/orders-flow');
    expect(await weightInMenu('Order Flow Architecture'), FontWeight.w700);
    expect(await weightInMenu('System Settings'), isNot(FontWeight.w700));
    expect(tester.takeException(), isNull);
  });

  test('the menu highlight follows the page opened last, however it was reached', () {
    addTearDown(() => staffNavSelection.value = 'dashboard');
    String mark(String route) {
      markStaffNavRoute(route);
      return staffNavSelection.value;
    }

    expect(mark('/staff/settings'), ModuleKeys.settings);
    // A page under an entry marks that entry; the query is ignored.
    expect(mark('/staff/orders/flow'), '${ModuleKeys.orders}/orders-flow');
    expect(mark('/staff/settings/integrations/whatsapp?x=1'), ModuleKeys.settings);
    expect(mark('/staff/orders/SO-2026-0007'), '${ModuleKeys.orders}/orders-list');
    expect(mark('/staff/profile'), 'profile');
    // The dashboard, unknown pages and hidden modules keep the last mark.
    expect(mark('/staff/settings'), ModuleKeys.settings);
    expect(mark('/staff'), ModuleKeys.settings);
    expect(mark('/staff/payments'), ModuleKeys.settings);
    expect(mark('/staff/no-such-page'), ModuleKeys.settings);
  });
}
