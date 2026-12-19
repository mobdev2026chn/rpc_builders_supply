import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/crm/agents_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/contacts_pager.dart';
import 'package:rpc_builders_supply/features/staff/crm/contacts_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/contacts_transfer.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

// Contacts (Contacts.jsx / v1e) and Agent Management (S1e) web parity.

AgentRecord _agent(String id, Json extra) => AgentRecord({'_id': id, ...extra});

final _agents = [
  _agent('a1', {
    'agentId': 'AGT-0001',
    'agentName': 'Suresh Agent',
    'agentType': 'Broker',
    'agentDistrict': 'Erode',
    'agentNumber': '9000000001',
    'agentEmail': 'suresh@example.com',
    'status': 'active',
    'commission': 2.5,
    'leadCount': 3,
    'customerCount': 1,
    'userId': {'_id': 'u9', 'email': 'suresh@example.com'},
  }),
  _agent('a2', {
    'agentId': 'AGT-0002',
    'agentName': 'Kavin Realty',
    'agentType': 'Builder',
    'agentDistrict': 'Salem',
    'status': 'inactive',
    'commission': 5,
    'leadCount': 2,
    'customerCount': 4,
  }),
];

class _FakeRepo extends CrmRecordsRepository {
  _FakeRepo() : super(ApiClient());

  final contactQueries = <Json>[];
  final statsQueries = <Json>[];
  final agentSearches = <String>[];

  @override
  Future<Json> contactStats({String? search, String? district, String? category}) async {
    statsQueries.add({'search': search, 'district': district, 'category': category});
    return {
      'leadCount': 12,
      'customerCount': 0,
      'companyContactCount': 1,
      'staffCount': 3,
      'additionalCount': 1,
    };
  }

  @override
  Future<PagedRows<ContactRow>> contacts(
    String tab, {
    int page = 1,
    int limit = 25,
    String? search,
    String? district,
    String? category,
  }) async {
    contactQueries.add({'tab': tab, 'page': page, 'limit': limit, 'search': search, 'district': district});
    final rows = switch (tab) {
      'leads' => [
        {'_id': 'l1', 'name': 'Lead Sathish', 'phone': '9876543210', 'referenceId': 'LD-0001'},
      ],
      'companyContacts' => [
        {
          '_id': 'cc1',
          'name': '',
          'company': 'Apex Builders Ltd',
          'companyPhone': '04242251234',
          'referenceId': 'CMP-0001',
          'isPrimary': true,
        },
      ],
      'additional' => [
        {
          '_id': 'x1',
          'name': 'Extra Contact',
          'phone': '+91 98765 11111',
          'category': '',
          'notes': 'Supplies sand',
          'createdAt': '2026-11-14T10:00:00.000Z',
        },
      ],
      _ => <Json>[],
    };
    return PagedRows(rows.map(ContactRow.new).toList(), total: tab == 'leads' ? 12 : rows.length, page: page, totalPages: 1);
  }

  @override
  Future<List<Json>> contactCategories() async => [
    {'_id': 'k1', 'name': 'Supplier'},
  ];

  @override
  Future<List<AgentRecord>> agents() async => _agents;

  @override
  Future<List<AgentRecord>> searchAgents(String search) async {
    agentSearches.add(search);
    return _agents.where((a) => a.name.toLowerCase().contains(search.toLowerCase())).toList();
  }

  @override
  Future<List<Json>> agentTypes() async => [
    {'_id': 't1', 'name': 'Broker'},
    {'_id': 't2', 'name': 'Builder'},
  ];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<_FakeRepo> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1080, 6400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

