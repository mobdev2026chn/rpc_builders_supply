import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/accounts/account_companies_screen.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_models.dart';
import 'package:rpc_builders_supply/features/staff/accounts/accounts_repository.dart';
import 'package:rpc_builders_supply/features/staff/staff_nav.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

// GET /account-companies and GET /account-companies/:id/orders, shaped like
// the backend (accountCompany controller).
final _companies = <Json>[
  {
    '_id': 'c1',
    'companyCode': 'ACMP-001',
    'companyName': 'Sri Balaji Constructions',
    'companyEmail': 'accounts@balaji.test',
    'phoneNumber': '9876543210',
    'gstNumber': '33AABCU9603R1ZM',
    'contactPerson': 'Ravi Kumar',
    'city': 'Erode',
    'address': '12 Perundurai Road',
    'status': 'Active',
    'description': 'Key builder account',
    'totalAmount': 250000,
    'receivableAmount': 150000,
    'totalOutstanding': 100000,
  },
  {
    '_id': 'c2',
    'companyCode': 'ACMP-002',
    'companyName': 'Kongu Infra',
    'phoneNumber': '9123456780',
    'contactPerson': 'Meena',
    'city': 'Salem',
    'status': 'Inactive',
    'totalAmount': '40000',
    'receivableAmount': 40000,
    'totalOutstanding': 0,
  },
];

final _companyOrders = <Json>[
  {
    '_id': 'o1',
    'orderNumber': 'ORD-2001',
    'createdAt': '2026-12-01T10:00:00.000Z',
    'customerName': 'Arun',
    'customerPhone': '9000000001',
    'status': 'Delivered',
    'paymentStatus': 'Partial',
    'totalAmount': 150000,
    'paidAmount': 100000,
    'balanceAmount': 50000,
  },
  {
    '_id': 'o2',
    'orderNumber': 'ORD-2002',
    'createdAt': '2026-12-05T10:00:00.000Z',
    'customerName': 'Bala',
    'totalAmount': 100000,
    'paidAmount': 50000,
    'balanceAmount': 50000,
  },
];

class _FakeApi extends ApiClient {
  final calls = <(String, String, Object?)>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    calls.add(('GET', path, query));
    return switch (path) {
      '/account-companies' => {'success': true, 'companies': _companies},
      '/account-companies/c1/orders' => {
        'success': true,
        'orders': _companyOrders,
      },
      _ => throw ApiException('unexpected GET $path'),
    };
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    Map<String, dynamic>? headers,
  }) async {
    calls.add(('POST', path, body));
    return {'success': true};
  }

  @override
  Future<dynamic> put(String path, {Object? body}) async {
    calls.add(('PUT', path, body));
    return {'success': true};
  }

  @override
  Future<dynamic> delete(String path, {Object? body}) async {
    calls.add(('DELETE', path, body));
    return {'success': true};
  }
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

const _superAdmin = <String, dynamic>{
  '_id': 'u1',
  'fullName': 'Super Admin',
  'email': 'superadmin@rpcbuilders.com',
  'roleName': 'SuperAdmin',
};

