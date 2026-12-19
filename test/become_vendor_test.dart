import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/core/utils/json.dart';
import 'package:rpc_builders_supply/features/auth/become_vendor_screen.dart';
import 'package:rpc_builders_supply/features/auth/login_screen.dart';
import 'package:rpc_builders_supply/features/auth/vendor_application_repository.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers the form's lists and records the application sent.
class _FakeRepo extends VendorApplicationRepository {
  _FakeRepo() : super(ApiClient());

  Json? sent;
  Object? failWith;

  @override
  Future<List<String>> vendorCategories() async => const ['Crusher', 'Steel'];

  @override
  Future<List<String>> vendorTypes() async => const ['Manufacturer', 'Transport'];

  @override
  Future<List<Json>> referrals() async => const [
    {'name': 'Senthil', 'category': 'Staff', 'designation': 'Sales Executive'},
  ];

  @override
  Future<List<Json>> taluks() async => const [];

  @override
  Future<List<Json>> productCategories() async => const [
    {
      'name': 'Aggregates',
      'subcategories': [
        {'name': '20mm Jelly'},
        {'name': 'M-Sand'},
      ],
    },
  ];

  @override
  Future<void> register(Json application) async {
    if (failWith != null) throw failWith!;
    sent = application;
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  /// Sign-in at /login with the vendor application at /become-vendor.
  Future<_FakeRepo> pumpApp(WidgetTester tester, {String start = '/become-vendor'}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo();
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
        GoRoute(path: '/become-vendor', builder: (_, _) => const BecomeVendorScreen()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>(create: (_) => AuthController(ApiClient(), SessionStore())),
          ChangeNotifierProvider<ThemeController>(create: (_) => ThemeController()),
          Provider<VendorApplicationRepository>.value(value: repo),
        ],
        child: MaterialApp.router(theme: AppTheme.panel(dark: false), routerConfig: router),
      ),
    );
    await _settle(tester);
    return repo;
  }

  Future<void> type(WidgetTester tester, String hint, String text) async {
    final field = find.widgetWithText(TextField, hint);
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).last);
    await _settle(tester);
  }

  Future<void> fillCompanyStep(WidgetTester tester) async {
    await type(tester, 'e.g. Kongu Stone Crushers & Transports', 'Kongu Crushers');
    await type(tester, 'e.g. Mr. Ramesh Kumar', 'Ramesh Kumar');
    // The web caps the mobile fields at 10 characters.
    await type(tester, '10-digit primary mobile', '9876543210');
    await type(tester, 'e.g. contact@kongucrushers.com', 'Sales@Kongu.com');
  }

  testWidgets('the sign-in screen offers "Become a Vendor", which opens the application', (tester) async {
    await pumpApp(tester, start: '/login');

    expect(find.text('Become a Vendor'), findsOneWidget);
    await tapText(tester, 'Become a Vendor');

    expect(find.text('SUPPLIER NETWORK'), findsOneWidget);
    expect(find.text('Partner With RPC Builder Supply'), findsOneWidget);
    expect(find.text('1. Vendor Profile / Company Logo'), findsOneWidget);
    expect(find.text('2. Basic Company Information'), findsOneWidget);
    for (final step in ['Company', 'Address', 'Supply', 'Yards & docs']) {
      expect(find.text(step), findsOneWidget, reason: step);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('each step checks its fields before moving on', (tester) async {
    await pumpApp(tester);

    await tapText(tester, 'Continue');
    expect(find.text('Company / Firm Name is required'), findsOneWidget);
    expect(find.text('Contact person / vendor name is required'), findsOneWidget);
    expect(find.text('Mobile number 1 is required'), findsOneWidget);
    expect(find.text('Email ID is required'), findsOneWidget);
    expect(find.text('Please fill in all required fields accurately.'), findsOneWidget);

    // Typing clears a field's error; a short number and a bad email are caught.
    await type(tester, 'e.g. Kongu Stone Crushers & Transports', 'Kongu Crushers');
    expect(find.text('Company / Firm Name is required'), findsNothing);
    await type(tester, 'e.g. Mr. Ramesh Kumar', 'Ramesh Kumar');
    await type(tester, '10-digit primary mobile', '98765');
    await type(tester, 'e.g. contact@kongucrushers.com', 'sales@');
    await tapText(tester, 'Continue');
    expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
    expect(find.text('Enter a valid email address'), findsOneWidget);

    await type(tester, '98765', '9876543210');
    await type(tester, 'sales@', 'sales@kongu.com');
    await tapText(tester, 'Continue');
    expect(find.text('3. Registered Address Details'), findsOneWidget);

    // Address is required; the district and taluk start as on the web.
    expect(find.text('Erode'), findsOneWidget);
    expect(find.text('Perundurai'), findsOneWidget);
    await tapText(tester, 'Continue');
    expect(find.text('Address Line 1 is required'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a full application is sent as the website sends it, then confirmed', (tester) async {
    final repo = await pumpApp(tester);

    await fillCompanyStep(tester);
    await tapText(tester, 'Continue');
    await type(tester, 'Door No, Street Name, Industrial Estate, Main Road', '12 SIPCOT Road');
    await type(tester, 'e.g. 638052', '638052');
    await tapText(tester, 'Continue');

    // Supply: the category's subcategories become chips.
    await tapText(tester, 'Select Category (e.g. Aggregates, M-Sand, Cement, TMT Steel)');
    await tapText(tester, 'Aggregates');
    expect(find.text('Product Subcategories Supplied'), findsOneWidget);
    await tapText(tester, '20mm Jelly');
    await tapText(tester, 'Continue');

    // Yards: copy the registered address into the first stock point.
    expect(find.text('7. Stock Point / Yard Address Details (1)'), findsOneWidget);
    expect(find.text('Primary Yard'), findsOneWidget);
    await tapText(tester, 'Same as Registered Address');
    expect(find.text('Kongu Crushers Main Yard'), findsWidgets);
    await tapText(tester, 'Submit Vendor Application');

    final sent = repo.sent!;
    expect(sent['companyName'], 'Kongu Crushers');
    expect(sent['vendorName'], 'Ramesh Kumar');
    expect(sent['phone'], '9876543210');
    expect(sent['email'], 'sales@kongu.com');
    expect(sent['status'], 'pending');
    // Untouched number fields go as 0, the web form's starting values.
    expect(sent['yearsInBusiness'], 0);
    expect(sent['creditDays'], 0);
    expect(sent['creditLimit'], 0);
    expect(sent['commission'], 0);
    expect(sent['district'], 'Erode');
    expect(sent['taluk'], 'Perundurai');
    expect(sent['city'], 'Erode');
    expect(sent['state'], 'Tamil Nadu');
    expect(sent['productCategory'], 'Aggregates');
    expect(sent['primaryCategory'], 'Aggregates');
    expect(sent['productSubCategories'], ['20mm Jelly']);
    expect(sent['productSubCategory'], '20mm Jelly');
    expect(sent['vehicles'], isEmpty);
    final points = sent['stockPoints'] as List;
    expect(points, hasLength(1));
    expect(points.first['location'], 'Kongu Crushers Main Yard');
    expect(points.first['address'], '12 SIPCOT Road');
    expect(points.first['isPrimary'], isTrue);
    expect(sent['stockPointLocation'], 'Kongu Crushers Main Yard');

    expect(find.text('Application Received Successfully'), findsOneWidget);
    expect(find.text('Vendor registration application submitted successfully!'), findsOneWidget);
    expect(find.text('Back to Home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a vehicle is sent with the web\'s option value ("Lorry / Taurus" → "Lorry")', (tester) async {
    final repo = await pumpApp(tester);

    await fillCompanyStep(tester);
    await tapText(tester, 'Continue');
    await type(tester, 'Door No, Street Name, Industrial Estate, Main Road', '12 SIPCOT Road');
    await tapText(tester, 'Continue');

    expect(find.text('Vehicle Photos (Uploaded directly to AWS S3)'), findsOneWidget);
    expect(find.text('0 photos attached'), findsOneWidget);
    final vehicleType = find.ancestor(of: find.text('Select Type'), matching: find.byType(InkWell)).first;
    await tester.ensureVisible(vehicleType);
    await tester.pump();
    await tester.tap(vehicleType);
    await _settle(tester);
    // One option per web <option>: no separate "Lorry" entry.
    expect(find.text('Lorry'), findsNothing);
    await tapText(tester, 'Lorry / Taurus');
    expect(find.text('Lorry / Taurus'), findsOneWidget);
    await type(tester, 'e.g. TN 33 AB 1234', 'TN 33 AB 1234');
    await tapText(tester, 'Continue');
    expect(find.text('0 documents attached'), findsOneWidget);
    await tapText(tester, 'Submit Vendor Application');

    final sent = repo.sent!;
    expect(sent['vehicleType'], 'Lorry');
    expect(sent['vehicleNumber'], 'TN 33 AB 1234');
    final vehicles = sent['vehicles'] as List;
    expect(vehicles, hasLength(1));
    expect(vehicles.first['vehicleType'], 'Lorry');
    expect(tester.takeException(), isNull);
  });

  test('vehicle types and referral labels match the web form', () {
    expect(vendorVehicleTypes.map((t) => t.$1), [
      'Tipper 10 Wheeler',
      'Tipper 12 Wheeler',
      'Tipper 6 Wheeler',
      'Lorry',
      'Trailer 40ft',
      'Mini Truck / Pickup',
      'Tractor',
    ]);
    expect(vendorVehicleTypes.firstWhere((t) => t.$1 == 'Lorry').$2, 'Lorry / Taurus');
    expect(referralLabel(const {'category': 'Staff', 'designation': 'Sales Executive'}), 'Staff - Sales Executive');
    expect(referralLabel(const {'designation': 'Agent'}), 'Agent');
    expect(referralLabel(const {'category': 'Staff'}), 'Staff - ');
  });

  testWidgets('an email the server rejects is shown on the email field', (tester) async {
    final repo = await pumpApp(tester);
    repo.failWith = ApiException('A vendor with this email already exists', statusCode: 409);

    await fillCompanyStep(tester);
    await tapText(tester, 'Continue');
    await type(tester, 'Door No, Street Name, Industrial Estate, Main Road', '12 SIPCOT Road');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Submit Vendor Application');

    // Back on the first step, with the message under the email.
    expect(find.text('2. Basic Company Information'), findsOneWidget);
    expect(find.text('A vendor with this email already exists'), findsWidgets);
    expect(find.text('Application Received Successfully'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

/// The sign-in backdrop animates forever, so pumpAndSettle never returns.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}
