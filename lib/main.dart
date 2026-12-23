import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/network/api_client.dart';
import 'core/push/notification_alerts.dart';
import 'core/push/push_service.dart';
import 'core/storage/session_store.dart';
import 'features/auth/splash_screen.dart';
import 'state/auth_controller.dart';
import 'state/quote_cart.dart';
import 'state/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Debug runs: print every layout overflow in full, with the widget's file
  // and line. Flutter otherwise prints only the first error of a run in full
  // and later ones as a bare "Another exception was thrown".
  if (kDebugMode) {
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) {
        FlutterError.dumpErrorToConsole(details, forceReport: true);
      } else {
        report?.call(details);
      }
    };
  }
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);

  await AppConfig.load();

  final api = ApiClient();
  final auth = AuthController(api, SessionStore());
  final cart = QuoteCart();
  final theme = ThemeController();
  final push = PushService(api, auth);
  final alerts = NotificationAlerts(api, auth, push.pending);
  // Pushes that arrive while the app is open show on the phone too.
  push.onForegroundPush = LocalAlerts.showPush;

  await Future.wait([cart.load(), theme.load()]);

  runApp(RpcApp(api: api, auth: auth, cart: cart, theme: theme, push: push, alerts: alerts));

  // Restore the saved session after the first frame so the splash shows
  // immediately; the router redirects once the status is known. The splash
  // stays up until its opening has played, unless the phone asks for reduced
  // motion.
  final still = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
  auth.restore(hold: still ? null : _splashPlayed());

  // Push notifications (off until Firebase is configured: firebase_options.dart).
  unawaited(push.start());
  // Phone notifications for new RPC notifications (the server has no push).
  unawaited(alerts.start());
}

/// The splash's opening has played on screen and the finished scene has
/// shown for a moment. Capped, so a splash that never draws can't hold the
/// app up.
Future<void> _splashPlayed() => SplashScreen.played
    .timeout(const Duration(seconds: 10), onTimeout: () {})
    .then((_) => Future<void>.delayed(const Duration(milliseconds: 700)));
