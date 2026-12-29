import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_models.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_repository.dart';
import 'package:rpc_builders_supply/features/staff/crm/crm_records_routes.dart';
import 'package:rpc_builders_supply/features/staff/crm/rfq_detail_screen.dart';
import 'package:rpc_builders_supply/features/staff/crm/rfq_web_logic.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

class _StubApi extends ApiClient {
  _StubApi({required this.rfqJson, this.onPost, this.onPatch});

  final Json rfqJson;
  final Future<dynamic> Function(String path, Object? body)? onPost;
  final Future<dynamic> Function(String path, Object? body)? onPatch;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path.startsWith('/rfqs/')) return {'data': rfqJson};
    if (path == '/customers') return {'data': const <Json>[]};
    return {'data': const <Json>[]};
  }

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, dynamic>? headers}) =>
      onPost != null ? onPost!(path, body) : Future.value({});

  @override
  Future<dynamic> patch(String path, {Object? body}) =>
      onPatch != null ? onPatch!(path, body) : Future.value({});
}

class _FakeSessionStore extends SessionStore {
  @override
  Future<String?> readToken() async => null;

  @override
  Future<String?> readUser() async => null;

  @override
  Future<void> save({required String token, required String user}) async {}

  @override
  Future<void> saveUser(String user) async {}

  @override
  Future<void> clear() async {}
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('rfqFormatRupeesInput & rfqParseRupees match Web InputNumber formatting', () {
    expect(rfqFormatRupeesInput(10000), '₹ 10,000');
    expect(rfqFormatRupeesInput(125000), '₹ 1,25,000');
    expect(rfqParseRupees('₹ 10,000'), 10000);
    expect(rfqParseRupees('15,500'), 15500);
  });

  test('rfqCompanySplits groups by accountCompany and scales to RFQ total', () {
    final splits = rfqCompanySplits({
      'totalAmount': 3000,
      'items': [
        {
          'accountCompanyId': 'ac1',
          'accountCompanyName': 'Alpha Infra',
          'quantity': 1,
          'price': 1000,
          'gstPercent': 0,
        },
        {
          'accountCompanyId': 'ac2',
          'accountCompanyName': 'Beta Traders',
          'quantity': 2,
          'price': 1000,
          'gstPercent': 0,
        },
      ],
    });
    expect(splits.length, 2);
    expect((splits[0].accountCompanyName, splits[0].subtotal), ('Alpha Infra', 1000));
    expect((splits[1].accountCompanyName, splits[1].subtotal), ('Beta Traders', 2000));
  });

