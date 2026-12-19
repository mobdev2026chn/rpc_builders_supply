import 'package:go_router/go_router.dart';

import '../payments/order_payment_screen.dart';
import '../payments/payments_screen.dart';
import 'dispatch_screens.dart';
import 'order_flow_screen.dart';
import 'order_tracking_screen.dart';
import 'orders_dashboard_screen.dart';
import 'staff_orders_screens.dart';

/// Routes under /staff owned by this module (Order Management + Payment Details).
final List<RouteBase> ordersRoutes = [
  GoRoute(
    path: 'orders',
    builder: (_, _) => const StaffOrdersScreen(),
    routes: [
      // Static paths must stay before ':id'.
      GoRoute(path: 'dashboard', builder: (_, _) => const OrdersDashboardScreen()),
      GoRoute(path: 'flow', builder: (_, _) => const OrderFlowScreen()),
      GoRoute(path: 'dispatch', builder: (_, _) => const DispatchManagerScreen()),
      GoRoute(path: 'tracking', builder: (_, _) => const OrderTrackingScreen()),
      GoRoute(
        path: ':id',
        builder: (_, state) => StaffOrderDetailScreen(orderId: state.pathParameters['id']!),
      ),
    ],
  ),
  GoRoute(
    path: 'payments',
    builder: (_, _) => const PaymentsScreen(),
    routes: [
      GoRoute(
        path: 'order/:id',
        builder: (_, state) => OrderPaymentScreen(orderId: state.pathParameters['id']!),
      ),
    ],
  ),
];
