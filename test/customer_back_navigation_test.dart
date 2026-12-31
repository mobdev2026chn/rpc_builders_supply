import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/customer/customer_shell.dart';
import 'package:rpc_builders_supply/state/quote_cart.dart';

void main() {
  testWidgets('Android back button returns to previous customer tab and pops nested routes first', (tester) async {
    final cart = QuoteCart();
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => CustomerShell(navigationShell: shell),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(path: '/home', builder: (_, _) => const Center(child: Text('Home Tab'))),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/shop',
                builder: (_, _) => const Center(child: Text('Shop Tab')),
                routes: [
                  GoRoute(
                    path: 'category/:slug',
                    builder: (_, s) => Center(child: Text('Category ${s.pathParameters['slug']}')),
                  ),
                ],
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/cart', builder: (_, _) => const Center(child: Text('Cart Tab'))),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/orders', builder: (_, _) => const Center(child: Text('Orders Tab'))),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/account', builder: (_, _) => const Center(child: Text('Account Tab'))),
            ]),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<QuoteCart>.value(
        value: cart,
        child: MaterialApp.router(theme: AppTheme.customer(), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home Tab'), findsOneWidget);

    // Pill nav bar shows only the selected destination label at a time.
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Account'), findsNothing);

    // Navigate Home -> Account -> Orders.
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Account Tab'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Home'), findsNothing);

    router.go('/orders');
    await tester.pumpAndSettle();
    expect(find.text('Orders Tab'), findsOneWidget);

    // 1st back: Orders -> Account (does not exit app).
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Account Tab'), findsOneWidget);

    // 2nd back: Account -> Home (does not exit app).
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Home Tab'), findsOneWidget);

    // Navigate Home -> Shop -> nested Category route.
    await tester.tap(find.byTooltip('Products'));
    await tester.pumpAndSettle();
    expect(find.text('Shop Tab'), findsOneWidget);
    expect(find.text('Products'), findsOneWidget);

    router.go('/shop/category/cement');
    await tester.pumpAndSettle();
    expect(find.text('Category cement'), findsOneWidget);

    // 1st back: nested Category -> Shop Tab.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Shop Tab'), findsOneWidget);

    // 2nd back: Shop Tab -> Home Tab.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Home Tab'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('floating pill footer fits 320dp portrait width without overflow', (tester) async {
    tester.view.physicalSize = const Size(832, 1800); // 320 logical dp wide
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    final cart = QuoteCart();
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => CustomerShell(navigationShell: shell),
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const SizedBox())]),
            StatefulShellBranch(routes: [GoRoute(path: '/shop', builder: (_, _) => const SizedBox())]),
            StatefulShellBranch(routes: [GoRoute(path: '/cart', builder: (_, _) => const SizedBox())]),
            StatefulShellBranch(routes: [GoRoute(path: '/orders', builder: (_, _) => const SizedBox())]),
            StatefulShellBranch(routes: [GoRoute(path: '/account', builder: (_, _) => const SizedBox())]),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<QuoteCart>.value(
        value: cart,
        child: MaterialApp.router(theme: AppTheme.customer(), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    for (final tip in const ['Products', 'Quote', 'Orders', 'Account', 'Home']) {
      await tester.tap(find.byTooltip(tip));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.text(tip), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
