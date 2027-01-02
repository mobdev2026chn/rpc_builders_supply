import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/settings/integration_screen.dart';
import 'package:rpc_builders_supply/features/staff/settings/settings_repository.dart';
import 'package:rpc_builders_supply/features/staff/users/role_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/users/role_permissions.dart';
import 'package:rpc_builders_supply/features/staff/users/user_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/users/user_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/users/user_hierarchy_tab.dart';
import 'package:rpc_builders_supply/features/staff/users/users_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/profile/staff_profile_screen.dart';
import 'package:rpc_builders_supply/features/staff/users/user_management_screen.dart';
import 'package:rpc_builders_supply/features/staff/users/users_models.dart';
import 'package:rpc_builders_supply/features/staff/users/users_repository.dart';
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart' show CartesianChart, ChartTipCard;
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

// Sample data shaped like GET /users?scope=managed and GET /roles.
final _roles = <Json>[
  {
    '_id': 'r1',
    'name': 'SuperAdmin',
    'designation': 'SuperAdmin',
    'isSystem': true,
    'isActive': true,
    'userCount': 1,
    'permissions': <Json>[],
  },
  {
    '_id': 'r2',
    'name': 'Sales Executive',
    'designation': 'Sales and Purchase',
    'description': 'Handles leads and customer RFQs',
    'isActive': true,
    'userCount': 2,
    'permissions': [
      {
        'module': 'crm-sales',
        'actions': {'view': true},
        'submodules': [
          {
            'key': 'leads',
            'actions': {'view': true, 'create': true},
            'pages': [
              {
                'key': 'leads-list',
                'actions': {'view': true, 'create': true},
              },
            ],
          },
        ],
      },
    ],
  },
  {
    '_id': 'r3',
    'name': 'Accounts Clerk',
    'designation': 'Accounts',
    'isActive': false,
    'userCount': 0,
    'permissions': <Json>[],
  },
];

final _users = <Json>[
  {
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'employeeId': 'EMP-0001',
    'role': {'_id': 'r1', 'name': 'SuperAdmin', 'isSystem': true},
    'designation': 'SuperAdmin',
    'isActive': true,
  },
  {
    '_id': 'u2',
    'fullName': 'Priya Raman',
    'email': 'priya@rpcbuilders.com',
    'phone': '9876543210',
    'employeeId': 'EMP-0002',
    'role': {'_id': 'r2', 'name': 'Sales Executive'},
    'designation': 'Sales and Purchase',
    'isActive': true,
    'otherAccessUsers': ['u3'],
  },
  {
    '_id': 'u3',
    'fullName': 'Karthik Murugan',
    'email': 'karthik@rpcbuilders.com',
    'employeeId': 'EMP-0003',
    'role': 'r2',
    'designation': 'Sales and Purchase',
    'isActive': false,
  },
  {
    '_id': 'c1',
    'fullName': 'Walk-in Customer',
    'email': 'customer@example.com',
    'role': {'_id': 'rc', 'name': 'Customer'},
    'isActive': true,
  },
];

class _FakeUsersRepository extends UsersRepository {
  _FakeUsersRepository() : super(ApiClient());

  Json? savedRole;

  @override
  Future<List<StaffUser>> users({bool managed = true}) async =>
      _users.map(StaffUser.new).where((u) => !u.isCustomer).toList();

  @override
  Future<List<RoleRecord>> roles() async => _roles.map(RoleRecord.new).toList();

  @override
  Future<RoleRecord> role(String id) async => RoleRecord(_roles.firstWhere((r) => r['_id'] == id));

  @override
  Future<void> updateRole(String id, Json body) async => savedRole = body;
}

/// The same users and roles, created today (the dashboard's default range).
class _TodayUsersRepository extends _FakeUsersRepository {
  final _today = DateTime.now().toUtc().toIso8601String();

  @override
  Future<List<StaffUser>> users({bool managed = true}) async => [
    for (final u in await super.users(managed: managed)) StaffUser({...u.raw, 'createdAt': _today}),
  ];

  @override
  Future<List<RoleRecord>> roles() async => [
    for (final r in await super.roles()) RoleRecord({...r.raw, 'createdAt': _today}),
  ];
}

class _FakeSettingsRepository extends SettingsRepository {
  _FakeSettingsRepository() : super(ApiClient());

