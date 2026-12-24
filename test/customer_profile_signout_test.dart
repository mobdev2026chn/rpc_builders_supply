import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/storage/session_store.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/data/models/app_user.dart';
import 'package:rpc_builders_supply/features/customer/profile/customer_profile_screen.dart';
import 'package:rpc_builders_supply/state/auth_controller.dart';

class _TestAuth extends AuthController {
  _TestAuth() : super(ApiClient(), SessionStore());

  int signOutCalls = 0;

  @override
  Future<void> refreshProfile({bool silent = false}) async {}

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('customer profile asks for confirmation before signing out', (tester) async {
    final auth = _TestAuth();
    await auth.debugSignInForTest(
      {'_id': 'u1', 'fullName': 'KABILAN', 'email': 'kabilan@gmail.com', 'phone': '8637629229', 'location': 'Madurai'},
      type: SessionType.customer,
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthController>.value(
        value: auth,
        child: MaterialApp(
          theme: AppTheme.customer(),
          home: const CustomerProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tapping Sign Out opens confirmation dialog without signing out yet.
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(find.text('Are you sure you want to sign out of your account?'), findsOneWidget);
    expect(auth.signOutCalls, 0);

    // Cancelling closes the dialog and keeps the session active.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Are you sure you want to sign out of your account?'), findsNothing);
    expect(auth.signOutCalls, 0);

    // Confirming Sign Out in the dialog completes sign-out.
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
    await tester.pumpAndSettle();
    expect(auth.signOutCalls, 1);
    expect(find.text('You have signed out safely.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