Future<_FakeApi> _pump(WidgetTester tester, {Json user = _superAdmin}) async {
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _FakeAuth();
  await auth.debugSignInForTest(user);
  final api = _FakeApi();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<AccountsRepository>.value(value: AccountsRepository(api)),
      ],
      child: MaterialApp(
        theme: AppTheme.panel(dark: false),
        home: const AccountCompaniesScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return api;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('Accounts menu has the web\'s Company entry', () {
    final accounts = erpNavItems.firstWhere(
      (m) => m.key == ModuleKeys.accounts,
    );
    final company = accounts.children.firstWhere(
      (c) => c.key == 'accounts-company',
    );
    expect(company.label, 'Company');
    expect(company.mobileRoute, '/staff/accounts/company');
    expect(
      [for (final c in accounts.children) c.label],
      ['Dashboard', 'Accounts', 'Company'],
    );
  });

  test('next company code skips codes in use', () {
    final rows = [
      AccountCompany({'companyCode': 'acmp-003'}),
      AccountCompany({'companyCode': 'ACMP-001'}),
    ];
    expect(AccountCompany.nextCode(rows), 'ACMP-004');
    expect(AccountCompany.nextCode(const []), 'ACMP-001');
  });

  testWidgets('lists companies with the web KPIs, fields and filters', (
    tester,
  ) async {
    final api = await _pump(tester);
    expect(api.calls.first, ('GET', '/account-companies', null));

    // KPIs over the filtered rows.
    expect(find.text('₹2,90,000'), findsOneWidget);
    expect(find.text('2 Companies'), findsOneWidget);
    expect(find.text('₹1,90,000'), findsOneWidget);
    expect(find.text('₹1,00,000'), findsWidgets);
    expect(find.text('Collected'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);

    // Card fields: code, name, description, contact, status.
    expect(find.text('ACMP-001'), findsOneWidget);
    expect(find.text('Sri Balaji Constructions'), findsOneWidget);
    expect(find.text('Key builder account'), findsOneWidget);
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('Inactive'), findsOneWidget);

    // Search by city.
    await tester.enterText(find.byType(TextField).first, 'salem');
    await tester.pump();
    expect(find.text('Sri Balaji Constructions'), findsNothing);
    expect(find.text('Kongu Infra'), findsOneWidget);
    expect(find.text('1 Companies'), findsOneWidget);

    // Reset, then filter by status.
    await tester.tap(find.text('Reset'));
    await tester.pump();
    await tester.tap(find.text('Filter by Status'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active').last);
    await tester.pumpAndSettle();
    expect(find.text('Kongu Infra'), findsNothing);
    expect(find.text('Sri Balaji Constructions'), findsOneWidget);
  });

  testWidgets('delete is blocked while an outstanding balance is due', (
    tester,
  ) async {
    final api = await _pump(tester);
    final deletes = find.byIcon(Icons.delete_outline_rounded);
    expect(deletes, findsNWidgets(2));
    // Sri Balaji owes ₹1,00,000: disabled with the web tooltip.
    final blocked = tester.widget<IconButton>(
      find.ancestor(of: deletes.first, matching: find.byType(IconButton)),
    );
    expect(blocked.onPressed, isNull);
    expect(
      blocked.tooltip,
      'Settle outstanding balance (₹1,00,000) before deleting',
    );

    await tester.tap(deletes.last);
    await tester.pumpAndSettle();
    expect(find.text('Delete "Kongu Infra"?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      api.calls.where((c) => c.$1 == 'DELETE').single.$2,
      '/account-companies/c2',
    );
    expect(find.text('Company "Kongu Infra" deleted.'), findsOneWidget);
  });

  testWidgets('creates a company with the web payload', (tester) async {
    final api = await _pump(tester);
    await tester.tap(find.text('Add Company'));
    await tester.pumpAndSettle();
    expect(find.text('Create Company'), findsWidgets);
    expect(find.text('ACMP-003'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Create Company'));
    await tester.pumpAndSettle();
    expect(find.text('Company Name is required'), findsOneWidget);
    expect(find.text('Phone Number is required'), findsOneWidget);
    expect(find.text('Contact Person is required'), findsOneWidget);

    Finder field(String label) => find.ancestor(
      of: find.textContaining(label),
      matching: find.byType(TextField),
    );
    await tester.enterText(field('Company Name').first, '  Erode Steels ');
    await tester.enterText(field('Phone Number').first, '98765');
    await tester.enterText(field('GST Number').first, '33abcde1234f1z5');
    await tester.enterText(field('Contact Person').first, 'Siva');
    await tester.tap(find.widgetWithText(FilledButton, 'Create Company'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid 10-digit phone number'), findsOneWidget);

    await tester.enterText(field('Phone Number').first, '9876501234');
    await tester.tap(find.widgetWithText(FilledButton, 'Create Company'));
    await tester.pumpAndSettle();

    final post = api.calls.where((c) => c.$1 == 'POST').single;
    expect(post.$2, '/account-companies');
    expect(post.$3, {
      'companyName': 'Erode Steels',
      'companyEmail': '',
      'phoneNumber': '9876501234',
      'gstNumber': '33ABCDE1234F1Z5',
      'contactPerson': 'Siva',
      'address': '',
      'city': '',
      'status': 'Active',
      'description': '',
    });
    expect(
      find.text('Company "Erode Steels" created successfully.'),
      findsOneWidget,
    );
  });

  testWidgets('order details sum the company orders', (tester) async {
    final api = await _pump(tester);
    await tester.tap(find.text('₹ Order Details').first);
    await tester.pumpAndSettle();
    expect(api.calls.last, ('GET', '/account-companies/c1/orders', null));
    expect(
      find.text('Sri Balaji Constructions — Order Details'),
      findsOneWidget,
    );
    expect(find.text('Receivable (Paid)'), findsOneWidget);
    expect(find.text('Balance (Outstanding)'), findsOneWidget);
    expect(find.text('₹2,50,000'), findsWidgets);
    expect(find.text('ORD-2001'), findsOneWidget);
    expect(find.text('01 Dec 2026'), findsOneWidget);
    // No status on ORD-2002 → "Pending".
    expect(find.text('Pending'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(
        TextField,
        'Search by order #, customer name, phone, status...',
      ),
      'bala',
    );
    await tester.pump();
    expect(find.text('ORD-2001'), findsNothing);
    expect(find.text('ORD-2002'), findsOneWidget);
  });

  testWidgets('a company\'s own accounts login cannot add, edit or delete', (
    tester,
  ) async {
    await _pump(
      tester,
      user: {
        '_id': 'u2',
        'fullName': 'Balaji Accounts',
        'email': 'accounts@balaji.test',
        'userType': 'accounts',
        'accountCompanyId': 'c1',
        'permissions': [
          {
            'module': 'account-management',
            'actions': {
              'view': true,
              'create': true,
              'update': true,
              'delete': true,
            },
            'submodules': [
              {
                'key': 'accounts-company',
                'actions': {
                  'view': true,
                  'create': true,
                  'update': true,
                  'delete': true,
                },
              },
            ],
          },
        ],
      },
    );
    expect(find.text('Sri Balaji Constructions'), findsOneWidget);
    expect(find.text('Add Company'), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    expect(find.text('₹ Order Details'), findsNWidgets(2));
  });
}