  Future<void> pumpModal(
    WidgetTester tester, {
    required _StubApi api,
    required Json user,
    String? initialTab,
  }) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest(user);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          Provider<CrmRecordsRepository>(create: (_) => CrmRecordsRepository(api)),
          ChangeNotifierProvider<AuthController>.value(value: auth),
        ],
        child: MaterialApp(
          theme: AppTheme.panel(dark: false),
          home: RfqMoveToOrderScreen(rfqId: 'rfq-1', initialTab: initialTab),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Tab 1 Credit Limit renders Web form for SuperAdmin and calls request + resolve', (tester) async {
    final calls = <String>[];
    final rfq = {
      '_id': 'rfq-1',
      'rfqNumber': 'RFQ-2026-000109',
      'status': 'Accepted',
      'sourceType': 'customer',
      'customerId': 'c-1',
      'customerName': 'sam',
      'customerDetails': {'creditLimit': 10000, 'usedCredit': 0, 'creditDueDays': 30},
      'creditApprovalStatus': 'approved',
      'creditApprovalDecision': {'creditGranted': 10000, 'creditDays': 30, 'remarks': 'Credit limit set by SuperAdmin'},
    };
    final api = _StubApi(
      rfqJson: rfq,
      onPost: (path, body) async {
        calls.add('POST $path:$body');
        return {'message': 'ok'};
      },
      onPatch: (path, body) async {
        calls.add('PATCH $path:$body');
        return {'message': 'ok'};
      },
    );

    await pumpModal(
      tester,
      api: api,
      user: {'_id': 'sa', 'roleName': 'SuperAdmin'},
      initialTab: 'credit',
    );

    expect(find.text('Customer: sam'), findsOneWidget);
    expect(find.text('Change credit limit to'), findsOneWidget);
    expect(find.text('₹ 10,000'), findsOneWidget);
    expect(find.text('As SuperAdmin, the limit is applied straight away.'), findsOneWidget);
    expect(find.text('Set Credit Limit'), findsOneWidget);

    // Unchanged limit/days keeps Set Credit Limit disabled; changing to 45 days enables & submits.
    await tester.tap(find.text('45 days'));
    await tester.pump();
    await tester.ensureVisible(find.text('Set Credit Limit'));
    await tester.tap(find.text('Set Credit Limit'));
    await tester.pumpAndSettle();

    expect(calls.length, 2);
    expect(calls[0], contains('/rfqs/rfq-1/request-credit-approval'));
    expect(calls[1], contains('/rfqs/rfq-1/resolve-credit-approval'));
  });

  testWidgets('Tab 1 Credit Limit renders Send to SuperAdmin for non-SuperAdmin staff', (tester) async {
    final rfq = {
      '_id': 'rfq-1',
      'rfqNumber': 'RFQ-2026-000109',
      'status': 'Pending',
      'sourceType': 'customer',
      'customerId': 'c-1',
      'customerName': 'sam',
      'customerDetails': {'creditLimit': 10000, 'usedCredit': 0, 'creditDueDays': 30},
    };
    final api = _StubApi(rfqJson: rfq);
    await pumpModal(
      tester,
      api: api,
      user: {
        '_id': 'st',
        'roleName': 'Staff',
        'designation': 'Sales and Purchase',
        'permissions': [
          {
            'module': 'crm-sales',
            'actions': {'view': true, 'update': true},
            'submodules': [
              {
                'key': 'customer-rfq',
                'actions': {'view': true, 'update': true},
              },
            ],
          },
        ],
      },
      initialTab: 'credit',
    );

    expect(find.text('Send to SuperAdmin'), findsOneWidget);
    expect(find.textContaining('As SuperAdmin, the limit is applied straight away.'), findsNothing);
  });

  testWidgets('Tab 2 Payment renders Company-wise Split Payment Required and sends accountCompany fields', (tester) async {
    Json? acceptBody;
    final rfq = {
      '_id': 'rfq-2',
      'rfqNumber': 'RFQ-2026-000200',
      'status': 'Pending',
      'sourceType': 'customer',
      'customerId': 'c-1',
      'customerName': 'sam',
      'totalAmount': 3000,
      'customerDetails': {'creditLimit': 0, 'usedCredit': 0, 'creditDueDays': 30},
      'items': [
        {
          'accountCompanyId': 'ac1',
          'accountCompanyName': 'Alpha Infra',
          'quantity': 1,
          'price': 1000,
          'gstPercent': 0,
        },
        {
          'accountCompanyId': 'ac2',
          'accountCompanyName': 'Beta Traders',
          'quantity': 2,
          'price': 1000,
          'gstPercent': 0,
        },
      ],
    };
    final api = _StubApi(
      rfqJson: rfq,
      onPost: (path, body) async {
        if (path == '/rfqs/rfq-2/accept') {
          acceptBody = body as Json;
          return {
            'order': {'orderNumber': 'ORD-100'},
            'payment': {'amount': 3000},
          };
        }
        return {};
      },
    );

    await pumpModal(
      tester,
      api: api,
      user: {'_id': 'sa', 'roleName': 'SuperAdmin'},
      initialTab: 'payment',
    );

    expect(find.text('Company-wise Split Payment Required'), findsOneWidget);
    expect(find.text('Select Account Company (2)'), findsOneWidget);
    expect(find.text('Alpha Infra (1 item)'), findsOneWidget);

    await tester.tap(find.text('Move to Order'));
    await tester.pumpAndSettle();

    final payments = asJsonList(acceptBody?['payments']);
    expect(payments.length, 2);
    expect(payments[0]['accountCompanyId'], 'ac1');
    expect(payments[0]['accountCompanyName'], 'Alpha Infra');
    expect(payments[0]['amount'], 1000);
    expect(payments[1]['accountCompanyId'], 'ac2');
    expect(payments[1]['accountCompanyName'], 'Beta Traders');
    expect(payments[1]['amount'], 2000);
  });

  testWidgets('GoRouter /staff/rfqs/:id/move-to-order forwards ?tab=credit to 1. Credit Limit', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final rfqJson = {
      '_id': 'rfq-107',
      'rfqNumber': 'RFQ-2026-000107',
      'status': 'Pending',
      'sourceType': 'customer',
      'customerId': 'c-1',
      'customerName': 'jh',
      'totalAmount': 61.6,
      'customerDetails': {'creditLimit': 0, 'usedCredit': 0, 'creditDueDays': 30},
    };
    final rfq = RfqRecord(rfqJson);
    final api = _StubApi(rfqJson: rfqJson);
    final auth = AuthController(api, _FakeSessionStore());
    await auth.debugSignInForTest({'_id': 'sa', 'roleName': 'SuperAdmin'});

    final router = GoRouter(
      initialLocation: '/staff/home',
      routes: [
        GoRoute(
          path: '/staff',
          builder: (_, _) => const SizedBox.shrink(),
          routes: [
            GoRoute(
              path: 'home',
              builder: (context, _) => Scaffold(
                body: Row(
                  children: [
                    ElevatedButton(
                      onPressed: () => rfqOpenMoveToOrder(context, rfq, tab: 'credit'),
                      child: const Text('Open Credit'),
                    ),
                    ElevatedButton(
                      onPressed: () => rfqOpenMoveToOrder(context, rfq),
                      child: const Text('Open Payment'),
                    ),
                  ],
                ),
              ),
            ),
            ...crmRecordsRoutes,
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          Provider<CrmRecordsRepository>(create: (_) => CrmRecordsRepository(api)),
          ChangeNotifierProvider<AuthController>.value(value: auth),
        ],
        child: MaterialApp.router(theme: AppTheme.panel(dark: false), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Tapping "Credit Limit" opens 1. Credit Limit (not 2. Payment & Move to Order).
    await tester.tap(find.text('Open Credit'));
    await tester.pumpAndSettle();
    expect(find.text('Credit limit to request'), findsOneWidget);
    expect(find.text('Set Credit Limit'), findsOneWidget);
    expect(find.textContaining('RFQ #RFQ-2026-000107 value'), findsNothing);

    router.pop();
    await tester.pumpAndSettle();

    // Tapping "Move to Order" opens 2. Payment & Move to Order.
    await tester.tap(find.text('Open Payment'));
    await tester.pumpAndSettle();
    expect(find.text('RFQ #RFQ-2026-000107 value'), findsOneWidget);
    expect(find.text('Credit limit to request'), findsNothing);
  });
}