  final repo = _FakeRepo();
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
        ChangeNotifierProvider(create: (_) => ThemeController()),
        Provider<ApiClient>(create: (_) => ApiClient()),
        Provider<CrmRecordsRepository>.value(value: repo),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: screen),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  return repo;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('contacts helpers', () {
    test('phone display and link digits follow formatPhone / cleanPhoneForLink', () {
      expect(contactPhoneDisplay('9876543210'), '+91 98765 43210');
      expect(contactPhoneDisplay('+91-98765-43210'), '+91 98765 43210');
      expect(contactPhoneDisplay('0424-2251234'), '04242251234');
      expect(contactPhoneDisplay('+44 20 7946 0958'), '+442079460958');
      expect(contactPhoneDisplay('n/a'), isNull);
      expect(contactPhoneDisplay(''), isNull);
      expect(contactDialDigits('98765 43210'), '919876543210');
      expect(contactDialDigits('04242251234'), '04242251234');
    });

    test('export columns, file names, cells and CSV quoting', () {
      expect(contactExportHeaders('leads').first, 'Reference ID');
      expect(contactExportHeaders('staff').last, 'Joined Date');
      expect(contactExportHeaders('companyContacts')[1], 'Company Phone Number');
      expect(contactExportHeaders('leads', all: true).first, 'Source Tab');
      expect(contactExportHeaders('additional', all: true).last, 'Date Added');
      expect(contactExportFileBase('leads', all: false, now: DateTime.utc(2026, 12, 14)), 'RPC_LEADS_Contacts_2026-12-14');
      expect(
        contactExportFileBase('staff', all: true, now: DateTime.utc(2026, 12, 14)),
        'RPC_All_Contacts_Directory_2026-12-14',
      );
      expect(contactExportCell({'createdAt': '2026-11-14T10:00:00.000Z'}, 'createdAt'), '14 Nov 2026');
      expect(contactExportCell({}, 'createdAt'), '—');
      expect(contactExportCell({}, 'email'), '');
      expect(contactExportCell({'tags': ['a', 'b']}, 'tags'), 'a,b');
      expect(
        contactsCsv(['Name', 'Notes'], [
          ['Ravi, K', 'Says "hi"'],
          ['Anu', null],
        ]),
        'Name,Notes\n"Ravi, K","Says ""hi"""\nAnu,',
      );
      expect(contactExportOptions('companyContacts').map((o) => o.$3), [
        'Export Company Contacts (Excel)',
        'Export Company Contacts (CSV)',
        'Export All Contacts Directory (Excel)',
        'Export All Contacts Directory (CSV)',
      ]);
    });

    test('tab badges, location text, pager text and form validation', () {
      expect(contactTabTitle('Lead Contacts', 0), 'Lead Contacts');
      expect(contactTabTitle('Lead Contacts', 12), 'Lead Contacts (12)');
      expect(contactTabTitle('Lead Contacts', 12000), 'Lead Contacts (9999+)');
      expect(contactLocationText('Perundurai Road', 'Erode', 'Tamil Nadu'), 'Perundurai Road, Erode');
      expect(contactLocationText('', '', 'HQ'), 'HQ');
      expect(contactRangeText(42, 2, 10, 'contacts'), '11-20 of 42 contacts');
      expect(contactRangeText(42, 5, 10, 'contacts'), '41-42 of 42 contacts');
      expect(contactPageSlice([1, 2, 3, 4, 5], 2, 2), [3, 4]);
      expect(contactNameError(''), 'Contact name is required');
      expect(contactNameError('x' * 101), 'Name cannot exceed 100 characters');
      expect(contactPhoneError(''), 'Phone number is required');
      expect(contactPhoneError('12ab'), 'Please enter a valid phone number (min 7 digits)');
      expect(contactPhoneError('0424-2251234'), isNull);
      expect(contactEmailError('bad@'), 'Please enter a valid email address');
      expect(contactEmailError(''), isNull);
    });
  });

  group('agents helpers', () {
    test('filters compare the raw type, district and status', () {
      expect(filterAgents(_agents, types: {'Builder'}).map((a) => a.id), ['a2']);
      expect(filterAgents(_agents, districts: {'Erode', 'Salem'}).length, 2);
      expect(filterAgents(_agents, statuses: {'active'}, types: {'Builder'}), isEmpty);
      final untyped = _agent('a3', {'agentName': 'No Type', 'status': 'Active'});
      expect(filterAgents([untyped], types: {'Broker'}), isEmpty);
      expect(agentIsActive(untyped), isFalse);
    });

    test('KPIs, commission text and form rules', () {
      final k = agentKpis(_agents, superAdmin: true);
      expect(k.first, '2');
      expect(k.leads, 5);
      expect(k.customers, 5);
      expect(k.portalUsers, 1);
      expect(agentKpis(_agents, superAdmin: false).first, 'AGT-0001');
      expect(agentKpis(const [], superAdmin: false).first, 'Agent');
      expect(agentCommissionText(2.5), '2.5%');
      expect(agentCommissionText(5.0), '5%');
      expect(agentCommissionText(null), '0%');
      expect(agentCommissionError(''), isNull);
      expect(agentCommissionError('abc'), 'Only numbers allowed');
      expect(agentCommissionError('120'), '0% - 100% only');
      expect(agentCommissionError('12.3'), isNull);
      final body = agentBody(
        agentName: 'A',
        agentType: 'Broker',
        agentEmail: 'a@b.co',
        agentNumber: '9',
        agentCompany: '',
        agentDistrict: 'Erode',
        address: '',
        pincode: '',
        commission: '',
        notes: '',
        active: false,
      );
      expect(body['commission'], 0);
      expect(body['status'], 'inactive');
    });
  });

  testWidgets('contacts: KPIs, per-tab cards, paging params and tab reset', (tester) async {
    final repo = await _pump(tester, const ContactsScreen());
    expect(repo.contactQueries.first, {'tab': 'leads', 'page': 1, 'limit': 10, 'search': '', 'district': null});
    expect(find.text('Active leads'), findsOneWidget);
    expect(find.text('B2B accounts'), findsOneWidget);
    expect(find.text('Custom directory'), findsOneWidget);
    expect(find.text('Lead Contacts (12)'), findsOneWidget);
    expect(find.text('Customer Contacts'), findsOneWidget);
    expect(find.text('Lead Sathish'), findsOneWidget);
    expect(find.text('+91 98765 43210'), findsOneWidget);
    expect(find.text('New Lead'), findsOneWidget);
    expect(find.text('Unassigned'), findsOneWidget);
    expect(find.text('Tamil Nadu'), findsOneWidget);
    expect(find.text('Showing 1 of 12 contacts'), findsOneWidget);
    expect(find.text('1-10 of 12 contacts'), findsOneWidget);
    expect(find.text('Import'), findsNothing);

    // Search, then another tab: page 1 and the search cleared.
    await tester.enterText(find.byType(TextField).first, 'sat');
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.contactQueries.last['search'], 'sat');
    expect(repo.statsQueries.last['search'], 'sat');

    await tester.ensureVisible(find.text('Customer Contacts'));
    await tester.tap(find.text('Customer Contacts'));
    await tester.pumpAndSettle();
    expect(repo.contactQueries.last, {'tab': 'customers', 'page': 1, 'limit': 10, 'search': '', 'district': null});
    expect(find.text('No contacts found in CUSTOMERS directory.'), findsOneWidget);

    await tester.ensureVisible(find.text('Company Contacts (1)'));
    await tester.tap(find.text('Company Contacts (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Apex Builders Ltd'), findsOneWidget);
    expect(find.text('Unnamed Contact'), findsOneWidget);
    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('04242251234'), findsOneWidget);

    final additional = find.text('Additional Contacts (1)');
    await tester.ensureVisible(additional);
    await tester.tap(additional);
    await tester.pumpAndSettle();
    expect(find.text('Import'), findsOneWidget);
    expect(find.text('Categories'), findsOneWidget);
    expect(find.text('Add Contact'), findsOneWidget);
    expect(find.text('General'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.text('Supplies sand'), findsNothing);

    // Row click opens the Contact Overview.
    await tester.tap(find.text('Extra Contact'));
    await tester.pumpAndSettle();
    expect(find.text('Contact Overview'), findsOneWidget);
    expect(find.text('Supplies sand'), findsOneWidget);
    expect(find.text('Edit Contact'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('agents: server search, multi filters, KPIs and the overview', (tester) async {
    final repo = await _pump(tester, const AgentsListScreen());
    expect(find.text('Suresh Agent'), findsOneWidget);
    expect(find.text('Kavin Realty'), findsOneWidget);
    expect(find.text('Total 2 Agents'), findsOneWidget);
    expect(find.text('Inactive'), findsOneWidget);
    expect(find.text('Commission 2.5%'), findsOneWidget);
    expect(find.text('Active User'), findsOneWidget);
    expect(find.text('Not Linked'), findsOneWidget);
    expect(find.text('TOTAL AGENTS'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'kavin');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(repo.agentSearches, ['kavin']);
    expect(find.text('Suresh Agent'), findsNothing);
    expect(find.text('Total 1 Agents'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('agent overview shows the web descriptions', (tester) async {
    await _pump(tester, AgentDetailScreen(agentId: 'a2', initial: _agents[1]));
    expect(find.text('Agent Overview'), findsOneWidget);
    expect(find.text('Independent / No Company'), findsOneWidget);
    expect(find.text('Operating District'), findsOneWidget);
    expect(find.text('5%'), findsOneWidget);
    expect(find.text('Linked Customers'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Edit Agent'), findsOneWidget);
    expect(find.text('Assign Lead'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
