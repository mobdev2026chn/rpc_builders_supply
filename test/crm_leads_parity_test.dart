import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/activities_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_widgets.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_web_fields.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_actions.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_form_logic.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_rules_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/leads_history_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/leads_import_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/leads_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/leads_views.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

final _now = DateTime.now();
final _today = DateTime(_now.year, _now.month, _now.day);

/// Local timestamp [daysAgo] days back at [hour] o'clock (always that day).
String _day(int daysAgo, [int hour = 12]) =>
    _today.subtract(Duration(days: daysAgo)).add(Duration(hours: hour)).toIso8601String();

final _todayRange = DateTimeRange(
  start: _today,
  end: _today.add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1)),
);

/// GET /leads (converted leads are already dropped by the API).
final _leads = <Json>[
  {
    '_id': 'l1',
    'leadId': 'LD-1001',
    'customerName': 'Quotation Builders',
    'mobile': '9876500001',
    'email': 'quote@example.com',
    'district': 'Coimbatore',
    'address': 'Avinashi Road',
    'source': 'website',
    'leadType': 'New',
    'stage': 'Quotation Sent',
    'assignedTo': 'Priya Sales',
    'followUpDate': '2026-12-20',
    'assignedVendor': 'Kovai Cement Traders',
    'createdAt': _day(0),
  },
  {
    '_id': 'l2',
    'leadId': 'LD-1002',
    'customerName': 'Unassigned Enquiry',
    'mobile': '9876500002',
    'district': 'Chennai',
    'address': 'Main Road',
    'source': 'indiamart',
    'leadType': 'existing',
    'stage': 'New',
    'createdAt': _day(0),
  },
  {
    '_id': 'l3',
    'leadId': 'LD-1003',
    'customerName': 'Won Deal Traders',
    'mobile': '9876500003',
    'district': 'Madurai',
    'address': 'Bypass Road',
    'source': 'website',
    'stage': 'Won',
    'assignedTo': 'Ravi Sales',
    'createdAt': _day(0),
  },
  {
    '_id': 'l4',
    'leadId': 'LD-1004',
    'customerName': 'Lost Prospect',
    'mobile': '9876500004',
    'district': 'Salem',
    'address': 'Five Roads',
    'source': 'website',
    'stage': 'Lost',
    'assignedTo': 'Priya Sales',
    'createdAt': _day(0),
  },
  {
    '_id': 'l5',
    'leadId': 'LD-1005',
    'customerName': 'Old Quotation',
    'mobile': '9876500005',
    'district': 'Erode',
    'address': 'Perundurai Road',
    'source': 'website',
    'stage': 'Quotation Sent',
    'assignedTo': 'Priya Sales',
    'createdAt': _day(40),
  },
  {
    // Already a customer (CUS-0003 carries this leadId): hidden in the list.
    '_id': 'l6',
    'leadId': 'LD-1006',
    'customerName': 'Already Customer Lead',
    'mobile': '9876500006',
    'district': 'Trichy',
    'address': 'Cantonment',
    'source': 'website',
    'stage': 'Qualified',
    'assignedTo': 'Priya Sales',
    'createdAt': _day(0),
  },
  {
    '_id': 'l7',
    'leadId': 'LD-1007',
    'customerName': 'Dormant Lead',
    'mobile': '9876500007',
    'district': 'Vellore',
    'address': 'Katpadi',
    'source': 'website',
    'stage': 'Qualified',
    'assignedTo': 'Ravi Sales',
    'isActive': false,
    'inactivatedReason': 'Automatically inactivated after 30 days of no activity',
    'createdAt': _day(45),
  },
];

final _customers = <Json>[
  {
    // Converted today (its lead is no longer returned by GET /leads).
    '_id': 'c1',
    'customerId': 'CUS-0001',
    'leadId': 'LD-0900',
    'name': 'Converted Today',
    'mobile': '9000000001',
    'source': 'website',
    'assignedTo': 'Priya Sales',
    'createdAt': _day(0),
    'activityLogs': [
      {'action': 'Converted from Lead', 'performedBy': 'Priya Sales', 'timestamp': _day(0, 10)},
    ],
  },
  {
    // Created today but converted 40 days ago: not a conversion of today.
    '_id': 'c2',
    'customerId': 'CUS-0002',
    'leadId': 'LD-0901',
    'name': 'Converted Earlier',
    'mobile': '9000000002',
    'source': 'website',
    'assignedTo': 'Priya Sales',
    'createdAt': _day(0),
    'activityLogs': [
      {'action': 'Lead converted to customer', 'performedBy': 'Priya Sales', 'timestamp': _day(40)},
    ],
  },
  {
    '_id': 'c3',
    'customerId': 'CUS-0003',
    'leadId': 'LD-1006',
    'name': 'Already Customer Lead',
    'mobile': '9876500006',
    'source': 'website',
    'assignedTo': 'Priya Sales',
    'createdAt': _day(0),
  },
  {
    // Direct customer (no lead).
    '_id': 'c4',
    'customerId': 'CUS-0004',
    'name': 'Direct Buyer',
    'mobile': '9000000004',
    'source': 'walk-in',
    'assignedTo': 'Ravi Sales',
    'createdAt': _day(0),
  },
];

class _FakeCrmRepository extends CrmCoreRepository {
  _FakeCrmRepository() : super(ApiClient());

  @override
  Future<List<CrmLead>> leads() async => _leads.map(CrmLead.new).toList();

  @override
  Future<CrmLead> lead(String id) async => CrmLead(_leads.firstWhere((l) => l['_id'] == id));

  @override
  Future<String> nextLeadId() async => 'LD-1008';

  @override
  Future<Json> leadEnums() async => {
    'leadTypes': ['New', 'Existing', 'Repeat'],
  };

  @override
  Future<Json> crmSettings() async => {'leadActivityInactivityDays': 30, 'autoInactivationEnabled': true};

  @override
  Future<List<Json>> customers() async => _customers;

  @override
  Future<List<Json>> orders() async => const [];

  @override
  Future<List<Json>> rfqs() async => const [];

  @override
  Future<List<Json>> vendors({String? pincode}) async => const [];

  @override
  Future<List<StaffOption>> staffOptions() async => [
    StaffOption({'_id': 's1', 'fullName': 'Priya Sales', 'designation': 'Sales and Purchase'}),
    StaffOption({'_id': 's2', 'fullName': 'Ravi Sales', 'designation': 'Sales and Purchase'}),
  ];

  /// GET /users — the Add Lead "Assigned Staff" source.
  @override
  Future<List<Json>> users() async => [
    {'_id': 's1', 'fullName': 'Priya Sales', 'designation': 'Sales and Purchase'},
    {'_id': 's2', 'fullName': 'Ravi Sales', 'designation': 'Sales and Purchase'},
  ];

  @override
  Future<List<Json>> companyOptions() async => [
    {'_id': 'c1', 'name': 'Kovai Builders', 'companyId': 'COM-001'},
  ];

  @override
  Future<List<Json>> productDocuments() async => [
    {'_id': 'p1', 'productName': 'OPC Cement', 'productType': 'primary'},
    {'_id': 'p2', 'productName': 'Wall Putty', 'productType': 'secondary'},
  ];

  @override
  Future<List<CrmAgent>> agents() async => const [];

  @override
  Future<List<DeletedRecord>> deletedLeads() async => const [];

  @override
  Future<SalesPerformance> salesPerformance() async => SalesPerformance({
    'summary': {'totalUsers': 1, 'totalConverted': 2, 'totalAssigned': 5},
    'performance': [
      {
        'rank': 1,
        'name': 'Priya Sales',
        'email': 'priya@rpc.com',
        'totalAssigned': 5,
        'inProgressCount': 3,
        'convertedCount': 2,
        'conversionRate': 40,
        'rankingPoints': 20,
        'rating': 4.5,
      },
    ],
  });

  @override
  Future<ActivitiesResult> activities({String? scope, bool withCompanies = true}) async => ActivitiesResult([
    CrmActivity({
      '_id': 'r1',
      'activityType': 'reminder',
      'title': 'Follow-up Call',
      'taskValidator': 'Follow-up Call',
      'priority': 'High',
      'status': 'Pending',
      'dueDateTime': _now.add(const Duration(hours: 2)).toUtc().toIso8601String(),
      'lead': {'_id': 'l1', 'leadId': 'LD-1001', 'customerName': 'Quotation Builders'},
    }),
  ]);
}

class _FakeStaffRepository extends StaffRepository {
  _FakeStaffRepository() : super(ApiClient());

  @override
  Future<int> unreadCount() async => 0;

  @override
  Future<List<InventoryItem>> inventory() async => const [];
}

class _FakeAuth extends AuthController {
  _FakeAuth() : super(ApiClient(), SessionStore());
}

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1080, 7200);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);

  final auth = _FakeAuth();
  await auth.debugSignInForTest({
    '_id': 'u1',
    'fullName': 'Super Admin',
    'email': 'superadmin@rpcbuilders.com',
    'roleName': 'SuperAdmin',
  });
  final staffRepo = _FakeStaffRepository();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        Provider<CrmCoreRepository>.value(value: _FakeCrmRepository()),
        Provider<StaffRepository>.value(value: staffRepo),
        ChangeNotifierProvider(create: (_) => ThemeController()),
        ChangeNotifierProvider(create: (_) => NotificationCenter(auth, staffRepo)),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: screen),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Text whose upper-cased value equals [label] (KPI tiles may upper-case).
Finder _label(String label) =>
    find.byWidgetPredicate((w) => w is Text && (w.data ?? '').toUpperCase() == label.toUpperCase());

/// An option of the open pick sheet.
Finder _sheetOption(String label) => find.descendant(of: find.byType(ListTile), matching: find.text(label));

