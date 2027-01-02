import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/data/models/staff_models.dart';
import 'package:rpc_builders_supply/data/repositories/staff_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/activities_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_core_widgets.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_dashboard_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_form_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/lead_rules_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/leads_history_screens.dart';
import 'package:rpc_builders_supply/features/staff/crm/leads_import_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/leads_screens.dart';
import 'package:rpc_builders_supply/features/staff/widgets/chart_kit.dart'
    show CartesianChart, ChartTipCard, InteractiveDonut;
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/notification_center.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';

final _now = DateTime.now();
String _iso(Duration ago) => _now.subtract(ago).toUtc().toIso8601String();

/// Leads shaped like GET /leads.
final _leads = <Json>[
  {
    '_id': 'l1',
    'leadId': 'LD-0001',
    'customerName': 'Sathish Constructions',
    'mobile': '9876543210',
    'email': 'sathish@example.com',
    'district': 'Coimbatore',
    'address': '12, Avinashi Road',
    'source': 'website',
    'leadType': 'New',
    'priority': 'High',
    'status': 'Qualified',
    'assignedTo': 'Priya Sales',
    'assignedToUser': 's1',
    'isActive': true,
    'createdAt': _iso(const Duration(hours: 3)),
    'reminders': [
      {
        '_id': 'r1',
        'title': 'Follow-up Call',
        'priority': 'High',
        'status': 'Pending',
        'dueDateTime': _iso(const Duration(hours: -5)),
      },
    ],
  },
  {
    '_id': 'l2',
    'leadId': 'LD-0002',
    'customerName':
        'A very long customer name that should be truncated gracefully on small screens',
    'mobile': '9123456780',
    'district': 'Chennai',
    'address': 'WhatsApp (Address to be collected)',
    'source': 'whatsapp',
    'leadType': 'existing',
    'priority': 'Medium',
    'status': 'New Lead',
    'isActive': false,
    'isRepeatLead': true,
    'repeatCount': 3,
    'inactivatedReason': 'Automatically inactivated after 30 days unassigned',
    'createdAt': _iso(const Duration(days: 40)),
  },
  {
    '_id': 'l3',
    'leadId': 'LD-0003',
    'customerName': 'Agent Referred Builder',
    'mobile': '9988776655',
    'district': 'Madurai',
    'address': 'Main Road',
    'source': 'agent',
    'agent': {'_id': 'a1', 'agentId': 'AG-01', 'agentName': 'Kumar Agent'},
    'agentName': 'Kumar Agent',
    'convertToCustomer': 'yes',
    'status': 'Won',
    'assignedTo': 'Priya Sales',
    'isActive': true,
    'createdAt': _iso(const Duration(days: 2)),
  },
];

final _customers = <Json>[
  {
    '_id': 'c1',
    'customerId': 'CUS-0001',
    'leadId': 'LD-0000',
    'name': 'Converted Customer',
    'mobile': '9000000001',
    'source': 'indiamart',
    'assignedTo': 'Priya Sales',
    'createdAt': _iso(const Duration(days: 1)),
    'activityLogs': [
      {
        'action': 'Lead Created',
        'performedBy': 'System',
        'timestamp': _iso(const Duration(days: 6)),
      },
      {
        'action': 'Converted from Lead',
        'description': 'Lead "LD-0000" converted to customer',
        'performedBy': 'Priya Sales',
        'timestamp': _iso(const Duration(days: 1)),
      },
    ],
  },
];

class _FakeCrmRepository extends CrmCoreRepository {
  _FakeCrmRepository() : super(ApiClient());

  @override
  Future<List<CrmLead>> leads() async => _leads.map(CrmLead.new).toList();

  @override
  Future<CrmLead> lead(String id) async =>
      CrmLead(_leads.firstWhere((l) => l['_id'] == id));

  @override
  Future<String> nextLeadId() async => 'LD-0004';

  @override
  Future<Json> leadEnums() async => const {};

  Json? savedCrmSettings;