  @override
  Future<IntegrationSettings> integration(String platform) async => IntegrationSettings(platform, {
    'enabled': true,
    'hasApiToken': true,
    'apiTokenMasked': '••••••••9a8b7c',
    'apiTokenLast4': '8b7c',
    'webhookSecret': 'top-secret-webhook-value',
    'webhookVerifyToken': 'verify-token-value',
    'backendUrl': 'https://gateway.example.com',
    'syncIntervalMinutes': 10,
    'initialImportDays': 1,
    'followUpHours': 2,
    'queryTypes': ['TEXT', 'CATALOG'],
    'lastSyncStatus': 'success',
    'lastSyncCreated': 3,
    'totalLeadsCreated': 41,
  });

  @override
  Future<SyncLogPage> logs(
    String platform, {
    int page = 1,
    int limit = 10,
    String? status,
    String? origin,
  }) async => SyncLogPage.fromJson({
    'logs': [
      {
        '_id': 'l1',
        'origin': 'manual',
        'status': 'success',
        'created': 3,
        'merged': 1,
        'message': 'Imported 3 leads',
      },
    ],
    'pagination': {'page': 1, 'totalPages': 1, 'total': 1},
    'summary': {'totalCreated': 3, 'totalMerged': 1, 'totalSkipped': 0, 'errorRuns': 0},
  });
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget home, {Object? repo, Size size = const Size(1080, 2400)}) async {
  tester.view.physicalSize = size;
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
        Provider<UsersRepository>.value(value: repo is UsersRepository ? repo : _FakeUsersRepository()),
        Provider<SettingsRepository>.value(
          value: repo is SettingsRepository ? repo : _FakeSettingsRepository(),
        ),
        ChangeNotifierProvider(create: (_) => ThemeController()),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: home),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('users tab lists staff (not customers) with the web KPIs, filters and roles tab', (tester) async {
    // A tall screen so every user row is built.
    await _pump(tester, const UserManagementScreen(), size: const Size(1080, 5200));

    expect(find.text('User & Role Management'), findsOneWidget);
    expect(find.text('Staff Users  3'), findsOneWidget);
    expect(find.text('Roles & Permissions  3'), findsOneWidget);
    expect(find.text('User Hierarchy'), findsOneWidget);
    expect(find.text('Activity Logs'), findsOneWidget);
    expect(find.text('TOTAL STAFF USERS'), findsOneWidget);
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(find.text('Karthik Murugan'), findsOneWidget);
    expect(find.text('Walk-in Customer'), findsNothing);
    expect(find.text('Showing 3 of 3'), findsOneWidget);
    // Role name resolved from a bare role id.
    expect(find.text('Sales Executive'), findsNWidgets(2));
    expect(find.text('New User'), findsOneWidget);

    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suspended').last);
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Priya Raman'), findsNothing);
    expect(find.text('Karthik Murugan'), findsOneWidget);
    expect(find.text('Showing 1 of 3'), findsOneWidget);

    await tester.tap(find.text('Roles & Permissions  3'));
    await tester.pumpAndSettle();
    expect(find.text('Accounts Clerk'), findsOneWidget);
    expect(find.text('Handles leads and customer RFQs'), findsOneWidget);
    expect(find.text('System Role'), findsOneWidget);
    expect(find.text('Create Role'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('users and roles KPI formulas and filters follow the web', () {
    final users = _users.map(StaffUser.new).where((u) => !u.isCustomer).toList();
    final roles = _roles.map(RoleRecord.new).toList();
    final stats = staffUserStats(users);
    expect((stats.total, stats.active, stats.suspended, stats.superAdmins), (3, 2, 1, 1));
    final r = roleStats(roles);
    expect((r.total, r.active, r.inactive, r.system), (3, 2, 1, 1));
    expect(filterStaffUsers(users, roles: roles, roleIds: {'r2'}).map((u) => u.id), ['u2', 'u3']);
    expect(filterStaffUsers(users, roles: roles, search: 'EMP-0003').map((u) => u.id), ['u3']);
    expect(filterRoles(roles, statuses: {'INACTIVE'}).map((r) => r.id), ['r3']);
    // Cards view: super admins under SuperAdmin, the rest by designation.
    expect(designationMembers(users, 'SuperAdmin').map((u) => u.id), ['u1']);
    expect(designationMembers(users, 'Sales and Purchase').map((u) => u.id), ['u2', 'u3']);
    expect(designationRoles(roles, 'SuperAdmin').map((r) => r.id), ['r1']);
  });

  test('other access options skip SuperAdmins, the user, given staff and the user''s managers', () {
    final users = _users.map(StaffUser.new).where((u) => !u.isCustomer).toList();
    // u3 is already given to u2, and u2 sits above u3 in the chain.
    expect(otherAccessOptions('u3', users).map((u) => u.id), isEmpty);
    expect(otherAccessOptions('u2', users).map((u) => u.id), isEmpty);
    expect(otherAccessOptions('', users).map((u) => u.id), ['u2']);
  });

  test('user & role dashboard counts the users and roles in the date range', () {
    final users = [
      ..._users,
      {
        '_id': 'u4',
        'fullName': 'Old Staff',
        'role': 'Sales Executive',
        'isActive': true,
        'createdAt': '2020-01-01T00:00:00Z',
      },
    ].map(StaffUser.new).toList();
    final today = DateTime.now().toUtc().toIso8601String();
    final roles = [for (final r in _roles) {...r, 'createdAt': today}].map(RoleRecord.new).toList();
    final stats = UsersDashboardStats(
      allUsers: [
        for (final u in users)
          StaffUser({...u.raw, if (!u.raw.containsKey('createdAt')) 'createdAt': today}),
      ],
      allRoles: roles,
      inRange: (at) => at != null && at.year > 2020,
    );
    // The customer and the out-of-range user are left out.
    expect((stats.total, stats.active, stats.inactive), (3, 2, 1));
    expect((stats.roleCount, stats.systemRoles, stats.customRoles), (3, 1, 2));
    // By id or by name; Karthik holds r2 as a bare id.
    expect(stats.roleDistribution, [('SuperAdmin', 1), ('Sales Executive', 2), ('Accounts Clerk', 0)]);
    // Role Permissions & Users counts users by role name only.
    expect(stats.rolePermissions[1], ('Sales Executive', 1, 1));
    expect(stats.roleLabel(users[2]), 'Sales Executive');
  });

  testWidgets('user dashboard charts: status shares, role tooltips and the grouped permissions chart', (tester) async {
    await _pump(tester, const UsersDashboardScreen(), repo: _TodayUsersRepository(), size: const Size(1080, 5200));
    await tester.pump(const Duration(seconds: 1));

    // User Status Distribution: the web's "name: value" labels and each share.
    expect(find.text('Active: 2'), findsOneWidget);
    expect(find.text('Inactive: 1'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('33%'), findsOneWidget);

    // Role Distribution: tapping a bar opens "N Users" under the role.
    await tester.tap(find.text('Sales Executive').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('2  Users', findRichText: true), findsWidgets);

    // Role Permissions & Users: grouped columns on one axis, a legend, and a
    // tooltip with the role over both counts.
    final chart = find.byType(CartesianChart);
    expect(chart, findsOneWidget);
    expect(find.descendant(of: chart, matching: find.text('Permissions')), findsOneWidget);
    expect(find.descendant(of: chart, matching: find.text('Users')), findsOneWidget);
    expect(find.byType(ChartTipCard), findsNothing);
    final box = tester.getRect(chart);
    // The middle of the three roles: Sales Executive (1 permission entry, 1 user by role name).
    await tester.tapAt(Offset(box.center.dx, box.top + 80));
    await tester.pump();
    final tip = find.byType(ChartTipCard);
    expect(tip, findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('Sales Executive')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('Permissions')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('Users')), findsOneWidget);
    expect(find.descendant(of: tip, matching: find.text('1')), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  test('user form locks only the fields still holding the fetched vendor values', () {
    final details = linkedUserDetails({'companyName': 'Acme Supplies', 'mobileNumber1': '+91 98765 43210', 'city': 'Salem'}, 'vendor');
    expect(details, {'fullName': 'Acme Supplies', 'email': '', 'phone': '+91 98765 43210', 'location': 'Salem'});
    expect(sameAsFetched('phone', '9876543210', details['phone']!), isTrue);
    expect(sameAsFetched('fullName', 'acme supplies ', 'Acme Supplies'), isTrue);
    expect(sameAsFetched('fullName', 'Acme', 'Acme Supplies'), isFalse);
  });

  test('profile update payload uses the district as the location, like the web', () {
    final body = profileUpdatePayload(
      fullName: ' Priya ',
      phone: '9876543210',
      district: 'Salem',
      location: 'Fairlands',
      pincode: '636016',
      address: ' 12 Main Rd ',
    );
    expect(body, {
      'fullName': 'Priya',
      'phone': '9876543210',
      'district': 'Salem',
      'location': 'Salem',
      'pincode': '636016',
      'address': '12 Main Rd',
    });
    expect(profileRoleLabel({'roleName': 'SuperAdmin'}, isSuperAdmin: true), 'SuperAdmin');
    expect(profileRoleLabel({}, isSuperAdmin: false), 'Admin');
    expect(profileDisplayName({}), 'Admin User');
  });

  testWidgets('role permission editor loads the saved matrix and saves a pruned payload', (tester) async {
    final repo = _FakeUsersRepository();
    await _pump(tester, const RoleFormScreen(roleId: 'r2'), repo: repo, size: const Size(1080, 5200));

    expect(find.text('Edit Dynamic Role: Sales Executive'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Sales Executive'), findsOneWidget);
    expect(find.text('Granted Permissions'), findsOneWidget);
    // Modules with saved access are expanded; their pages are listed.
    await tester.scrollUntilVisible(
      find.text('Leads List'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // Module rows read "Name  (module-key)", as on the web.
    expect(find.text('CRM & Sales  (crm-sales)', findRichText: true), findsOneWidget);
    expect(find.text('Leads List'), findsOneWidget);
    // Account Management is outside the Sales and Purchase designation.
    expect(find.textContaining('Account Management', findRichText: true), findsNothing);

    final leadsBlock = find.ancestor(of: find.text('Lead Management'), matching: find.byType(Column)).first;
    final deleteToggle = find.descendant(of: leadsBlock, matching: find.text('Delete')).first;
    await tester.ensureVisible(deleteToggle);
    await tester.pump();
    await tester.tap(deleteToggle);
    await tester.pump();

    await tester.tap(find.text('Save Permissions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final saved = repo.savedRole!;
    expect(saved['name'], 'Sales Executive');
    expect(saved['designation'], 'Sales and Purchase');
    final modules = (saved['permissions'] as List).cast<Json>();
    expect(modules.any((m) => m['module'] == 'account-management'), isFalse);
    final crm = modules.firstWhere((m) => m['module'] == 'crm-sales');
    final leads = (crm['submodules'] as List).cast<Json>().firstWhere((s) => s['key'] == 'leads');
    // The tapped Delete is the Leads List page's; the submodule only turns on
    // when every page has it (the web's cascade).
    final pages = (leads['pages'] as List).cast<Json>();
    expect(pages.firstWhere((p) => p['key'] == 'leads-list')['actions']['delete'], isTrue);
    expect(pages.firstWhere((p) => p['key'] == 'leads-detail')['actions']['delete'], isFalse);
    expect(leads['actions']['delete'], isFalse);
    expect(tester.takeException(), isNull);
  });

  test('permission matrix presets respect the designation scope', () {
    final matrix = PermissionMatrix.full()..restrictTo('Accounts');
    final payload = matrix.toPayload('Accounts');
    final keys = payload.map((m) => m['module']).toSet();
    expect(keys, contains('account-management'));
    expect(keys, isNot(contains('crm-sales')));
    final readOnly = PermissionMatrix.readOnly();
    expect(readOnly.module('crm-sales')!.can('view'), isTrue);
    expect(readOnly.module('crm-sales')!.can('delete'), isFalse);
  });

  testWidgets('integration screen shows the server-masked token and hides webhook secrets', (
    tester,
  ) async {
    await _pump(tester, const IntegrationScreen(platform: 'whatsapp'), repo: _FakeSettingsRepository());

    expect(find.text('WhatsApp'), findsWidgets);
    // The web shows `apiTokenMasked` exactly as the server sends it.
    expect(find.text('••••••••9a8b7c'), findsOneWidget);
    expect(find.textContaining('top-secret-webhook-value'), findsNothing);
    expect(find.textContaining('verify-token-value'), findsNothing);
    expect(find.text('Connected — leads sync automatically'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('UserHierarchyTree builds hierarchy from otherAccessUsers and filters subtrees safely', () {
    final users = [
      StaffUser({'_id': 'sa', 'fullName': 'Root Admin', 'role': {'_id': 'r1', 'name': 'SuperAdmin', 'isSystem': true}}),
      StaffUser({
        '_id': 'mgr',
        'fullName': 'Arun Manager',
        'role': {'_id': 'r2', 'name': 'Sales Manager'},
        'otherAccessUsers': [
          'leaf1',
          {'_id': 'pending_in_map', 'fullName': 'Deepa Exec', 'role': 'r3'},
        ],
      }),
      StaffUser({'_id': 'leaf1', 'fullName': 'Karthik Exec', 'role': {'_id': 'r3', 'name': 'Sales Executive'}}),
      StaffUser({'_id': 'solo', 'fullName': 'Bala Solo', 'role': {'_id': 'r4', 'name': 'Accounts Clerk'}}),
      StaffUser({'_id': 'cust', 'fullName': 'Walk-in', 'role': {'_id': 'rc', 'name': 'Customer'}}),
    ];
    final roles = [
      RoleRecord({'_id': 'r1', 'name': 'SuperAdmin', 'isSystem': true}),
      RoleRecord({'_id': 'r2', 'name': 'Sales Manager'}),
      RoleRecord({'_id': 'r3', 'name': 'Sales Executive'}),
      RoleRecord({'_id': 'r4', 'name': 'Accounts Clerk'}),
    ];

    expect(hierarchyInitials(''), 'U');
    expect(hierarchyInitials('Priya'), 'PR');
    expect(hierarchyInitials('Priya Raman'), 'PR');

    final tree = UserHierarchyTree.build(users, roles);
    expect(tree.superAdmins.map((u) => u.id), ['sa']);
    // Only Arun Manager and Bala Solo are direct under SuperAdmin (Karthik is under Arun).
    expect(tree.topLevelUsers.map((u) => u.id), ['mgr', 'solo']);
    expect(tree.allExpandableUserIds, ['mgr']);
    expect(tree.totalSubordinateCount, 3);
    expect(tree.roleOptions, ['Accounts Clerk', 'Sales Executive', 'Sales Manager']);

    // Filtering by child name retains ancestor manager in visibleTopLevelUsers.
    expect(tree.visibleTopLevelUsers(search: 'Karthik').map((u) => u.id), ['mgr']);
    // Filtering by role keeps manager whose subtree contains matching role.
    expect(tree.visibleTopLevelUsers(roleFilter: 'Sales Executive').map((u) => u.id), ['mgr']);
    expect(tree.visibleTopLevelUsers(roleFilter: 'Accounts Clerk').map((u) => u.id), ['solo']);
  });

  testWidgets('UserManagementScreen hierarchy tab renders tree, search, role filter and collapse/expand', (
    tester,
  ) async {
    await _pump(
      tester,
      const UserManagementScreen(initialTab: 'hierarchy'),
      size: const Size(1080, 5200),
    );

    // KPI cards and SuperAdmin summary match web hierarchy view; Export is hidden, Refresh + New User shown.
    expect(find.text('TOTAL STAFF USERS'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsOneWidget);
    expect(find.text('New User'), findsOneWidget);
    expect(find.text('1 Direct User'), findsOneWidget);
    expect(find.text('2 Total Staff'), findsOneWidget);

    // Tree shows only Name + Role (hides email, phone, EMP ID).
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(find.text('Karthik Murugan'), findsOneWidget);
    expect(find.text('Sales Executive'), findsNWidgets(2));
    expect(find.text('priya@rpcbuilders.com'), findsNothing);
    expect(find.text('EMP-0002'), findsNothing);

    // Collapse Priya Raman's accordion -> hides nested Karthik Murugan; expand again -> shows him.
    await tester.tap(find.text('Priya Raman'));
    await tester.pumpAndSettle();
    expect(find.text('Karthik Murugan'), findsNothing);
    await tester.tap(find.text('Priya Raman'));
    await tester.pumpAndSettle();
    expect(find.text('Karthik Murugan'), findsOneWidget);

    // Collapse All / Expand All button toggles entire tree.
    await tester.tap(find.text('Collapse All'));
    await tester.pumpAndSettle();
    expect(find.text('Priya Raman'), findsNothing);
    expect(find.text('Expand All'), findsOneWidget);
    await tester.tap(find.text('Expand All'));
    await tester.pumpAndSettle();
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(find.text('Karthik Murugan'), findsOneWidget);

    // Search filters subtree and shows Clear action.
    await tester.enterText(find.byType(TextField), 'NonExistentPerson');
    await tester.pumpAndSettle();
    expect(find.text('No users match your current filters'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(find.text('Karthik Murugan'), findsOneWidget);

    // Role filter dropdown shows available subordinate roles.
    await tester.tap(find.text('Filter by Role'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(PopupMenuItem<String?>, 'Sales Executive'), findsOneWidget);
    await tester.tap(find.widgetWithText(PopupMenuItem<String?>, 'Sales Executive'));
    await tester.pumpAndSettle();
    expect(find.text('Priya Raman'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