CrmDashboardMetrics _metrics(String employee) => CrmDashboardMetrics.compute(
  CrmDashboardData(leads: _leads.map(CrmLead.new).toList(), customers: _customers, orders: const []),
  scope: CrmUserScope(AppUser({'_id': 'u1', 'fullName': 'Super Admin'}, SessionType.staff), isSuperAdmin: true),
  range: _todayRange,
  employee: employee,
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Lead form parity', () {
    test('option lists fall back like the web and label sources the web way', () {
      final enums = LeadFormEnums.fromJson({
        'data': {
          'types': ['New', 'existing'],
        },
      });
      expect(enums.sources, leadFormDefaultSources);
      expect(enums.leadTypes, ['New', 'existing']);
      expect(enums.priorities, ['Low', 'Medium', 'High', 'Urgent']);
      final agents = <Json>[
        {'_id': 'a1', 'agentId': 'AG-01', 'agentName': 'Kumar Agent', 'status': 'active'},
        {'_id': 'a2', 'agentId': 'AG-02', 'agentName': 'Old Agent', 'status': 'inactive'},
        {'_id': 'a3', 'agentName': 'No Status'},
        {'_id': 'a9', 'agentId': 'AG-09', 'status': 'active'},
      ];
      // KZ labels; Live Marketing is added when the enums lack it, "agent" dropped.
      final opts = leadFormSourceOptions(
        sources: const ['whatsapp', 'indiamart', 'referel', 'agent'],
        agents: agents,
        isAgentLogin: false,
      );
      expect(opts.map((o) => o.label), ['WhatsApp', 'IndiaMART', 'Referral', 'Live Marketing', '[AG-01]', '[AG-09]']);
      expect(opts.first.group, 'Standard Channels');
      expect(opts[3].value, 'live_marketing');
      expect(opts[4].value, 'agent:a1');
      expect(opts[4].group, 'Registered Agents (2)');
      expect(opts[5].agentName, 'Agent');
      // The default list already ends with Live Marketing (no duplicate).
      final defaults = leadFormSourceOptions(sources: leadFormDefaultSources, agents: const [], isAgentLogin: false);
      expect(defaults.map((o) => o.label), [
        'WhatsApp',
        'IndiaMART',
        'Facebook',
        'Website',
        'Direct',
        'Referral',
        'Live Marketing',
      ]);
      // `sources: []` from the API is kept (truthy in JS): only Live Marketing.
      final empty = LeadFormEnums.fromJson({'sources': <String>[]});
      expect(
        leadFormSourceOptions(sources: empty.sources, agents: const [], isAgentLogin: false).map((o) => o.value),
        ['live_marketing'],
      );
      // Agent logins only see their own agents.
      final mine = leadFormSourceOptions(
        sources: leadFormDefaultSources,
        agents: agents,
        isAgentLogin: true,
        agentIds: const ['a9'],
      );
      expect(mine.map((o) => o.value), ['agent:a9']);
      expect(mine.single.group, 'Registered Agents (1)');
    });

    test('assigned staff options follow F1 / N1 and the super admin rule', () {
      final users = <Json>[
        {'_id': 's2', 'fullName': 'Ravi Sales', 'designation': 'Sales & Purchase'},
        {'_id': 's3', 'fullName': 'Arun Accounts', 'designation': 'Accounts'},
        {'_id': 's1', 'fullName': 'Priya Sales', 'designation': 'sales-and-purchase'},
        {'_id': 's4', 'fullName': 'Gone Sales', 'designation': 'Sales and Purchase', 'isActive': false},
      ];
      // Super admin: Sales & Purchase staff by name, self added as "(Super Admin)", old assignee kept.
      final admin = leadFormStaffChoices(
        users: users,
        user: {'_id': 'u1', 'fullName': 'Boss'},
        isSuperAdmin: true,
        leadIsAgentOrReferral: false,
        currentAssignedTo: 'Old Staff',
        currentAssignedToUserId: 'x1',
      );
      expect(admin.map((o) => o.label), ['Boss (Super Admin)', 'Old Staff', 'Priya Sales', 'Ravi Sales']);
      expect(leadFormFindStaff(admin, 'x1')?.userName, 'Old Staff');
      // Sales & Purchase user with Other Access: self and the people they can see, any designation.
      final sales = leadFormStaffChoices(
        users: users,
        user: {
          '_id': 's1',
          'fullName': 'Priya Sales',
          'designation': 'Sales and Purchase',
          'otherAccessUsers': ['s3'],
        },
        isSuperAdmin: false,
        leadIsAgentOrReferral: false,
      );
      expect(sales.map((o) => o.label), ['Priya Sales', 'Arun Accounts']);
      // An agent / referral lead always lists the Sales & Purchase staff.
      final agentLead = leadFormStaffChoices(
        users: users,
        user: {'_id': 's1', 'fullName': 'Priya Sales', 'designation': 'Sales and Purchase'},
        isSuperAdmin: false,
        leadIsAgentOrReferral: true,
      );
      expect(agentLead.map((o) => o.label), ['Priya Sales', 'Ravi Sales']);
    });

    test('an agent assignment rule freezes its next active user on create only', () {
      final rules = [
        AssignmentRule({
          '_id': 'r1',
          'source': 'agent:a1',
          'district': 'Coimbatore',
          'leadType': 'new',
          'roundRobinIndex': 3,
          'assignedUsers': [
            {'_id': 's1', 'fullName': 'Priya Sales'},
            {'_id': 's9', 'fullName': 'Off Duty', 'isActive': false},
            {'_id': 's2', 'fullName': 'Ravi Sales'},
          ],
        }),
      ];
      LeadRuleAssignee? rule({String source = 'agent:a1', String type = 'New', bool edit = false}) =>
          leadFormRuleAssignee(rules: rules, source: source, district: 'coimbatore', leadType: type, isEdit: edit);
      expect(rule()?.userName, 'Ravi Sales');
      expect(rule(type: 'existing'), isNull);
      expect(rule(source: 'website'), isNull);
      expect(rule(edit: true), isNull);
      final choices = leadFormStaffChoices(
        users: const [],
        user: {'_id': 'u1', 'fullName': 'Boss'},
        isSuperAdmin: true,
        leadIsAgentOrReferral: false,
        rule: rule(),
      );
      expect(choices.first.label, 'Ravi Sales');
    });

    test('IndiaMART location lock knows district aliases', () {
      expect(leadLocationRestriction({'source': 'website', 'state': 'Kerala'}).isRestricted, isFalse);
      final trichy = leadLocationRestriction({'source': 'indiamart', 'district': 'Trichy', 'state': 'Tamil Nadu'});
      expect(trichy.isIndiamart, isTrue);
      expect(trichy.isRestricted, isFalse);
      final kerala = leadLocationRestriction({'source': 'IndiaMART', 'state': 'Kerala', 'city': 'Kochi'});
      expect(kerala.level, 'state');
      expect(kerala.message, 'This lead is from another state. Only Tamil Nadu leads can be edited.');
      expect(kerala.original['district'], 'Kochi');
      final outside = leadLocationRestriction({
        'source': 'indiamart',
        'district': 'Bengaluru',
        'deliveryAddress': 'MG Road',
        'pincode': '—',
      });
      expect(outside.level, 'district');
      expect(outside.original['address'], 'MG Road');
      expect(outside.original['pincode'], '');
      expect(leadFormTnDistrict('cbe'), 'Coimbatore');
      expect(leadFormTnDistrict('Kancheepuram'), '');
    });

    test('edit prefill reads the requirement field only and names images like the web', () {
      final f = leadFormPrefill(
        {
          'leadId': 'LD-1',
          'customerName': 'Ravi',
          'mobile': '+91 98765 43210',
          'source': 'agent',
          'agentName': 'Kumar Agent',
          'notes': [
            {'content': 'Do not copy me'},
          ],
          'images': [
            {'url': 'https://x/1.jpg'},
            {'url': 'https://x/2.jpg', 'name': 'site.jpg'},
          ],
          'district': '—',
          'location': 'Salem',
          'assignedTo': 'Priya Sales',
          'assignedToUser': 's1',
        },
        agentOptions: leadFormAgentOptions([
          {'_id': 'a1', 'agentId': 'AG-01', 'agentName': 'Kumar Agent', 'status': 'active'},
        ]),
        isSalesStaff: false,
        userId: 'u1',
      );
      expect(f.requirement, '');
      expect(f.mobile, '9876543210');
      expect(f.source, 'agent:a1');
      expect(f.district, 'Salem');
      expect(f.assignedTo, 's1');
      expect(f.state, 'TamilNadu');
      expect(f.images.map((i) => i['name']), ['lead-image-1.jpg', 'site.jpg']);
      final self = leadFormPrefill(
        {'source': 'website', 'assignedToUser': 's2', 'requirement': '10 bags'},
        agentOptions: const [],
        isSalesStaff: true,
        userId: 's1',
      );
      expect(self.assignedTo, 's1');
      expect(self.requirement, '10 bags');
    });

    test('request body matches the web onFinish', () {
      final staff = [
        const LeadStaffChoice(label: 'Priya Sales', value: 's1', userId: 's1', userName: 'Priya Sales'),
      ];
      final agents = leadFormAgentOptions([
        {'_id': 'a1', 'agentId': 'AG-01', 'agentName': 'Kumar Agent', 'status': 'active'},
      ]);
      final follow = DateTime(2030, 1, 2, 10, 30);
      Json body(LeadFormValues v, {bool edit = false, bool sales = false, Json? lead, bool rule = false}) =>
          buildLeadFormBody(
            v: v,
            lead: lead,
            isEdit: edit,
            isSalesStaff: sales,
            userId: 's1',
            userName: 'Priya Sales',
            isAgentLogin: false,
            staffChoices: staff,
            agentOptions: agents,
            ruleApplied: rule,
            restriction: leadLocationRestriction(edit ? lead : null),
          );
      final create = body(
        LeadFormValues(
          customerName: ' Ravi ',
          mobile: '9876543210',
          leadDate: DateTime(2030, 1, 1),
          source: 'agent:a1',
          district: 'Salem',
          address: 'Main Rd',
          pincode: '636001',
          password: ' secret1 ',
          images: const [
            {'url': 'https://x/1.jpg'},
          ],
          followUp: follow,
        ),
        rule: true,
      );
      expect(create['source'], 'agent');
      expect(create['agent'], 'a1');
      expect(create['agentName'], 'Kumar Agent');
      expect(create['location'], 'Salem');
      expect(create['state'], 'TamilNadu');
      expect(create['assignedTo'], '');
      expect(create.containsKey('assignedToUser'), isFalse);
      expect(create['_useAgentAssignmentRule'], isTrue);
      expect(create['followUpDate'], '2030-01-02');
      expect(create['followUpDateTime'], follow.toUtc().toIso8601String());
      expect(create['password'], 'secret1');
      expect(create['images'], [
        {'url': 'https://x/1.jpg', 'name': 'lead-image.jpg'},
      ]);
      expect(create.containsKey('convertToCustomer'), isFalse);
      // Sales & Purchase staff own the website leads they add.
      final own = body(
        LeadFormValues(customerName: 'A', mobile: '9876543210', leadDate: DateTime(2030), source: 'website'),
        sales: true,
      );
      expect(own['assignedTo'], 'Priya Sales');
      expect(own['assignedToUser'], 's1');
      expect(own['assignedBy'], 'Priya Sales');
      expect(own['agent'], isNull);
      // A locked IndiaMART lead keeps its saved location; no follow-up on edit.
      final Json lead = {
        '_id': 'l1',
        'source': 'indiamart',
        'state': 'Kerala',
        'district': 'Ernakulam',
        'location': 'Kochi',
        'address': 'Marine Drive',
        'pincode': '682001',
        'assignedBy': 'Admin',
        'isActive': false,
      };
      final edit = body(
        LeadFormValues(
          customerName: 'A',
          mobile: '9876543210',
          leadDate: DateTime(2030),
          source: 'indiamart',
          district: 'Salem',
          assignedTo: 's1',
          followUp: follow,
        ),
        edit: true,
        lead: lead,
      );
      expect(edit['district'], 'Ernakulam');
      expect(edit['location'], 'Kochi');
      expect(edit['state'], 'Kerala');
      expect(edit['assignedBy'], 'Admin');
      expect(edit['isActive'], isFalse);
      expect(edit.containsKey('followUpDate'), isFalse);
    });

    test('request body always sends the newer web keys (AddLead.jsx onFinish)', () {
      Json body(LeadFormValues v) => buildLeadFormBody(
        v: v,
        lead: null,
        isEdit: false,
        isSalesStaff: false,
        userId: 'u1',
        userName: 'Boss',
        isAgentLogin: false,
        staffChoices: const [],
        agentOptions: const [],
        ruleApplied: false,
        restriction: const LeadLocationRestriction(),
      );
      // Empty / hidden fields still go out, as ''/0/[].
      final plain = body(
        LeadFormValues(
          customerName: 'A',
          mobile: '9876543210',
          leadDate: DateTime(2030),
          source: 'website',
          constructionStage: 'Stage 1',
          sitePhoto: 'https://x/site.jpg',
        ),
      );
      expect(plain['sitePhoto'], '');
      expect(plain['constructionStage'], '');
      expect(plain['liveMarketingRating'], 0);
      expect(plain['customerCategory'], '');
      expect(plain['customerType'], '');
      expect(plain['productCategoryType'], '');
      expect(plain['products'], isEmpty);
      expect(plain['additionalContacts'], isEmpty);
      // Live Marketing with the stage rating, category / type, products and
      // the valid contact rows only (trimmed name, 10 digits).
      final rows = [
        CrmContactRow(name: ' Site Engineer ', phone: '98765 43210'),
        CrmContactRow(name: 'No Phone', phone: '98765'),
        CrmContactRow(phone: '9876500000'),
      ];
      addTearDown(() {
        for (final r in rows) {
          r.dispose();
        }
      });
      final live = body(
        LeadFormValues(
          customerName: 'A',
          mobile: '9876543210',
          leadDate: DateTime(2030),
          source: 'live_marketing',
          leadProfession: ' Kovai Builders ',
          constructionStage: 'Stage 2',
          sitePhoto: 'https://x/site.jpg',
          customerCategory: 'Company',
          customerType: 'Builders',
          productCategoryType: 'Primary',
          products: const ['OPC Cement'],
          additionalContacts: rows,
        ),
      );
      expect(live['source'], 'live_marketing');
      expect(live['company'], 'Kovai Builders');
      expect(live['leadProfession'], 'Kovai Builders');
      expect(live['sitePhoto'], 'https://x/site.jpg');
      expect(live['constructionStage'], 'Stage 2');
      expect(live['liveMarketingRating'], 4);
      expect(live['customerCategory'], 'Company');
      expect(live['customerType'], 'Builders');
      expect(live['productCategoryType'], 'primary');
      expect(live['products'], ['OPC Cement']);
      expect(live['additionalContacts'], [
        {'contactName': 'Site Engineer', 'phoneNumber': '9876543210'},
      ]);
      // A live marketing lead without a stage rates 0.
      final noStage = body(
        LeadFormValues(customerName: 'A', mobile: '9876543210', leadDate: DateTime(2030), source: 'Live Marketing'),
      );
      expect(noStage['constructionStage'], '');
      expect(noStage['liveMarketingRating'], 0);
    });

    test('edit prefill loads the newer web fields', () {
      final f = leadFormPrefill(
        {
          'source': 'live_marketing',
          'constructionStage': 'Stage 3',
          'sitePhoto': 'https://x/site.jpg',
          'customerCategory': 'Individual',
          'customerType': 'end USER',
          'productCategoryType': 'Secondary',
          'products': ['Wall Putty'],
          'additionalContacts': [
            {'name': 'Mason', 'phone': '+91 98765 43210'},
            {'contactName': 'Helper', 'phoneNumber': '9876500000'},
          ],
          'company': 'Kovai Builders',
        },
        agentOptions: const [],
        isSalesStaff: false,
        userId: 'u1',
      );
      expect(f.source, 'live_marketing');
      expect(f.constructionStage, 'Stage 3');
      expect(f.sitePhoto, 'https://x/site.jpg');
      expect(f.customerCategory, 'Individual');
      expect(f.customerType, 'End user');
      expect(f.productCategoryType, 'secondary');
      expect(f.products, ['Wall Putty']);
      expect(f.leadProfession, 'Kovai Builders');
      expect(f.additionalContacts, [
        {'contactName': 'Mason', 'phoneNumber': '9198765432'},
        {'contactName': 'Helper', 'phoneNumber': '9876500000'},
      ]);
      // A type outside the category's options is dropped.
      final odd = leadFormPrefill(
        {'customerCategory': 'Company', 'customerType': 'Mesthri'},
        agentOptions: const [],
        isSalesStaff: false,
        userId: 'u1',
      );
      expect(odd.customerCategory, 'Company');
      expect(odd.customerType, isNull);
      expect(odd.products, isEmpty);
      expect(odd.additionalContacts, isEmpty);
    });

    test('field rules use the web messages', () {
      expect(leadFormMobileError(''), 'Please enter mobile number');
      expect(leadFormMobileError('98765'), 'Mobile number must be 10 digits');
      expect(leadFormMobileError('1234567890'), 'Please enter a valid 10-digit mobile number');
      expect(leadFormMobileError('9876543210'), isNull);
      expect(leadFormEmailError('', 'secret1'), 'Email is required when creating a portal login password');
      expect(leadFormEmailError('bad', ''), 'Please enter a valid email address');
      expect(leadFormPincodeError(''), 'Pincode is required');
      expect(leadFormPincodeError('6410'), 'Please enter a valid 6-digit pincode');
      final now = DateTime(2030, 1, 1, 12);
      expect(leadFormFollowUpError(null, now: now), 'Please select the follow-up date');
      expect(leadFormFollowUpError(DateTime(2030, 1, 1, 11), now: now), 'Follow-up date cannot be in the past');
      expect(leadFormFollowUpError(DateTime(2030, 1, 1, 13), now: now), isNull);
    });

    test('Google Maps links autofill address and district', () async {
      const url = 'https://www.google.com/maps/place/Gandhipuram,+Coimbatore,+Tamil+Nadu/@11.0168,76.9558,17z';
      expect(leadFormIsMapsLink(url), isTrue);
      expect(leadFormIsMapsLink('https://example.com/x'), isFalse);
      final link = parseGoogleMapsLink(url);
      expect(link.lat, 11.0168);
      expect(link.placeName, 'Gandhipuram, Coimbatore, Tamil Nadu');
      final fromName = composeMapsAutofill(link, null);
      expect(fromName.address, 'Gandhipuram, Coimbatore, Tamil Nadu');
      expect(fromName.district, 'Coimbatore');
      final res = await leadFormMapsAutofill(
        url,
        reverse: (lat, lng) async => {
          'address': {
            'road': 'Cross Cut Road',
            'suburb': 'Gandhipuram',
            'city': 'Coimbatore',
            'state_district': 'Coimbatore District',
            'postcode': '641 012',
          },
        },
      );
      expect(res.address, 'Cross Cut Road, Gandhipuram, Coimbatore, - 641012');
      expect(res.district, 'Coimbatore');
      expect(res.pincode, '641012');
    });
  });

  group('Dashboard/activities parity', () {
    CrmUserScope staffScope(Json user) => CrmUserScope(AppUser(user, SessionType.staff), isSuperAdmin: false);
    CrmDashboardMetrics compute(CrmUserScope scope, String employee, {List<Json> orders = const []}) =>
        CrmDashboardMetrics.compute(
          CrmDashboardData(leads: _leads.map(CrmLead.new).toList(), customers: _customers, orders: orders),
          scope: scope,
          range: _todayRange,
          employee: employee,
        );

    test('staff without Other Access are pinned to their own name', () {
      final scope = staffScope({'_id': 'u9', 'fullName': 'Priya Sales', 'email': 'priya@rpc.com'});
      expect(crmDashCanPickEmployee(scope), isFalse);
      expect(crmDashOwnEmployee(scope), 'Priya Sales');
      expect(crmDashOwnEmployee(staffScope({'_id': 'u9', 'email': 'x@rpc.com'})), 'x@rpc.com');
      expect(crmDashOwnEmployee(staffScope({'_id': 'u9'})), 'My Queue');
      final m = compute(scope, crmDashOwnEmployee(scope));
      expect(m.leads.map((l) => l.leadId), ['LD-1001', 'LD-1004', 'LD-1006']);
      expect(m.salesEmployees, ['Priya Sales']);
      expect(m.employees.single.name, 'Priya Sales');
    });

    test('Other Access shows the employee select with own + granted names', () {
      final scope = staffScope({
        '_id': 'u9',
        'fullName': 'Priya Sales',
        'otherAccessUsers': [
          {'_id': 's2', 'fullName': 'Ravi Sales'},
          {'_id': 'u9', 'fullName': 'Priya Sales'},
          {'_id': 's3', 'email': 'kumar@rpc.com'},
        ],
      });
      expect(crmDashCanPickEmployee(scope), isTrue);
      final m = compute(scope, 'all');
      expect(m.salesEmployees, ['Priya Sales', 'Ravi Sales', 'kumar@rpc.com']);
      expect(m.leads.map((l) => l.leadId), ['LD-1001', 'LD-1003', 'LD-1004', 'LD-1006']);
      // Bare id strings carry no Other Access id on the web.
      expect(
        crmDashCanPickEmployee(staffScope({'_id': 'u9', 'fullName': 'X', 'otherAccessUsers': ['s2']})),
        isFalse,
      );
    });

    test('super admin employee list keeps first-seen order', () {
      final m = CrmDashboardMetrics.compute(
        CrmDashboardData(
          leads: [
            CrmLead({'_id': 'a', 'assignedTo': 'Zara', 'createdAt': _day(0)}),
            CrmLead({'_id': 'b', 'assignedTo': 'Anil', 'createdAt': _day(0)}),
          ],
          customers: [
            {'_id': 'c', 'leadId': 'LD-1', 'assignedTo': 'Bala'},
            {'_id': 'd', 'assignedTo': 'Aaron'},
          ],
          orders: const [],
        ),
        scope: CrmUserScope(AppUser({'_id': 'u1'}, SessionType.staff), isSuperAdmin: true),
        range: _todayRange,
        employee: 'all',
      );
      expect(m.salesEmployees, ['Zara', 'Anil', 'Bala']);
    });

    test('pipeline buckets read lead.stage only; orders match order.customer only', () {
      expect(CrmDashboardMetrics.stageOf(CrmLead({'status': 'Won'})), '');
      expect(CrmDashboardMetrics.stageOf(CrmLead({'stage': 'Won', 'status': 'Won'})), 'Won');
      final scope = staffScope({'_id': 'u9', 'fullName': 'Priya Sales'});
      final m = compute(
        scope,
        'Priya Sales',
        orders: [
          {'_id': 'o1', 'customer': 'Converted Today', 'orderDate': _day(0)},
          {'_id': 'o2', 'customerName': 'Converted Today', 'orderDate': _day(0)},
        ],
      );
      expect(m.orders.map((o) => o['_id']), ['o1']);
    });

    test('agents KPI uses the API total; money uses en-IN', () {
      final m = CrmDashboardMetrics.compute(
        CrmDashboardData(
          leads: const [],
          customers: const [],
          orders: const [],
          agents: [
            {'_id': 'a1', 'status': 'active', 'createdAt': _day(0), 'commission': 2},
          ],
          agentsTotal: 3,
        ),
        scope: CrmUserScope(AppUser({'_id': 'u1'}, SessionType.staff), isSuperAdmin: true),
        range: _todayRange,
        employee: 'all',
      );
      final kpis = m.view('agents').kpis;
      expect(kpis[0].value, '3');
      expect(kpis[0].helper, '1 added in period');
      expect(kpis[2].value, '2');
      expect(crmDashMoney(1234567.5), '₹12,34,567.5');
      expect(crmDashMoney(0), '₹0');
    });

    final now = DateTime(2026, 12, 14, 12);
    String at(Duration d) => now.add(d).toUtc().toIso8601String();
    final company = CrmActivity({
      '_id': 'a1',
      'activityType': 'reminder',
      'companyRecord': true,
      'category': 'upcoming',
      'title': 'Visit plant',
      'taskValidator': 'On-site Client Visit',
      'type': 'On-site Client Visit',
      'priority': 'High',
      'dueDateTime': at(const Duration(days: 2)),
      'createdByName': 'Staff',
      'lead': {
        'companyDbId': 'co1',
        'companyId': 'COM-1',
        'customerName': 'Acme Infra',
        'assignedTo': 'Unassigned',
        'isCompany': true,
      },
    });
    final customer = CrmActivity({
      '_id': 'a2',
      'activityType': 'reminder',
      'customerRecord': true,
      'category': 'overdue',
      'title': 'Call back',
      'notes': '',
      'description': 'Cement rates',
      'priority': 'Medium',
      'dueDateTime': at(const Duration(days: -1)),
      'createdByName': 'Ravi Sales',
      'lead': {
        'customerDbId': 'c1',
        'customerId': 'CUS-1',
        'leadId': 'LD-9',
        'customerName': 'Bala',
        'assignedTo': 'Priya Sales',
        'isCustomer': true,
      },
    });
    final oldLog = CrmActivity({
      '_id': 'a3',
      'activityType': 'followup',
      'category': 'completed',
      'type': 'Phone Call',
      'title': 'Phone Call Interaction',
      'notes': 'Discussed price',
      'status': 'Completed',
      'dueDateTime': at(const Duration(days: -3)),
      'lead': {'leadDbId': 'l1', 'leadId': 'LD-1', 'customerName': 'Chitra', 'assignedTo': 'Priya Sales'},
    });
    final recentDone = CrmActivity({
      '_id': 'a4',
      'activityType': 'reminder',
      'category': 'completed',
      'title': 'Sent catalog',
      'status': 'Completed',
      'dueDateTime': at(const Duration(days: -1)),
      'lead': {'leadDbId': 'l2', 'leadId': 'LD-2', 'customerName': 'Devi', 'isCustomer': true},
    });

    test('activities sort and filter like the Activities page', () {
      final sorted = sortActivities([oldLog, company, recentDone, customer]);
      expect(sorted.map((a) => a.id), ['a2', 'a1', 'a4', 'a3']);
      // Customer target = customerRecord only; lead.isCustomer alone stays a lead.
      expect(filterActivities(sorted, targets: {'customer'}).map((a) => a.id), ['a2']);
      expect(filterActivities(sorted, targets: {'lead'}).map((a) => a.id), ['a4', 'a3']);
      expect(filterActivities(sorted, staff: {'Ravi Sales'}).map((a) => a.id), ['a2']);
      expect(activityStaffOptions(sorted), ['Priya Sales', 'Ravi Sales']);
      // leadId || customerId: a customer with a leadId is not found by its customerId.
      expect(activityMatchesSearch(customer, 'ld-9'), isTrue);
      expect(activityMatchesSearch(customer, 'CUS-1'), isFalse);
      expect(activityMatchesSearch(company, 'COM-1'), isFalse);
      // notes || description on the page; notes only in the scoped tab.
      expect(activityMatchesSearch(customer, 'cement'), isTrue);
      expect(activityMatchesSearch(customer, 'cement', scoped: true), isFalse);
    });

    test('due tags use dayjs relative wording', () {
      String rel(Duration d) => dayjsRelative(now.add(d), now: now);
      expect(rel(const Duration(seconds: 30)), 'a few seconds');
      expect(rel(const Duration(seconds: 60)), 'a minute');
      expect(rel(const Duration(minutes: 5)), '5 minutes');
      expect(rel(const Duration(minutes: 50)), 'an hour');
      expect(rel(const Duration(hours: 3)), '3 hours');
      expect(rel(const Duration(hours: 30)), 'a day');
      expect(rel(const Duration(days: -3)), '3 days');
      expect(rel(const Duration(days: 40)), 'a month');
      expect(rel(const Duration(days: 100)), '3 months');
      expect(rel(const Duration(days: 400)), 'a year');
      expect(rel(const Duration(days: 800)), '2 years');
      expect(activityDueTag(customer, now: now), 'Overdue by a day');
      expect(activityDueTag(company, now: now), 'In 2 days');
      expect(activityDueTag(oldLog, now: now), 'Completed');
      expect(activityDueTag(CrmActivity({'title': 'x'})), isNull);
    });

    test('task modal bodies', () {
      final due = DateTime(2026, 12, 20, 15, 30);
      final lead = taskRequestBody(
        title: '  Call  ',
        taskValidator: 'Follow-up Call',
        description: ' notes ',
        status: 'Pending',
        targetType: 'lead',
        due: due,
        sendDate: true,
      );
      expect(lead, {
        'title': 'Call',
        'taskValidator': 'Follow-up Call',
        'description': 'notes',
        'priority': 'Medium',
        'status': 'Pending',
        'date': due.toUtc().toIso8601String(),
      });
      final co = taskRequestBody(
        title: '',
        taskValidator: 'Online Demo Meeting',
        description: '',
        status: 'Completed',
        targetType: 'company',
        due: due,
        sendDate: true,
      );
      expect(co['title'], 'Online Demo Meeting');
      expect(co['date'], '2026-12-20');
      expect(co['dueDateTime'], due.toUtc().toIso8601String());
      final unchanged = taskRequestBody(
        title: 'x',
        taskValidator: 'Follow-up Call',
        description: '',
        status: 'Pending',
        targetType: 'customer',
        due: due,
        sendDate: false,
      );
      expect(unchanged.containsKey('date'), isFalse);
      expect(reminderRequestBody(title: ' Call ', date: due, priority: 'High', status: 'Pending'), {
        'title': 'Call',
        'date': due.toUtc().toIso8601String(),
        'priority': 'High',
        'status': 'Pending',
      });
    });
  });

  group('Lead rules parity', () {
    final staff = ruleStaffOptions([
      {'_id': 'u2', 'fullName': 'Ravi', 'email': 'ravi@rpc.com', 'designation': 'Sales & Purchase'},
      {'_id': 'u1', 'fullName': 'Arun', 'email': 'arun@rpc.com', 'designation': 'sales_and-purchase'},
      {'_id': 'u3', 'fullName': 'Off', 'designation': 'Sales and Purchase', 'isActive': false},
      {'_id': 'u4', 'fullName': 'Acc', 'designation': 'Accounts'},
      {
        '_id': 'u5',
        'fullName': 'Cust',
        'designation': 'Sales and Purchase',
        'role': {'name': 'Customer'},
      },
    ]);
    final rules = [
      AssignmentRule({
        '_id': 'r1',
        'source': 'indiamart',
        'district': 'Coimbatore',
        'leadType': 'new',
        'assignedUsers': ['u1', 'gone'],
      }),
      AssignmentRule({
        '_id': 'r2',
        'source': 'website',
        'district': 'Salem',
        'leadType': 'exists',
        'assignedUsers': [
          {'_id': 'u2', 'fullName': 'Ravi', 'email': 'ravi@rpc.com', 'designation': 'Sales Lead'},
        ],
      }),
      AssignmentRule({'_id': 'r3', 'source': 'agent:a1', 'district': 'Madurai', 'assignedUsers': []}),
    ];
    final rows = [for (final r in rules) RuleView(r, staff)];

    test('staff options are active Sales and Purchase users of GET /users, by name', () {
      expect(staff.map((s) => s.id), ['u1', 'u2']);
    });

    test('rule rows resolve id-only users and normalise the lead type', () {
      expect(rows[0].userName, 'Arun, Assigned Staff');
      expect(rows[0].method, 'Round-Robin (2)');
      expect(rows[1].leadType, 'existing');
      expect(rows[1].users.single.userDesignation, 'Sales Lead');
      expect(rows[1].method, 'Direct');
      expect(rows[2].users, isEmpty);
    });

    test('search covers district, users, source and type tags; filters by source / type / user', () {
      List<String> ids(List<RuleView> r) => [for (final v in r) v.id];
      expect(ids(filterRuleViews(rows, query: 'exists')), ['r2']);
      expect(ids(filterRuleViews(rows, query: 'indiamart')), ['r1']);
      expect(ids(filterRuleViews(rows, query: 'arun@')), ['r1']);
      expect(ids(filterRuleViews(rows, query: 'madu')), ['r3']);
      expect(ids(filterRuleViews(rows, types: {'existing'})), ['r2']);
      expect(ids(filterRuleViews(rows, users: {'u1'})), ['r1']);
      expect(ids(filterRuleViews(rows, sources: {'agent:a1'})), ['r3']);
      final c = ruleCounts(rows);
      expect([c.total, c.indiamart, c.website, c.whatsapp], [3, 1, 1, 0]);
    });

    test('agent sources are labelled like the web', () {
      final agents = [
        CrmAgent({'_id': 'A1', 'agentId': 'AG-01', 'agentName': 'Kumar'}),
      ];
      final labels = ruleAgentLabels(agents);
      expect(ruleRowSourceLabel('agent:a1', labels), 'AG-01 — Kumar');
      expect(ruleRowSourceLabel('website', labels), 'Website');
      expect(ruleFormSourceLabel('agent:A1', agents), 'AG-01');
      expect(ruleFormSources(agents), ['indiamart', 'website', 'whatsapp', 'agent:A1']);
    });

    test('district availability follows the rule modal', () {
      final a = RuleAvailability(rules);
      expect(a.taken('indiamart', 'Coimbatore', 'new'), isTrue);
      expect(a.taken('indiamart', 'Coimbatore', 'existing'), isFalse);
      // No lead type picked → both types count, so Coimbatore still has a free pair.
      expect(a.createDistricts({'indiamart'}, {}), contains('Coimbatore'));
      expect(a.createDistricts({'indiamart'}, {'new'}), isNot(contains('Coimbatore')));
      expect(a.createDistricts({'whatsapp'}, {}).first, 'All Districts');
      expect(a.keepDistricts({'Coimbatore', 'Erode'}, {'indiamart'}, {'new'}), {'Erode'});
      // Edit: the rule keeps its own district until its source or type changes.
      expect(a.editDistricts(rules[0], 'indiamart', 'new'), contains('Coimbatore'));
      expect(a.keeps(rules[1], 'indiamart', 'new', 'Coimbatore'), isFalse);
      // A rule without users does not hold its district.
      expect(a.taken('agent:a1', 'Madurai', 'new'), isFalse);
    });

    test('allocation growth badge and leads link', () {
      AllocationStats s(int total, int yesterday, int prev) => AllocationStats({
        'summary': {'totalAllocated': total, 'yesterdayCount': yesterday, 'previousDayCount': prev},
      });
      expect(AllocationGrowth.of(s(4, 0, 4), hasDate: true).text, '0% (+0)');
      expect(AllocationGrowth.of(s(6, 0, 4), hasDate: true).text, '+50% (+2)');
      expect(AllocationGrowth.of(s(0, 3, 4), hasDate: false).text, '-25% (-1)');
      expect(AllocationGrowth.of(s(0, 3, 4), hasDate: false).label, 'yesterday vs prev day');
      expect(AllocationGrowth.of(s(2, 0, 0), hasDate: true).pct, 100);

      final u = AllocationUser({'userId': 'u1', 'userName': 'Arun Kumar Raj', 'total': 3});
      expect(allocationBarName(u), 'Arun Kumar');
      expect(allocationLeadsQuery(u, date: DateTime(2026, 12, 1), sources: {'website'}), {
        'userId': 'u1',
        'date': '2026-12-01',
        'source': 'website',
      });
      expect(allocationLeadsQuery(AllocationUser({'userId': 'name:x', 'userName': 'X'}), sources: {'manual'}), {
        'userName': 'X',
      });
    });
  });

  group('CRM dashboard metrics', () {
    test('converted counts lead conversions of the period plus won leads', () {
      final m = _metrics('all');
      expect(m.leads.map((l) => l.leadId), ['LD-1001', 'LD-1002', 'LD-1003', 'LD-1004', 'LD-1006']);
      // CUS-0001 (converted today) + CUS-0003 (no log → createdAt) + the Won lead.
      expect(m.converted, 3);
      expect(m.quotations, 1);
      expect(m.newInquiries, 1);
      expect(m.followUp, 1);
      expect(m.lost, 1);
      expect(m.customers, hasLength(4));
    });

    test('employee filter supports Unassigned and applies to customers', () {
      final unassigned = _metrics(crmDashUnassigned);
      expect(unassigned.leads.map((l) => l.leadId), ['LD-1002']);
      expect(unassigned.customers, isEmpty);
      expect(unassigned.converted, 0);
      expect(unassigned.employees.single.name, 'Unassigned');

      final priya = _metrics('Priya Sales');
      expect(priya.leads, hasLength(3));
      expect(priya.customers, hasLength(3));
      expect(priya.converted, 2);

      final ravi = _metrics('ravi sales');
      expect(ravi.converted, 1);
      expect(ravi.customers.single['customerId'], 'CUS-0004');
    });

    test('employee table rows of All Employees', () {
      final rows = {for (final e in _metrics('all').employees) e.name: e};
      expect(rows.keys, containsAll(['Priya Sales', 'Ravi Sales']));
      expect(rows['Priya Sales']!.enquiries, 3);
      expect(rows['Priya Sales']!.quotations, 1);
      expect(rows['Priya Sales']!.converted, 2);
      expect(rows['Ravi Sales']!.converted, 1);
    });

    test('module views carry the web KPIs and tables', () {
      final m = _metrics('all');
      expect(m.view('all').kpis.map((k) => k.label), [
        'Lead Count',
        'Customer Count',
        'Company Count',
        'RFQ Count',
        'Contact Count',
        'Agent Count',
      ]);
      expect(m.view('all').kpis.first.value, '5');
      expect(m.view('all').table.columns, ['Sales Executive', 'Enquiries', 'Quotations', 'Converted']);
      expect(m.view('leads').table.title, 'Lead Breakdown by Executive');
      expect(m.view('leads').bar.title, 'Lead Pipeline Stages');
      expect(m.view('customers').kpis.map((k) => k.label), [
        'New Customers',
        'Total Customers',
        'From Leads',
        'Direct Customers',
        'Order Revenue',
      ]);
      expect(m.view('rfqs').kpis.map((k) => k.label), [
        'Total RFQs',
        'Pending RFQs',
        'Accepted RFQs',
        'Declined RFQs',
        'RFQ Value',
      ]);
      expect(m.view('companies').kpis.map((k) => k.label), [
        'Added in Period',
        'Total Companies',
        'Total Plants',
        'Company Sales',
        'Purchase Orders',
      ]);
      expect(m.view('contacts').kpis.map((k) => k.label), [
        'Total Contacts',
        'Lead Contacts',
        'Customer Contacts',
        'Company Contacts',
        'Staff & Additional',
      ]);
      expect(m.view('agents').kpis.map((k) => k.label), [
        'Total Agents',
        'Active Agents',
        'Inactive Agents',
        'Agent Leads',
        'Avg Commission',
      ]);
    });
  });

  group('Lead rules', () {
    test('existing leads cannot move back to New on the kanban', () {
      final existing = CrmLead(_leads[1]);
      final fresh = CrmLead(_leads[0]);
      expect(isKanbanMoveBlocked(existing, 'new'), isTrue);
      expect(isKanbanMoveBlocked(existing, 'existing'), isFalse);
      expect(isKanbanMoveBlocked(fresh, 'existing'), isFalse);
      expect(existingToNewBlocked, 'Existing leads cannot be moved back to New.');
    });

    test('row menu convert labels', () {
      expect(LeadPerms.convertBlockLabel(CrmLead(_leads[6])), 'Convert (Mark Active First)');
      expect(LeadPerms.convertBlockLabel(CrmLead(_leads[1])), 'Convert to Customer (Assign Staff First)');
      expect(LeadPerms.convertBlockLabel(CrmLead({..._leads[0], 'isConverted': true})), 'Already Converted');
      expect(LeadPerms.convertBlockLabel(CrmLead(_leads[0])), isNull);
    });

    test('card and kanban convert titles (S0)', () {
      expect(LeadPerms.cardConvertTitle(CrmLead({..._leads[0], 'isConverted': true})), 'Already converted');
      expect(
        LeadPerms.cardConvertTitle(CrmLead(_leads[6])),
        'Inactive lead — mark Active before converting',
      );
      expect(
        LeadPerms.cardConvertTitle(CrmLead(_leads[1])),
        'Staff assignment required to convert into Customer',
      );
      expect(LeadPerms.cardConvertTitle(CrmLead(_leads[0])), 'Convert into Customer');
    });
  });

  group('Leads list parity', () {
    CrmUserScope scopeOf(Json user, {bool superAdmin = false}) =>
        CrmUserScope(AppUser(user, SessionType.staff), isSuperAdmin: superAdmin);

    test('records are normalised like the web list', () {
      final a = leadListRecord({'_id': 'x1', 'source': 'whatsapp', 'city': 'Salem', 'leadType': 'New', 'repeatCount': '2'});
      expect(a['leadType'], 'existing');
      expect([a['district'], a['location'], a['city']], ['Salem', 'Salem', 'Salem']);
      expect(a['address'], 'WhatsApp (Address to be collected)');
      expect([a['state'], a['country'], a['status'], a['stage']], ['Tamil Nadu', 'India', 'New Lead', 'New Lead']);
      expect([a['id'], a['isConverted']], ['x1', false]);
      final b = leadListRecord({'_id': 'x2', 'leadType': 'Repeat', 'district': 'Erode', 'source': 'whatsapp'});
      expect([b['leadType'], b['address']], ['repeat', 'Erode, Tamil Nadu']);
      final c = leadListRecord({
        '_id': 'x3',
        'activityLogs': [
          {'action': 'IndiaMART enquiry'},
          {'action': 'IndiaMART repeat enquiry'},
        ],
      });
      expect([c['leadType'], c['source']], ['existing', 'website']);
    });

    test('visibility: assigned by id, name or email, Other Access and agent logins', () {
      final me = scopeOf({
        '_id': 'u9',
        'fullName': 'Priya Sales',
        'email': 'priya@rpc.com',
        'otherAccessUsers': [
          {'_id': 's2', 'fullName': 'Ravi Sales', 'email': 'ravi@rpc.com'},
          'raw-id-ignored',
        ],
      });
      expect(me.isAgentScoped, isFalse);
      expect(me.seesListLead({'assignedToUser': 'u9'}), isTrue);
      expect(me.seesListLead({'assignedTo': ' priya sales '}), isTrue);
      expect(me.seesListLead({'assignedTo': 'PRIYA@rpc.com'}), isTrue);
      expect(me.seesListLead({'assignedTo': 'Ravi Sales'}), isTrue);
      expect(me.seesListLead({'assignedToUser': 's2'}), isTrue);
      // `String(lead.assignedToUser)` of a populated ref never equals an id.
      expect(
        me.seesListLead({
          'assignedToUser': {'_id': 'u9'},
        }),
        isFalse,
      );
      expect(me.seesListLead({'assignedTo': 'Someone Else'}), isFalse);
      expect(me.seesListLead({'assignedToUser': 'raw-id-ignored'}), isFalse);

      final agent = scopeOf({
        '_id': 'ag-user',
        'fullName': 'Kumar Agent',
        'userType': 'agent',
        'agentId': {'_id': 'a1'},
        'assignedAgents': ['a2'],
      });
      expect(agent.isAgentScoped, isTrue);
      expect(
        agent.seesListLead({
          'agent': {'_id': 'a1'},
        }),
        isTrue,
      );
      expect(agent.seesListLead({'agent': 'a2'}), isTrue);
      expect(agent.seesListLead({'agentName': 'kumar agent'}), isTrue);
      expect(agent.seesListLead({'agent': 'a3'}), isFalse);

      final admin = scopeOf({'_id': 'sa', 'userType': 'agent'}, superAdmin: true);
      expect(admin.isAgentScoped, isFalse);
      expect(admin.seesListLead(const {}), isTrue);

      final customers = [
        {'leadId': ' LD-1 '},
        {'leadId': 'abc123'},
      ];
      expect(leadHasCustomer({'leadId': 'LD-1'}, customers), isTrue);
      expect(leadHasCustomer({'_id': 'abc123', 'leadId': 'LD-2'}, customers), isTrue);
      expect(leadHasCustomer({'leadId': 'LD-3'}, customers), isFalse);
    });

    test('search keys, filters and the date field follow the web', () {
      const opts = [LeadStaffOption(label: 'Priya Sales', value: 's1', userId: 's1', userName: 'Priya Sales')];
      final rec = leadListRecord({
        '_id': 'l1',
        'leadId': 'LD-77',
        'customerName': 'Kovai Traders',
        'mobile': '98765',
        'pincode': '641001',
        'district': 'Coimbatore',
        'source': 'IndiaMART',
        'agent': {'_id': 'a1', 'agentId': 'AG-01'},
        'leadType': 'New',
        'assignedTo': 'Priya Sales',
        'assignedAt': '2026-03-05T10:00:00',
        'createdAt': '2026-01-01T10:00:00',
      });
      bool hit(void Function(LeadListFilters f) set) {
        final f = LeadListFilters();
        set(f);
        return f.matches(rec, opts);
      }

      expect(hit((f) => f.query = 'kovai'), isTrue);
      expect(hit((f) => f.query = '641'), isTrue);
      expect(hit((f) => f.query = 'tamil'), isTrue);
      expect(hit((f) => f.query = 'priya'), isFalse, reason: 'assigned staff is not a search key');
      expect(hit((f) => f.sources = ['indiamart']), isTrue);
      expect(hit((f) => f.sources = ['agent:a1']), isTrue);
      expect(hit((f) => f.sources = ['agent']), isTrue);
      expect(hit((f) => f.sources = ['website']), isFalse);
      expect(hit((f) => f.types = ['New']), isTrue);
      expect(hit((f) => f.types = ['existing']), isFalse);
      expect(hit((f) => f.status = {'inactive'}), isFalse);
      expect(hit((f) => f.assignment = {'assigned'}), isTrue);
      expect(hit((f) => f.users = ['s1']), isTrue);
      expect(hit((f) => f.users = ['s2']), isFalse);
      // The date filter reads assignedAt before createdAt.
      expect(hit((f) => f.range = DateTimeRange(start: DateTime(2026, 3, 5), end: DateTime(2026, 3, 5))), isTrue);
      expect(hit((f) => f.range = DateTimeRange(start: DateTime(2026, 1, 1), end: DateTime(2026, 1, 1))), isFalse);
      expect(isLeadRecordAssigned({'assignedTo': 'Agent: AG-01'}), isFalse);
    });

    test('KPIs count the filtered leads and the matching converted customers', () {
      final rows = [
        leadListRecord({'_id': '1', 'assignedTo': 'A', 'isActive': false}),
        leadListRecord({'_id': '2'}),
        leadListRecord({'_id': '3', 'assignedTo': 'Agent: X'}),
      ];
      final f = LeadListFilters();
      final customers = [
        {'leadId': 'LD-1', 'source': 'website'},
        {'leadId': '', 'source': 'website'},
        {'source': 'website'},
      ];
      final s = LeadListStats.of(rows, customers, f, const []);
      expect([s.total, s.active, s.inactive, s.assigned, s.unassigned, s.converted], [3, 2, 1, 1, 2, 1]);
      expect(s.conversionRate, 25);
      f.sources = ['indiamart'];
      expect(LeadListStats.of(const [], customers, f, const []).converted, 0);
    });

    test('assigned-user options per login type', () {
      final users = [
        {'_id': 'b', 'fullName': 'Zed', 'designation': 'Sales & Purchase'},
        {'_id': 'a', 'fullName': 'Arun', 'designation': 'sales_and-purchase'},
        {'_id': 'c', 'fullName': 'Off', 'designation': 'Sales and Purchase', 'isActive': false},
        {'_id': 'd', 'fullName': 'Acc', 'designation': 'Accounts'},
      ];
      expect(leadStaffOptions(scopeOf({'_id': 'sa'}, superAdmin: true), users: users).map((o) => o.label), [
        'Arun',
        'Zed',
      ]);
      final me = scopeOf({
        '_id': 'u9',
        'fullName': 'Priya',
        'otherAccessUsers': [
          {'_id': 's2', 'fullName': 'Ravi'},
          {'_id': 'u9', 'fullName': 'Priya'},
        ],
      });
      expect(leadStaffOptions(me).map((o) => '${o.label}:${o.value}'), ['Priya:u9', 'Ravi:s2']);
      final agent = scopeOf({'_id': 'x', 'userType': 'agent', 'agentId': 'a1'});
      final rules = [
        AssignmentRule({
          'source': 'agent:a1',
          'assignedUsers': [
            {'_id': 's3', 'fullName': 'Mani'},
            {'_id': 's4', 'fullName': 'Bala', 'isActive': false},
          ],
        }),
        AssignmentRule({
          'source': 'agent:a9',
          'assignedUsers': [
            {'_id': 's5', 'fullName': 'Other'},
          ],
        }),
        AssignmentRule({
          'source': 'indiamart',
          'assignedUsers': [
            {'_id': 's6', 'fullName': 'Indi'},
          ],
        }),
      ];
      expect(leadStaffOptions(agent, rules: rules).map((o) => o.label), ['Mani']);
    });

    test('source options: channels then registered agents', () {
      final agents = [
        {'_id': 'a2', 'agentId': 'AG-02', 'agentName': 'Zara', 'status': 'active'},
        {'_id': 'a1', 'agentId': 'AG-01', 'agentName': 'Kumar', 'status': 'active'},
        {'_id': 'a3', 'agentId': 'AG-03', 'agentName': 'Gone', 'status': 'inactive'},
      ];
      final opts = leadSourceOptions(
        scope: scopeOf({'_id': 'u1'}),
        sources: const ['whatsapp', 'indiamart', 'referel', 'agent'],
        agents: agents,
      );
      expect(opts.map((o) => o.label), ['Whatsapp', 'Indiamart', 'Referral', '[AG-01]', '[AG-02]']);
      expect(opts.last.value, 'agent:a2');
      final agentLogin = scopeOf({'_id': 'x', 'userType': 'agent', 'agentId': 'a2'});
      expect(leadSourceOptions(scope: agentLogin, agents: agents).map((o) => o.value), ['agent:a2']);
    });

    test('CSV export and the convert body follow the web', () {
      final csv = leadsCsv([
        leadListRecord({
          'leadId': 'LD-1',
          'customerName': 'A',
          'source': 'agent',
          'agentName': 'Kumar',
          'assignedTo': 'Agent: Kumar',
          'city': 'Salem',
        }),
      ]).split('\n');
      expect(csv.first, startsWith('"Lead ID","Customer Name","Mobile"'));
      expect(csv[1], '"LD-1","A","","","Salem","","Kumar","Kumar","new","New Lead","",""');

      final body = listConvertBody(
        leadListRecord({
          '_id': 'l1',
          'leadId': 'LD-1',
          'customerName': 'A',
          'mobile': '+91 98765 43210',
          'source': 'whatsapp',
          'district': 'Erode',
          'agent': {'_id': 'a1', 'agentName': 'Kumar'},
          'assignedToUser': 's1',
        }),
      );
      expect(body['mobile'], '+91 98765 43210');
      expect(body['address'], 'Erode, Tamil Nadu');
      expect([body['agent'], body['agentName'], body['source'], body['leadId']], ['a1', 'Kumar', 'whatsapp', 'LD-1']);
      expect([body['state'], body['assignedToUser']], ['Tamil Nadu', 's1']);
      expect(body.containsKey('dob'), isFalse);
    });
  });

  testWidgets('CRM dashboard switches modules and filters Unassigned', (tester) async {
    await _pump(tester, const CrmDashboardScreen());

    expect(find.text('Module: All Modules'), findsOneWidget);
    for (final label in [
      'Lead Count',
      'Customer Count',
      'Company Count',
      'RFQ Count',
      'Contact Count',
      'Agent Count',
    ]) {
      expect(_label(label), findsWidgets, reason: label);
    }
    expect(find.text('Employee Conversion & Performance Review'), findsOneWidget);

    await tester.tap(find.text('Module: All Modules'));
    await _settle(tester);
    for (final label in [
      'All Modules',
      'Lead Management',
      'Customer Management',
      'Customer RFQ',
      'Company Management',
      'Contact Management',
      'Agent Management',
    ]) {
      expect(_sheetOption(label), findsOneWidget, reason: label);
    }
    await tester.tap(_sheetOption('Lead Management'));
    await _settle(tester);

    expect(find.text('Module: Lead Management'), findsOneWidget);
    for (final label in ['Total Leads', 'Current Leads', 'New Leads', 'Existing Leads', 'Converted Leads']) {
      expect(_label(label), findsWidgets, reason: label);
    }
    expect(find.text('Lead Pipeline Stages'), findsOneWidget);
    expect(find.text('Lead Breakdown by Executive'), findsOneWidget);

    final chips = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right);
    await tester.dragUntilVisible(find.text('All Employees'), chips.first, const Offset(-120, 0));
    await tester.ensureVisible(find.text('All Employees'));
    await _settle(tester);
    await tester.tap(find.text('All Employees'));
    await _settle(tester);
    expect(_sheetOption('Unassigned'), findsOneWidget);
    await tester.tap(_sheetOption('Unassigned'));
    await _settle(tester);
    expect(find.text('Unassigned'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead cards show email, follow-up, vendor and type; converted leads are hidden', (tester) async {
    await _pump(tester, const LeadsListScreen(initialQuery: {'view': 'card'}));

    expect(find.text('Quotation Builders'), findsOneWidget);
    expect(find.text('quote@example.com'), findsOneWidget);
    expect(find.text('2026-12-20'), findsOneWidget);
    expect(find.text('Kovai Cement Traders'), findsOneWidget);
    expect(find.text('new'), findsWidgets);
    expect(find.text('existing'), findsWidgets);
    // LD-1006 is already a customer (CUS-0003).
    expect(find.text('Already Customer Lead'), findsNothing);
    expect(find.text('LD-1006'), findsNothing);

    // Lead Type options come from GET /leads/enums.
    final filterBar = find.descendant(of: find.byType(FilterChipRow), matching: find.byType(Scrollable));
    await tester.dragUntilVisible(find.text('All Types'), filterBar, const Offset(-120, 0));
    await tester.tap(find.text('All Types'));
    await _settle(tester);
    for (final t in ['NEW', 'EXISTING', 'REPEAT']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead row menu shows the web convert labels', (tester) async {
    await _pump(tester, const LeadsListScreen(initialQuery: {'view': 'card'}));

    // Cards (yZe) carry Edit / Convert / Delete; Convert shows the S0 title.
    final card = find.ancestor(of: find.text('Unassigned Enquiry'), matching: find.byType(LeadCard));
    await tester.tap(find.descendant(of: card, matching: find.byType(PopupMenuButton<String>)));
    await _settle(tester);
    expect(find.text('Staff assignment required to convert into Customer'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead table row menu shows the web convert labels', (tester) async {
    await _pump(tester, const LeadsListScreen(initialQuery: {'view': 'table'}));

    final row = find.ancestor(of: find.text('Unassigned Enquiry'), matching: find.byType(Row)).first;
    final menuBtn = find.descendant(of: row, matching: find.byType(PopupMenuButton<String>));
    await tester.ensureVisible(menuBtn);
    await tester.tap(menuBtn);
    await _settle(tester);
    expect(find.text('Convert to Customer (Assign Staff First)'), findsOneWidget);
    expect(find.text('Delete Lead'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sales Ranking View Leads opens the table with the name searched', (tester) async {
    await _pump(tester, const LeadsListScreen(initialQuery: {'view': 'table', 'search': 'Builders'}));
    expect(find.widgetWithText(TextField, 'Builders'), findsOneWidget);
    expect(find.text('Quotation Builders'), findsOneWidget);
    expect(find.text('Unassigned Enquiry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Kanban explains that existing leads stay existing', (tester) async {
    await _pump(tester, const LeadsListScreen(initialQuery: {'view': 'kanban'}));
    // The web shows it as the Existing column's tooltip.
    expect(find.byTooltip('Existing leads cannot be moved back to New'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead History tabs offer Export', (tester) async {
    await _pump(tester, const LeadsHistoryScreen());
    expect(find.text('Lead History'), findsWidgets);
    expect(find.text('Export'), findsOneWidget);

    await tester.ensureVisible(find.text('Inactive Leads (1)'));
    await _settle(tester);
    await tester.tap(find.text('Inactive Leads (1)'));
    await _settle(tester);
    expect(find.text('Dormant Lead'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sales Ranking shows the leaderboard with Export', (tester) async {
    await _pump(tester, const SalesPerformanceScreen());
    expect(find.text('Sales Ranking'), findsWidgets);
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Priya Sales'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead activities use the reminder wording', (tester) async {
    await _pump(tester, const ActivitiesScreen(scope: 'lead'));
    for (final label in ['Overdue Reminders', 'Upcoming Reminders', 'Completed Activities', 'Total Tracked']) {
      expect(_label(label), findsWidgets, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead form shows the read-only Lead Status', (tester) async {
    await _pump(tester, const LeadFormScreen());
    expect(find.text('Lead Status'), findsWidgets);
    expect(find.text('Inactive if no activity within limit days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Lead detail parity', () {
    test('converted: flag or a customer carrying the lead code / id', () {
      final lead = {'_id': 'abc', 'leadId': 'LD-9'};
      expect(LeadDetailData.isConverted({...lead, 'isConverted': true}, const []), isTrue);
      expect(LeadDetailData.isConverted(lead, const [{'leadId': 'LD-9'}]), isTrue);
      expect(LeadDetailData.isConverted(lead, const [{'leadId': 'abc'}]), isTrue);
      expect(LeadDetailData.isConverted(lead, const [{'leadId': 'LD-1'}, {'name': 'x'}]), isFalse);
    });

    test('RFQs link by leadId only, case-insensitive', () {
      final lead = {'_id': 'AbC', 'leadId': 'LD-9'};
      final rfqs = [
        {'rfqNumber': 'R1', 'leadId': 'ld-9'},
        {'rfqNumber': 'R2', 'leadId': 'abc'},
        {'rfqNumber': 'R3', 'lead': {'_id': 'AbC'}},
        {'rfqNumber': 'R4', 'leadId': 'LD-1'},
      ];
      expect(LeadDetailData.linkedRfqs(lead, rfqs).map((r) => r['rfqNumber']), ['R1', 'R2']);
    });

    test('unassigned days, lead type and requirement fallbacks', () {
      final now = DateTime(2026, 12, 14, 12);
      final created = now.subtract(const Duration(days: 40, hours: 2)).toUtc().toIso8601String();
      expect(LeadDetailData.daysUnassigned({'createdAt': created}, now: now), 40);
      expect(LeadDetailData.daysUnassigned({'createdAt': created, 'assignedTo': 'Priya'}, now: now), isNull);

      expect(LeadDetailData.leadType({'leadType': 'New', 'repeatCount': 2}), 'existing');
      expect(LeadDetailData.leadType({'leadType': 'Company'}), 'company');
      expect(LeadDetailData.leadType(const {}), 'new');
      expect(LeadDetailData.capitalize('existing'), 'Existing');

      expect(LeadDetailData.requirement({'remarks': ' Need 40 bags '}), 'Need 40 bags');
      expect(
        LeadDetailData.requirement({
          'notes': [
            'first',
            {'content': 'second'},
          ],
        }),
        'first\n\nsecond',
      );
      expect(LeadDetailData.requirement(const {}), 'No specific notes recorded.');
    });

    test('address, follow-up and created date as the web formats them', () {
      expect(LeadDetailData.address({'source': 'whatsapp'}), LeadDetailData.whatsappPending);
      expect(LeadDetailData.address({'source': 'whatsapp', 'district': 'Salem'}), 'Salem, Tamil Nadu');
      expect(LeadDetailData.address({'street': '4 Main St', 'source': 'website'}), '4 Main St');
      expect(LeadDetailData.address({'source': 'website'}), '');

      expect(LeadDetailData.followUp(const {}), 'Not scheduled');
      expect(LeadDetailData.followUp({'followUpDateTime': '2026-12-20 10:30'}), '20 Dec 2026, 10:30 AM');
      expect(LeadDetailData.followUp({'followUpDate': '2026-12-20'}), '20 Dec 2026');
      expect(
        LeadDetailData.createdDate({'leadDate': '2026-12-02', 'createdAt': '2026-11-01T10:00:00'}),
        '02 Dec 2026, 10:00 AM',
      );
      expect(LeadDetailData.createdDate({'leadDate': '2026-12-02'}), '02 Dec 2026');
      expect(LeadDetailData.createdDate(const {}), '—');
      expect(LeadDetailData.reminderDue({'date': '2026-12-20 16:05'}), '20 Dec 2026, 04:05 PM');
      expect(LeadDetailData.reminderDue(const {}), 'Not set');

      expect(leadFormConfirmPasswordError('', ''), isNull);
      expect(leadFormConfirmPasswordError('secret1', ''), 'Please confirm the lead password');
      expect(leadFormConfirmPasswordError('secret1', 'other12'), 'Passwords do not match');
      expect(leadFormConfirmPasswordError('secret1', 'secret1'), isNull);
    });

    test('source shows the agent code or the upper-cased source', () {
      expect(LeadDetailData.source({'source': 'indiamart'}, const []), (agent: false, label: 'INDIAMART'));
      expect(LeadDetailData.source(const {}, const []), (agent: false, label: 'WEBSITE'));
      expect(
        LeadDetailData.source({
          'source': 'agent',
          'agent': {'_id': 'a1', 'agentId': 'AG-01', 'agentName': 'Kumar'},
        }, const []),
        (agent: true, label: 'AG-01'),
      );
      final byId = {'source': 'agent', 'agent': 'a2', 'agentName': 'Ravi'};
      expect(LeadDetailData.needsAgentLookup(byId), isTrue);
      expect(LeadDetailData.source(byId, const [
        {'_id': 'a2', 'agentId': 'AG-02', 'status': 'inactive'},
      ]), (agent: true, label: 'AG-02'));
      expect(LeadDetailData.source(byId, const []), (agent: true, label: 'Agent'));
    });

    test('tasks / notes: assignee or administrator only, with the web alerts', () {
      final lead = {'assignedTo': 'Priya Sales'};
      final priya = {'fullName': 'Someone', 'name': 'x', 'email': 'priya sales'};
      expect(LeadDetailData.canManage(const {}, priya, isSuperAdmin: true), isFalse);
      expect(LeadDetailData.canManage(lead, const {}, isSuperAdmin: true), isTrue);
      expect(LeadDetailData.canManage(lead, priya, isSuperAdmin: false), isTrue);
      expect(LeadDetailData.canManage(lead, {'fullName': 'Ravi'}, isSuperAdmin: false), isFalse);
      expect(LeadDetailData.canManage(lead, {'role': {'isSystem': true}}, isSuperAdmin: false), isTrue);
      expect(LeadDetailData.canManage(lead, {'designation': 'SuperAdmin'}, isSuperAdmin: false), isTrue);

      expect(
        LeadDetailData.manageAlert(const {}, canManage: false, what: 'notes'),
        'This lead is currently unassigned. Please assign a Sales and Purchase staff member to enable '
        'follow-ups, reminders, and notes.',
      );
      expect(
        LeadDetailData.manageAlert(lead, canManage: false, what: 'reminders'),
        'This lead is assigned to Priya Sales. Only Priya Sales or an administrator can manage reminders.',
      );
      expect(LeadDetailData.manageAlert(lead, canManage: true, what: 'notes'), isNull);

      final notes = LeadDetailData.notes({
        'assignedTo': 'Priya Sales',
        'notes': [
          'plain',
          {'_id': 'n1', 'content': 'typed', 'author': 'Ravi'},
        ],
      });
      expect(notes.map((n) => n.author), ['Priya Sales', 'Ravi']);
      expect(LeadDetailData.notes({'notes': 'a string'}), isEmpty);
    });

    test('convert needs staff unless referral or agent lead', () {
      expect(LeadDetailData.convertNeedsStaff({'source': 'website'}), isTrue);
      expect(LeadDetailData.convertNeedsStaff({'source': 'website', 'assignedTo': 'Priya'}), isFalse);
      expect(LeadDetailData.convertNeedsStaff({'source': 'referel'}), isFalse);
      expect(LeadDetailData.convertNeedsStaff({'source': 'indiamart', 'agent': 'a1'}), isFalse);
    });
  });

  group('Leads history/import parity', () {
    CrmUserScope staffScope(Json user) => CrmUserScope(AppUser(user, SessionType.staff), isSuperAdmin: false);

    test('Lead History gets the visible, unconverted leads only', () {
      final leads = [
        CrmLead({'_id': 'a', 'leadId': 'LD-1', 'assignedTo': 'Priya Sales', 'isActive': false}),
        CrmLead({'_id': 'b', 'leadId': 'LD-2', 'assignedTo': 'Ravi Sales', 'isActive': false}),
        CrmLead({'_id': 'c', 'leadId': 'LD-3', 'assignedTo': 'Priya Sales', 'isConverted': true}),
        CrmLead({'_id': 'd', 'leadId': 'LD-4', 'assignedTo': 'Priya Sales'}),
      ];
      final customers = <Json>[
        {'_id': 'cu', 'leadId': 'LD-4'},
      ];
      final priya = staffScope({'_id': 'u1', 'fullName': 'Priya Sales'});
      expect(leadHistoryLeads(leads, customers, priya).map((l) => l.id), ['a']);
      // Other Access to Ravi shows Ravi's lead too.
      final shared = staffScope({
        '_id': 'u1',
        'fullName': 'Priya Sales',
        'otherAccessUsers': [
          {'_id': 'u2', 'fullName': 'Ravi Sales'},
        ],
      });
      expect(leadHistoryLeads(leads, customers, shared).map((l) => l.id), ['a', 'b']);
      final admin = CrmUserScope(AppUser({'_id': 'x'}, SessionType.staff), isSuperAdmin: true);
      expect(leadHistoryLeads(leads, customers, admin).map((l) => l.id), ['a', 'b']);
    });

    test('inactive rows follow cZe (reason, auto flag, no email search)', () {
      final rows = LeadHistoryRow.inactive([
        CrmLead({'_id': 'a', 'isActive': false, 'email': 'x@y.com', 'source': 'IndiaMART', 'updatedAt': _day(2)}),
        CrmLead({
          '_id': 'b',
          'customerName': 'Kumar',
          'isActive': false,
          'assignedTo': 'Priya Sales',
          'activityLogs': [
            {'action': 'Automated Inactivation', 'description': 'No activity for 30 days', 'timestamp': _day(1)},
          ],
        }),
        CrmLead({'_id': 'c', 'isActive': true}),
      ]);
      expect(rows.map((r) => r.name), ['—', 'Kumar']);
      expect(rows.first.reason, 'Unassigned beyond the inactivity period');
      expect(rows.first.source, 'indiamart');
      expect(rows.last.reason, 'No activity for 30 days');
      expect(rows.last.automated, isTrue);
      expect(filterLeadHistoryRows(rows, query: 'x@y.com'), isEmpty);
      expect(filterLeadHistoryRows(rows, staff: {'Unassigned'}).map((r) => r.id), ['a']);
      // Newest first.
      expect(filterLeadHistoryRows(rows).map((r) => r.id), ['b', 'a']);
    });

    test('converted rows use the latest conversion log', () {
      final rows = LeadHistoryRow.converted(_customers);
      expect(rows.map((r) => r.customerId), ['CUS-0001', 'CUS-0002', 'CUS-0003']);
      expect(rows.first.convertedBy, 'Priya Sales');
      expect(rows[2].convertedBy, '—');
      expect(leadHistorySourceLabel('referel'), 'Referral');
      expect(leadHistorySourceLabel(''), 'Website');
    });

    test('import table keeps sheet row numbers, stops at NOTES and flags duplicates', () {
      final parsed = parseLeadImportTable([
        [null, ''],
        ['Customer Name *', 'Mobile Number *', 'Lead Date (DD-MM-YYYY)', 'Email'],
        ['Asha', '98765 43211', DateTime(2026, 11, 14), DateTime(2026, 1, 1)],
        ['', '', '', ''],
        ['Babu', '9876543211', '31-02-2026', ''],
        ['Karthik Raja', '9876543210', '', ''],
        ['NOTES — READ BEFORE UPLOADING', '', '', ''],
        ['Ignored', '9876543299', '', ''],
      ]);
      expect(parsed.error, isNull);
      expect(parsed.rows.map((r) => r.rowNumber), [3, 5, 6]);
      expect(parsed.rows.first.data['mobile'], '9876543211');
      expect(parsed.rows.first.data['leadDate'], '2026-11-14');
      expect(parsed.rows.first.data['email'], '');
      expect(parsed.rows[1].errors, ['Lead Date must be DD-MM-YYYY']);
      expect(parsed.rows[2].errors.first, 'Sample row — delete it before uploading');
      final dup = parseLeadImportTable([
        ['Name', 'Mobile'],
        ['A', '9876543211'],
        ['B', '9876543211'],
      ]);
      expect(dup.rows.last.errors, ['Duplicate mobile in file (same as row 2)']);
      expect(parseLeadImportTable([
        ['Name', 'Email'],
        ['A', 'a@b.com'],
      ]).error, startsWith('Required column(s) missing: "Mobile Number"'));
      expect(parseLeadImportTable(const []).error, 'The file appears to be empty.');
    });

    test('import rows resolve agents and staff like the web', () {
      final row = <String, String>{
        'customerName': 'A',
        'mobile': '9876543211',
        'source': 'AG-01',
        'assignedTo': 'PRIYA',
      };
      final errors = validateLeadImportRow(
        row,
        staffLookup: {'priya': 'Priya Sales'},
        agentLookup: {'ag-01': 'Agent One'},
      );
      expect(errors, isEmpty);
      expect(row['agentName'], 'Agent One');
      expect(row['assignedTo'], 'Priya Sales');
      expect(row['source'], 'AG-01');
      final referral = <String, String>{'customerName': 'A', 'mobile': '9876543211', 'source': 'referral'};
      validateLeadImportRow(referral);
      expect(referral['source'], 'referel');
    });

    test('converted lead journey splits lead / converted / customer phases', () {
      final j = ConvertedLeadJourney.of({
        '_id': 'c1',
        'leadId': 'LD-9',
        'customerId': 'CUS-9',
        'createdAt': _day(5),
        'activityLogs': [
          {'action': 'Note added', 'performedBy': 'Priya', 'timestamp': _day(10)},
          {'action': 'Converted from Lead', 'performedBy': 'Ravi', 'timestamp': _day(5)},
          {'action': 'Order placed', 'timestamp': _day(1)},
        ],
        'followups': [
          {'type': 'Phone Call', 'date': '2026-01-02 10:00', 'createdAt': _day(9)},
          {'type': 'Email', 'date': '2026-03-02 10:00', 'createdAt': _day(8)},
          {'type': 'Meeting', 'createdAt': _day(1)},
        ],
      }, [
        {'leadId': 'LD-9', 'rfqNumber': 'RFQ-1', 'createdAt': _day(7)},
      ]);
      expect(j.convLog?['performedBy'], 'Ravi');
      expect(j.journey.map((i) => i.phase).toSet(), {'lead', 'converted', 'customer'});
      expect(j.journey.first.kind, 'created');
      expect(j.journey.first.detail, 'Lead "LD-9" created.');
      expect(j.journey.any((i) => i.title == 'Lead RFQ Created'), isTrue);
      expect(j.afterCount, 2);
      expect(j.followups.map((f) => f['type']), ['Email', 'Phone Call']);
      expect(j.leadCreatedAt, isNotNull);
    });

    test('sales ranking export, deleted search and CSV quoting', () {
      expect(salesRankingExportRows([
        {'rank': 2, 'conversionRate': 12.5},
      ]).single, [2, '', 'Unnamed User', '', 0, 0, 0, 12.5, 0, 'Unrated']);
      final rec = DeletedRecord({
        '_id': 'd1',
        'label': 'Kumar',
        'status': 'Qualified',
        'deletedBy': {'formatted': 'Priya (Sales)'},
      });
      expect(deletedLeadMatches(rec, 'qualif'), isTrue);
      expect(deletedLeadMatches(rec, 'priya (sales)'), isTrue);
      expect(deletedLeadMatches(rec, 'ravi'), isFalse);
      expect(leadHistoryCsv(['A'], [
        ['say "hi"'],
      ]), '"A"\n"say ""hi"""');
    });
  });
}