  @override
  Future<Json> crmSettings() async => {
    'leadActivityInactivityDays': 30,
    'lastOrderInactivityDays': 90,
    'autoInactivationEnabled': true,
  };

  @override
  Future<Json> updateCrmSettings(Json body) async {
    savedCrmSettings = body;
    return body;
  }

  @override
  Future<void> updateLeadType(String id, String leadType) async {}

  @override
  Future<List<Json>> vendors({String? pincode}) async => [
    {
      '_id': 'v1',
      'companyName': 'Kovai Cement Traders',
      'district': 'Coimbatore',
      'status': 'active',
    },
  ];

  @override
  Future<List<Json>> rfqs() async => const [];

  @override
  Future<List<Json>> customers() async => _customers;

  @override
  Future<List<Json>> orders() async => [
    {
      '_id': 'o1',
      'leadId': 'LD-0003',
      'totalAmount': 125000,
      'createdAt': _iso(const Duration(hours: 1)),
    },
  ];

  @override
  Future<List<StaffOption>> staffOptions() async => [
    StaffOption({
      '_id': 's1',
      'fullName': 'Priya Sales',
      'email': 'priya@rpc.com',
      'designation': 'Sales and Purchase',
    }),
    StaffOption({
      '_id': 's2',
      'fullName': 'Ravi Sales',
      'email': 'ravi@rpc.com',
      'designation': 'Sales and Purchase',
    }),
  ];

  @override
  Future<List<CrmAgent>> agents() async => [
    CrmAgent({
      '_id': 'a1',
      'agentId': 'AG-01',
      'agentName': 'Kumar Agent',
      'status': 'active',
    }),
  ];

  /// GET /users — the Add Lead "Assigned Staff" source.
  @override
  Future<List<Json>> users() async => [
    {
      '_id': 's1',
      'fullName': 'Priya Sales',
      'email': 'priya@rpc.com',
      'designation': 'Sales and Purchase',
    },
    {
      '_id': 's2',
      'fullName': 'Ravi Sales',
      'email': 'ravi@rpc.com',
      'designation': 'Sales and Purchase',
    },
  ];

  @override
  Future<List<Json>> companyOptions() async => [
    {'_id': 'c1', 'name': 'Kovai Builders', 'companyId': 'COM-001'},
  ];

  @override
  Future<List<Json>> productDocuments() async => [
    {'_id': 'p1', 'productName': 'OPC Cement', 'productType': 'primary'},
  ];

  @override
  Future<ActivitiesResult> activities({
    String? scope,
    bool withCompanies = true,
  }) async => ActivitiesResult([
    CrmActivity({
      '_id': 'r1',
      'activityType': 'reminder',
      'title': 'Follow-up Call',
      'taskValidator': 'Follow-up Call',
      'priority': 'High',
      'status': 'Pending',
      'dueDateTime': _iso(const Duration(hours: 2)),
      'lead': {
        '_id': 'l1',
        'leadId': 'LD-0001',
        'customerName': 'Sathish Constructions',
        'assignedTo': 'Priya Sales',
      },
    }),
    CrmActivity({
      '_id': 'f1',
      'activityType': 'followup',
      'type': 'Phone Call',
      'notes': 'Discussed cement prices',
      'status': 'Completed',
      'date': '2026-12-01 10:30',
      'lead': {
        '_id': 'l1',
        'leadId': 'LD-0001',
        'customerName': 'Sathish Constructions',
      },
    }),
  ]);

  @override
  Future<void> updateTask(
    String targetType,
    String parentId,
    String taskId,
    Json body, {
    bool followup = false,
  }) async {}

  @override
  Future<List<Json>> ruleUsers() async => [
    {
      '_id': 's1',
      'fullName': 'Priya Sales',
      'email': 'priya@rpc.com',
      'designation': 'Sales and Purchase',
    },
    {
      '_id': 's2',
      'fullName': 'Ravi Sales',
      'email': 'ravi@rpc.com',
      'designation': 'Sales and Purchase',
    },
  ];

  @override
  Future<List<CrmAgent>> ruleAgents() async => agents();

