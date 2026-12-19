import 'package:flutter_test/flutter_test.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/features/staff/permissions.dart';
import 'package:rpc_builders_supply/features/staff/staff_nav.dart';

AppUser staff(Map<String, dynamic> raw) => AppUser(raw, SessionType.staff);

Map<String, dynamic> actions({bool view = false, bool create = false, bool update = false, bool delete = false}) =>
    {'view': view, 'create': create, 'update': update, 'delete': delete};

void main() {
  group('super admin', () {
    test('detected from role name, designation or the system email', () {
      expect(Permissions.of(staff({'role': {'name': 'Super Admin'}})).isSuperAdmin, isTrue);
      expect(Permissions.of(staff({'designation': 'superadministrator'})).isSuperAdmin, isTrue);
      expect(Permissions.of(staff({'email': ' SuperAdmin@rpcbuilders.com '})).isSuperAdmin, isTrue);
      expect(Permissions.of(staff({'role': {'name': 'Sales Executive'}})).isSuperAdmin, isFalse);
    });

    test('bypasses every check', () {
      final p = Permissions.of(staff({'roleName': 'superadmin'}));
      expect(p.canDelete('hr-management', 'hr-payroll'), isTrue);
      expect(buildNavGroups(p).map((g) => g.title), [
        'BUSINESS FLOW',
        'BUSINESS CONTROL',
        'BUSINESS MONITORING',
        'BUSINESS ADMINISTRATION',
        // ADDITIONAL MODULES held only Payment Details, hidden from the menu
        // for now (hiddenMenuModules).
      ]);
    });
  });

  group('role permissions', () {
    final user = staff({
      'designation': 'Sales and Purchase',
      'role': {
        'name': 'Sales Executive',
        'permissions': [
          {
            'module': 'crm_sales', // alias of crm-sales
            'actions': actions(),
            'submodules': [
              {'key': 'leads', 'actions': actions(view: true, create: true)},
              {
                'key': 'rfq', // alias of customer-rfq
                'actions': actions(),
                'pages': [
                  {'key': 'list', 'actions': actions(view: true)},
                ],
              },
            ],
          },
          {'module': 'hr', 'actions': actions(view: true)},
        ],
      },
    });
    final p = Permissions.of(user);

    test('view never implies create / update / delete', () {
      expect(p.hasAccess('crm-sales', 'leads'), isTrue);
      expect(p.canCreate('crm-sales', 'leads'), isTrue);
      expect(p.canUpdate('crm-sales', 'leads'), isFalse);
      expect(p.canDelete('crm-sales', 'leads'), isFalse);
    });

    test('submodule access is granted by any page action', () {
      expect(p.hasAccess('crm-sales', 'customer-rfq'), isTrue);
      expect(p.hasAccess('crm-sales', 'customers'), isFalse);
    });

    test('module access is granted by any submodule action', () {
      expect(p.hasAccess('crm-sales'), isTrue);
    });

    test('designation caps modules even when the role grants them', () {
      // HR is not in the Sales and Purchase designation scope.
      expect(p.hasAccess('hr-management'), isFalse);
    });

    test('dashboard is always viewable, never editable', () {
      expect(p.hasAccess('dashboard'), isTrue);
      expect(p.canUpdate('dashboard'), isFalse);
    });

    test('menu shows only permitted modules and children', () {
      final groups = buildNavGroups(p);
      final crm = groups.expand((g) => g.modules).firstWhere((m) => m.key == ModuleKeys.crm);
      expect(crm.children.map((c) => c.key), ['leads', 'customer-rfq']);
      expect(groups.expand((g) => g.modules).any((m) => m.key == ModuleKeys.hr), isFalse);
      expect(groups.first.title, 'CRM & SALES');
    });
  });

  test('legacy notifications permission under Settings still works', () {
    final p = Permissions.of(staff({
      'designation': 'Accounts',
      'permissions': [
        {
          'module': 'Settings',
          'actions': actions(),
          'submodules': [
            {'key': 'settings-notifications', 'actions': actions(view: true)},
          ],
        },
      ],
    }));
    expect(p.hasAccess('notification-management'), isTrue);
    expect(p.canCreate('notification-management'), isFalse);
  });

  test('settings sub-pages are limited to the designation allow-list', () {
    final p = Permissions.of(staff({
      'designation': 'HR',
      'permissions': [
        {
          'module': 'settings',
          'actions': actions(view: true),
          'submodules': [
            {'key': 'settings-integrations', 'actions': actions(view: true)},
            {'key': 'settings-notifications', 'actions': actions(view: true)},
          ],
        },
      ],
    }));
    expect(p.hasAccess('Settings', 'settings-integrations'), isTrue);
    expect(p.hasAccess('Settings', 'settings-notifications'), isFalse);
  });

  test('an unmapped custom designation only sees dashboard and reports', () {
    final p = Permissions.of(staff({
      'designation': 'Site Supervisor',
      'permissions': [
        {'module': 'orders', 'actions': actions(view: true)},
        {'module': 'reports', 'actions': actions(view: true)},
      ],
    }));
    expect(p.hasAccess('order-management'), isFalse);
    expect(p.hasAccess('reports'), isTrue);
  });

  test('designation normalisation matches the web', () {
    expect(normalizeDesignation('sales & purchase'), 'Sales and Purchase');
    expect(normalizeDesignation('report'), 'Reports');
    expect(normalizeDesignation('hr'), 'HR');
    expect(normalizeDesignation('Super Admin'), 'SuperAdmin');
    expect(normalizeDesignation('  dispatch '), 'Dispatch');
  });
}
