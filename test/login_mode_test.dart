import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/data/tamil_nadu_districts.dart';
import 'package:rpc_builders_supply/features/auth/login_screen.dart';
import 'package:rpc_builders_supply/features/auth/register_screen.dart';
import 'package:rpc_builders_supply/features/auth/splash_screen.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';
import 'package:rpc_builders_supply/state/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records the requested account type; by default answers as if the
/// credentials were a customer's, so a staff attempt is switched to customer
/// sign-in. [refuse] answers like the server for unknown details instead.
class _FakeAuth extends AuthController {
  _FakeAuth({this.refuse = false, this.succeed = false}) : super(ApiClient(), SessionStore());

  final bool refuse;

  /// Signs in (without changing the session) instead of switching the mode.
  final bool succeed;
  final requested = <SessionType>[];

  /// [rememberSession] at each sign-in.
  final remembered = <bool>[];

  @override
  Future<AppUser> signIn(String identifier, String password, {required SessionType as}) async {
    requested.add(as);
    remembered.add(rememberSession);
    if (succeed) return AppUser({'_id': 'u1', 'fullName': 'Ravi Kumar'}, as);
    if (refuse) throw ApiException('Invalid email or password', statusCode: 401);
    throw const WrongAccountTypeException(SessionType.customer);
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<_FakeAuth> pumpLogin(WidgetTester tester, {ThemeController? theme, _FakeAuth? fake, Key? key}) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final auth = fake ?? _FakeAuth();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider<ThemeController>.value(value: theme ?? ThemeController()),
        ],
        child: MaterialApp(key: key, theme: AppTheme.panel(dark: false), home: const LoginScreen()),
      ),
    );
    await _settle(tester);
    return auth;
  }

  testWidgets('customer sign-in is the default; the switch picks RPC Login', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpLogin(tester);

    // Customer is the default form.
    expect(find.text('Customer'), findsOneWidget);
    expect(find.text('RPC Login'), findsOneWidget);
    expect(find.text('Sign in for live rates, quotes and order tracking.'), findsOneWidget);
    expect(find.text('Sign in as customer'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);

    // RPC Login: staff, agents, vendors and admins.
    await tester.tap(find.text('RPC Login'));
    await _settle(tester);
    expect(find.text('Sign in to RPC workspace'), findsOneWidget);
    expect(find.text('Sign in as customer'), findsNothing);
    expect(find.text('Create an account'), findsNothing);
    expect(find.text('For RPC staff, agents, vendors and admins.'), findsOneWidget);

    // And back to customer.
    await tester.tap(find.text('Customer'));
    await _settle(tester);
    expect(find.text('Sign in as customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a customer account used on RPC Login switches to customer sign-in', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = await pumpLogin(tester);

    await tester.tap(find.text('RPC Login'));
    await _settle(tester);
    await tester.enterText(find.byType(TextFormField).first, 'buyer@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'secret123');
    await tester.tap(find.text('Sign in to RPC workspace'));
    await _settle(tester);

    expect(auth.requested, [SessionType.staff]);
    expect(find.text('Create an account'), findsOneWidget);
    expect(find.text('Sign in as customer'), findsOneWidget);
    expect(find.textContaining('This is a customer account'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refused customer details offer sign-up, carrying the number over', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final auth = _FakeAuth(refuse: true);
    final router = GoRouter(
      initialLocation: '/login',
      routes: [
        GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
        GoRoute(
          path: '/register',
          builder: (_, state) => RegisterScreen(prefill: state.extra is String ? state.extra as String : null),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider<ThemeController>.value(value: ThemeController()),
        ],
        child: MaterialApp.router(theme: AppTheme.panel(dark: false), routerConfig: router),
      ),
    );
    await _settle(tester);

    await tester.enterText(find.byType(TextFormField).first, '9080032501');
    await tester.enterText(find.byType(TextFormField).last, 'wrong1');
    await tester.tap(find.text('Sign in as customer'));
    await _settle(tester);

    // Not a bare "Invalid email or password": it offers a customer account.
    expect(auth.requested, [SessionType.customer]);
    expect(find.text('Invalid email or password'), findsNothing);
    expect(find.text('Not registered as a customer yet?'), findsOneWidget);
    expect(find.text('Create customer account'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Create customer account'));
    await _settle(tester);
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '9080032501'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Remember this device": the label toggles it; the choice and number are kept', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = await pumpLogin(tester, fake: _FakeAuth(succeed: true));
    bool ticked() => tester.widget<Checkbox>(find.byType(Checkbox)).value!;

    // Ticked by default; tapping the words (not only the box) toggles it.
    expect(ticked(), isTrue);
    await tester.tap(find.text('Remember this device'));
    await tester.pump();
    expect(ticked(), isFalse);

    // Unticked: the session is not kept and the number is not remembered.
    await tester.enterText(find.byType(TextFormField).first, '9080032501');
    await tester.enterText(find.byType(TextFormField).last, 'secret123');
    await tester.tap(find.text('Sign in as customer'));
    await _settle(tester);
    final prefs = await SharedPreferences.getInstance();
    expect(auth.remembered, [false]);
    expect(prefs.getBool('rpc_login_remember'), isFalse);
    expect(prefs.getString('rpc_login_identifier'), isNull);

    // Ticked again: kept, and the number is filled in next time.
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(ticked(), isTrue);
    await tester.tap(find.text('Sign in as customer'));
    await _settle(tester);
    expect(auth.remembered, [false, true]);
    expect(prefs.getBool('rpc_login_remember'), isTrue);
    expect(prefs.getString('rpc_login_identifier'), '9080032501');

    await pumpLogin(tester, fake: _FakeAuth(), key: const ValueKey('reopened'));
    expect(find.widgetWithText(TextFormField, '9080032501'), findsOneWidget);
    expect(ticked(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it opens on customer sign-in even after RPC Login was used before', (tester) async {
    SharedPreferences.setMockInitialValues({'rpc_login_mode': 'staff'});
    await pumpLogin(tester);
    expect(find.text('Sign in as customer'), findsOneWidget);
    expect(find.text('Sign in to RPC workspace'), findsNothing);
  });

  testWidgets('"Become a Vendor" blinks: its glow pulses', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpLogin(tester);
    double glow() {
      final box = tester.widget<DecoratedBox>(
        find.ancestor(of: find.text('Become a Vendor'), matching: find.byType(DecoratedBox)).first,
      );
      return (box.decoration as BoxDecoration).boxShadow!.first.color.a;
    }

    final values = <double>[];
    for (var i = 0; i < 6; i++) {
      values.add(glow());
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(values.reduce((a, b) => a > b ? a : b) - values.reduce((a, b) => a < b ? a : b), greaterThan(0.2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the moon / sun button switches the card between light and dark', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    await pumpLogin(tester, theme: theme);
    Color titleColor() => tester.widget<Text>(find.text('Welcome back')).style!.color!;

    // Light: dark text on the white card, and a moon to switch to dark.
    expect(titleColor(), const Color(0xFF0F172A));
    await tester.tap(find.byTooltip('Switch to dark mode'));
    await _settle(tester);

    // Dark: light text on the navy card, a sun to switch back; saved app-wide.
    expect(theme.isDark, isTrue);
    expect(titleColor(), const Color(0xFFF8FAFC));
    expect(find.byTooltip('Switch to light mode'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('rpc_theme'), 'dark');

    await tester.tap(find.byTooltip('Switch to light mode'));
    await _settle(tester);
    expect(theme.isDark, isFalse);
    expect(titleColor(), const Color(0xFF0F172A));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the splash screen follows the saved theme', (tester) async {
    for (final dark in [false, true]) {
      SharedPreferences.setMockInitialValues({'rpc_theme': dark ? 'dark' : 'light'});
      final theme = ThemeController();
      await theme.load();
      await tester.pumpWidget(
        ChangeNotifierProvider<ThemeController>.value(
          value: theme,
          child: MaterialApp(key: ValueKey(dark), home: const SplashScreen()),
        ),
      );
      await tester.pump();
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, dark ? const Color(0xFF050A16) : const Color(0xFFE0F2FE));
      expect(find.text('RPC Builders Supply'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  test('signup pincode lookup picks the district the way the web does', () {
    Map<String, dynamic> office(Map<String, dynamic> o) => {
          'Status': 'Success',
          'PostOffice': [o],
        };
    // District, case ignored.
    expect(districtFromPincodeResponse([office({'District': 'COIMBATORE', 'Taluk': 'x'})]), 'Coimbatore');
    // Taluk only when District is missing or empty (JS `District || Taluk`).
    expect(districtFromPincodeResponse([office({'District': '', 'Taluk': 'Madurai'})]), 'Madurai');
    // Exact names only: no partial matching.
    expect(districtFromPincodeResponse([office({'District': 'Chennai City'})]), isNull);
    expect(districtFromPincodeResponse([office({'District': 'Bengaluru'})]), isNull);
    // Failed or empty replies.
    expect(districtFromPincodeResponse([{'Status': 'Error', 'PostOffice': null}]), isNull);
    expect(districtFromPincodeResponse([]), isNull);
    expect(districtFromPincodeResponse(null), isNull);
  });
}

/// The login backdrop animates forever, so pumpAndSettle never returns.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}