  @override
  Future<List<AssignmentRule>> assignmentRules() async => [
    AssignmentRule({
      '_id': 'rule1',
      'source': 'indiamart',
      'district': 'Coimbatore',
      'leadType': 'new',
      'assignedUsers': [
        {'_id': 's1', 'fullName': 'Priya Sales'},
        {'_id': 's2', 'fullName': 'Ravi Sales'},
      ],
      'roundRobinIndex': 1,
      'updatedAt': _iso(const Duration(days: 3)),
    }),
  ];

  @override
  Future<AllocationStats> allocationStats({
    String? date,
    List<String> sources = const [],
    List<String> userIds = const [],
  }) async => AllocationStats({
    'summary': {
      'totalAllocated': 5,
      'indiamartCount': 3,
      'websiteCount': 1,
      'manualCount': 1,
      'yesterdayCount': 4,
    },
    'users': [
      {
        'userId': 's1',
        'userName': 'Priya Sales',
        'total': 3,
        'indiamart': 2,
        'website': 1,
        'manual': 0,
      },
    ],
  });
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
  tester.view.physicalSize = const Size(1080, 3600);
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
        ChangeNotifierProvider(
          create: (_) => NotificationCenter(auth, staffRepo),
        ),
      ],
      child: MaterialApp(theme: AppTheme.panel(dark: false), home: screen),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('Lead Management list shows web KPIs, filters and lead cards', (
    tester,
  ) async {
    await _pump(tester, const LeadsListScreen());

    expect(find.text('Lead Management'), findsWidgets);
    for (final label in [
      'TOTAL LEADS',
      'LEAD SOURCES',
      'CONVERTED TO CUSTOMER',
      'All Sources',
      'All Types',
    ]) {
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Text && (w.data ?? '').toUpperCase() == label.toUpperCase(),
        ),
        findsWidgets,
        reason: label,
      );
    }
    expect(find.text('LD-0001'), findsOneWidget);
    expect(find.text('Sathish Constructions'), findsOneWidget);
    expect(find.text('🔄 Repeated (3)'), findsOneWidget);
    expect(find.text('Address to be collected'), findsOneWidget);
    expect(find.text('3 leads'), findsOneWidget);
    // Web main tabs: Leads, Sales Ranking, Lead History.
    expect(find.text('Leads'), findsWidgets);
    expect(find.text('Sales Ranking'), findsOneWidget);
    expect(find.text('Lead History'), findsOneWidget);
    // ViewSwitcher views and header actions of Leads.jsx (super admin).
    for (final label in ['Table', 'Card', 'Kanban', 'Calendar']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    for (final label in [
      'Deleted History',
      'Conversion Setup',
      'Inactivity: 30d',
      'Import',
      'Export',
      'Add Lead',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The filter bar scrolls sideways; its chips are built lazily.
    final filterBar = find.descendant(
      of: find.byType(FilterChipRow),
      matching: find.byType(Scrollable),
    );
    for (final label in [
      'All Status',
      'All Staff Assignment',
      'All Assigned Users',
      'Reset',
    ]) {
      await tester.dragUntilVisible(
        find.text(label),
        filterBar,
        const Offset(-120, 0),
      );
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('From Date – To Date'), findsOneWidget);
    expect(find.text('Clear'), findsNothing);

    // Open Lead Conversion Setup sheet and verify both sections + Make More Time fields.
    await tester.tap(find.text('Conversion Setup'));
    await tester.pumpAndSettle();
    expect(find.text('Lead Conversion Setup'), findsOneWidget);
    expect(find.text('Lead-to-Customer Conversion Target'), findsOneWidget);
    expect(find.text('“Make More Time” Max Limit (For Manager Extension)'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('12:00 AM'), findsNWidgets(2));
    await tester.tap(find.text('Save Setup'));
    await tester.pumpAndSettle();
    final fakeRepo = CrmCoreRepository.of(tester.element(find.byType(LeadsListScreen))) as _FakeCrmRepository;
    expect(fakeRepo.savedCrmSettings, {
      'leadConversionDays': 5,
      'leadConversionTime': '00:00',
      'longFollowUpConversionDays': 5,
      'longFollowUpConversionTime': '00:00',
      'makeMoreTimeMaxDays': 2,
      'makeMoreTimeMaxTime': '00:00',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead Management table view renders the web columns', (
    tester,
  ) async {
    await _pump(tester, const LeadsListScreen(initialQuery: {'view': 'table'}));
    expect(find.text('Lead ID'), findsOneWidget);
    expect(find.text('CUSTOMER'), findsOneWidget);
    expect(find.text('LOCATION / ADDRESS'), findsOneWidget);
    expect(find.text('SOURCE'), findsOneWidget);
    expect(find.text('STAGE'), findsOneWidget);
    expect(find.text('STATUS'), findsOneWidget);
    expect(find.text('LD-0001'), findsOneWidget);
    expect(find.text('Address to be collected'), findsOneWidget);
    expect(find.text('Delivery District / Address'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead Management kanban view groups leads by type', (
    tester,
  ) async {
    await _pump(
      tester,
      const LeadsListScreen(initialQuery: {'view': 'kanban'}),
    );
    expect(find.text('Sathish Constructions'), findsOneWidget);
    expect(find.textContaining('Existing'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead Management calendar view shows the month and legend', (
    tester,
  ) async {
    await _pump(
      tester,
      const LeadsListScreen(initialQuery: {'view': 'calendar'}),
    );
    expect(find.text('🎉 Birthday (DOB)'), findsOneWidget);
    expect(find.text('Month'), findsOneWidget);
    expect(find.text('Year'), findsOneWidget);
    // The web calendar (H1) has no Today button.
    expect(find.text('Today'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead import screen shows the template and file steps', (
    tester,
  ) async {
    await _pump(tester, const LeadsImportScreen());
    expect(find.text('Import Leads'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CRM & Sales dashboard renders KPIs and pipeline', (
    tester,
  ) async {
    await _pump(tester, const CrmDashboardScreen());

    expect(find.text('CRM & Sales Dashboard'), findsWidgets);
    for (final label in [
      'Lead Count',
      'Customer Count',
      'Company Count',
      'RFQ Count',
      'Contact Count',
      'Agent Count',
    ]) {
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Text && (w.data ?? '').toUpperCase() == label.toUpperCase(),
        ),
        findsWidgets,
        reason: label,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Activities list shows tasks and logs', (tester) async {
    await _pump(tester, const ActivitiesScreen());

    expect(find.text('Activities & Tasks'), findsWidgets);
    expect(find.text('Follow-up Call'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Activities toggle asks for confirmation before marking completed',
    (tester) async {
      await _pump(tester, const ActivitiesScreen());

      final toggle = find.byTooltip('Mark as Completed').first;
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Mark as completed?'), findsOneWidget);
      expect(find.text('Complete'), findsOneWidget);
      expect(find.textContaining('marked as completed'), findsNothing);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Mark as completed?'), findsNothing);
      expect(find.textContaining('marked as completed'), findsNothing);

      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('marked as completed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Lead assignment rules list a rule card', (tester) async {
    await _pump(tester, const LeadRulesScreen());

    expect(find.text('Assignment Rules'), findsWidgets);
    expect(find.text('User Lead Allocation'), findsOneWidget);
    // The live web page has no IndiaMART / WhatsApp / Integrations tab.
    expect(find.text('Integrations'), findsNothing);
    expect(find.text('Coimbatore'), findsWidgets);
    expect(find.text('Round-Robin (2)'), findsOneWidget);
    expect(find.text('1 rule'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('User Lead Allocation tab shows the web KPIs and user rows', (
    tester,
  ) async {
    await _pump(tester, const LeadRulesScreen(initialTab: 1));

    for (final label in [
      'Total Allocated',
      'Manual Leads',
      'Yesterday Assigned',
    ]) {
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Text && (w.data ?? '').toUpperCase() == label.toUpperCase(),
        ),
        findsOneWidget,
        reason: label,
      );
    }
    expect(
      find.text('For ${DateFormat('dd MMM yyyy').format(DateTime.now())}'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.textContaining('Source Breakdown ('),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.scrollUntilVisible(
      find.text('1 user'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Indiamart 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Leads history lists converted and inactive leads', (
    tester,
  ) async {
    await _pump(tester, const LeadsHistoryScreen());

    expect(find.text('Converted to Customer (1)'), findsOneWidget);
    expect(find.text('Inactive Leads (1)'), findsOneWidget);
    expect(find.text('Converted Customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Lead detail renders the web overview cells and tabs', (
    tester,
  ) async {
    await _pump(tester, const LeadDetailScreen(leadId: 'l1'));

    expect(find.text('Sathish Constructions'), findsWidgets);
    // Live web UZe: no stage pipeline or follow-ups tab.
    expect(find.text('Qualified'), findsNothing);
    expect(find.text('Stage Pipeline'), findsNothing);
    expect(find.textContaining('Follow-ups'), findsNothing);
    for (final label in [
      'Lead Created Date',
      'Customer / Company Name',
      'Lead Source',
      'Assigned Staff',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('WEBSITE'), findsOneWidget);
    expect(find.text('Tasks (1)'), findsOneWidget);
    expect(find.text('Activity Logs'), findsOneWidget);
    expect(find.text('Convert into Customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add Lead form shows the web fields and validates on submit', (
    tester,
  ) async {
    await _pump(tester, const LeadFormScreen());

    expect(find.text('Add Lead'), findsWidgets);
    expect(find.text('LD-0004'), findsOneWidget);
    // Live web AddLead.jsx fields (no Live Marketing block for a website lead).
    for (final label in [
      'Company Name',
      'Customer Category *',
      'Customer Type *',
      'Product Category Type',
      'Product Category',
      'Product Subcategory',
      'Products',
      'Lead Stage *',
      'Assigned Staff *',
      'Add Contact',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Enter company name'), findsOneWidget);
    expect(
      find.textContaining('Additional Contacts', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Customer / Company Name'), findsNothing);
    expect(find.text('Construction Stage *'), findsNothing);
    expect(find.text('Select category first'), findsOneWidget);
    expect(find.text('Select product category type first'), findsWidgets);
    await tester.tap(find.text('Save Lead'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Please enter mobile number'), findsOneWidget);
    expect(find.text('Please enter customer name'), findsOneWidget);
    expect(find.text('Please select the follow-up date'), findsOneWidget);
    expect(find.text('Pincode is required'), findsOneWidget);
    expect(find.text('District is required'), findsOneWidget);
    expect(find.text('Address is required'), findsOneWidget);
    expect(find.text('Please select customer category'), findsOneWidget);
    expect(find.text('Please select customer type'), findsOneWidget);
    expect(find.text('Please select assigned staff'), findsOneWidget);
    // Company Name is required only for the Company category.
    expect(find.text('Please select a company name'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Add Lead: Live Marketing shows stage, rating and site photo; Company needs a company',
    (tester) async {
      await _pump(tester, const LeadFormScreen());
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // The field around a label (the floating label itself takes no taps).
      Finder field(String label) => find
          .ancestor(of: find.text(label), matching: find.byType(InputDecorator))
          .first;

      await tester.tap(field('Lead Source *'));
      await settle();
      await tester.tap(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Live Marketing'),
        ),
      );
      await settle();
      expect(find.text('Construction Stage *'), findsOneWidget);
      expect(find.text('Rating'), findsOneWidget);
      expect(find.text('Site Photo *'), findsOneWidget);

      await tester.ensureVisible(field('Customer Category *'));
      await tester.tap(field('Customer Category *'));
      await settle();
      await tester.tap(find.text('Company').last);
      await settle();
      expect(find.text('Company Name *'), findsOneWidget);

      await tester.tap(find.text('Save Lead'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Please select construction stage'), findsOneWidget);
      expect(
        find.text('Site photo is required for Live Marketing'),
        findsOneWidget,
      );
      expect(find.text('Please select a company name'), findsOneWidget);

      // Company Name lists "Name (companyId)".
      await tester.ensureVisible(field('Company Name *'));
      await tester.tap(field('Company Name *'));
      await settle();
      await tester.tap(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Kovai Builders (COM-001)'),
        ),
      );
      await settle();
      expect(find.text('Kovai Builders (COM-001)'), findsOneWidget);
      expect(find.text('Please select a company name'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Edit Lead form pre-fills the lead', (tester) async {
    await _pump(tester, const LeadFormScreen(leadId: 'l1'));

    expect(find.text('Edit Lead (LD-0001)'), findsOneWidget);
    expect(find.text('9876543210'), findsOneWidget);
    expect(find.text('Update Lead'), findsOneWidget);
    // Super admin editing: the Sales & Purchase assignee and the web's fixed state value.
    expect(find.text('Priya Sales'), findsOneWidget);
    expect(find.text('TamilNadu'), findsOneWidget);
    expect(find.text('Lead Password (Optional)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Widget chartHost(Widget child) => MaterialApp(
    theme: AppTheme.panel(dark: false),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );

  testWidgets(
    'CRM bar rows open the web bar tooltip (category over "N Count") on tap',
    (tester) async {
      await tester.pumpWidget(
        chartHost(
          const BarRows(
            data: [
              BarDatum('Qualified', 4, Colors.blue),
              BarDatum('Negotiation', 2, Colors.orange),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      // The value stays written on every row.
      expect(find.text('4'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.textContaining('Count', findRichText: true), findsNothing);

      await tester.tap(find.text('Negotiation'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.textContaining('Negotiation', findRichText: true),
        findsWidgets,
      );
      expect(find.textContaining('2  Count', findRichText: true), findsWidgets);
      expect(find.textContaining('4  Count', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CRM donut legend shows each count and share; a tapped slice shows in the middle',
    (tester) async {
      await tester.pumpWidget(
        chartHost(
          const DonutChart(
            data: [
              BarDatum('Website', 3, Colors.blue),
              BarDatum('Indiamart', 1, Colors.orange),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('3'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('75.0%'), findsNothing);

      final c = tester.getCenter(find.byType(InteractiveDonut));
      // 3 o'clock on the ring is inside "Website" (the first 75%).
      await tester.tapAt(c + const Offset(55, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('75.0%'), findsOneWidget);
      expect(find.text('Website'), findsNWidgets(2));
      expect(find.text('3'), findsNWidgets(2));

      // Tapping a legend row picks its slice.
      await tester.tap(find.text('Indiamart'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('25.0%'), findsOneWidget);
      expect(find.text('75.0%'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Leads Allocated Per User is a column chart with a full-name tooltip',
    (tester) async {
      await _pump(tester, const LeadRulesScreen(initialTab: 1));
      final chart = find.byType(CartesianChart);
      await tester.scrollUntilVisible(
        chart,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ChartTipCard), findsNothing);

      await tester.tapAt(tester.getRect(chart).center);
      await tester.pump();
      final tip = find.byType(ChartTipCard);
      expect(tip, findsOneWidget);
      expect(
        find.descendant(of: tip, matching: find.text('Priya Sales')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tip, matching: find.text('3')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tip, matching: find.text('Allocated Leads')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Lead Management date range filter opens a compact dialog', (
    tester,
  ) async {
    await _pump(tester, const LeadsListScreen());
    final chip = find.text('From Date – To Date');
    final leadId = find.text('Lead ID');
    expect(tester.getCenter(chip).dx, greaterThan(tester.getCenter(leadId).dx));
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(DateRangePickerDialog), findsNothing);
    expect(find.text('Last 7 Days'), findsOneWidget);
    expect(find.text('From Date'), findsOneWidget);
    expect(find.text('To Date'), findsOneWidget);

    await tester.tap(find.text('Today'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('From Date – To Date'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
