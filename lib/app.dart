import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/network/api_client.dart';
import 'core/push/notification_alerts.dart';
import 'core/push/push_service.dart';
import 'core/theme/app_theme.dart';
import 'data/repositories/catalog_repository.dart';
import 'data/repositories/customer_repository.dart';
import 'data/repositories/staff_repository.dart';
import 'features/staff/widgets/staff_widgets.dart';
import 'router.dart';
import 'state/auth_controller.dart';
import 'state/idle_logout_controller.dart';
import 'state/notification_center.dart';
import 'state/quote_cart.dart';
import 'state/theme_controller.dart';
import 'widgets/idle_logout_guard.dart';
import 'widgets/theme_reveal.dart';

class RpcApp extends StatefulWidget {
  const RpcApp({
    super.key,
    required this.api,
    required this.auth,
    required this.cart,
    required this.theme,
    this.push,
    this.alerts,
  });

  final ApiClient api;
  final AuthController auth;
  final QuoteCart cart;
  final ThemeController theme;

  /// Push notifications; a tapped one opens its screen.
  final PushService? push;

  /// Phone notifications for new RPC notifications.
  final NotificationAlerts? alerts;

  @override
  State<RpcApp> createState() => _RpcAppState();
}

class _RpcAppState extends State<RpcApp> {
  late final GoRouter _router = buildRouter(widget.auth);
  late final StaffRepository _staffRepo = StaffRepository(widget.api);
  late final NotificationCenter _notifications = NotificationCenter(widget.auth, _staffRepo);
  late final IdleLogoutController _idleLogout = IdleLogoutController(
    widget.auth,
    widget.api,
    showPushAlert: LocalAlerts.showDirectAlert,
    cancelPushAlert: LocalAlerts.cancel,
  );

  @override
  void initState() {
    super.initState();
    _notifications.onLive = widget.alerts?.onLiveNotification;
    widget.push?.pending.addListener(_openPush);
    widget.auth.addListener(_openPush);
    _router.routerDelegate.addListener(_openPush);
    _router.routerDelegate.addListener(_markMenu);
  }

  /// Keeps the staff menu's highlight on the page opened last.
  void _markMenu() => markStaffNavFromRouter(_router);

  /// Opens the screen of a tapped push notification, once a panel user is
  /// signed in and past the splash / sign-in screens.
  void _openPush() {
    final push = widget.push;
    final open = push?.pending.value;
    if (push == null || open == null) return;
    if (!widget.auth.isAuthenticated || widget.auth.isCustomer) return;
    if (!_router.routerDelegate.currentConfiguration.uri.path.startsWith('/staff')) return;
    push.pending.value = null;
    final id = open.notificationId;
    if (id != null && id.isNotEmpty && !id.startsWith('local:')) {
      _staffRepo.markNotificationRead(id).then((_) => _notifications.refreshUnread()).catchError((Object _) {});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _router.push(open.route));
  }

  @override
  void dispose() {
    widget.push?.pending.removeListener(_openPush);
    widget.auth.removeListener(_openPush);
    _router.routerDelegate.removeListener(_openPush);
    _router.routerDelegate.removeListener(_markMenu);
    _notifications.dispose();
    _idleLogout.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: widget.api),
        Provider<CatalogRepository>(create: (_) => CatalogRepository(widget.api)),
        Provider<CustomerRepository>(create: (_) => CustomerRepository(widget.api)),
        Provider<StaffRepository>.value(value: _staffRepo),
        ChangeNotifierProvider<AuthController>.value(value: widget.auth),
        ChangeNotifierProvider<QuoteCart>.value(value: widget.cart),
        ChangeNotifierProvider<ThemeController>.value(value: widget.theme),
        ChangeNotifierProvider<NotificationCenter>.value(value: _notifications),
        ChangeNotifierProvider<IdleLogoutController>.value(value: _idleLogout),
      ],
      child: Builder(
        builder: (context) {
          // Customers get the website look; staff get the panel look
          // (light / dark). The login screen uses the panel styling too.
          final isCustomer = context.select<AuthController, bool>((a) => a.isAuthenticated && a.isCustomer);
          final dark = context.select<ThemeController, bool>((t) => t.isDark);
          final theme = isCustomer ? AppTheme.customer() : AppTheme.panel(dark: dark);
          return MaterialApp.router(
            title: 'RPC',
            debugShowCheckedModeBanner: false,
            theme: theme,
            // Light / dark changes are revealed by ThemeReveal instead of a
            // colour cross-fade.
            themeAnimationDuration: Duration.zero,
            builder: (context, child) => IdleLogoutGuard(
              controller: _idleLogout,
              child: ThemeReveal(child: child ?? const SizedBox()),
            ),
            routerConfig: _router,
          );
        },
      ),
    );
  }
}
