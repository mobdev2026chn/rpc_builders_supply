import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/order.dart';
import '../../../data/repositories/customer_repository.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import 'customer_order_widgets.dart';
import 'customer_orders.dart';

/// My Orders & Tracking (website `/my-orders`): "Current Orders" vs "Past
/// Orders" (delivery / delivered / cancelled), newest first.
class MyOrdersScreen extends StatelessWidget {
  const MyOrdersScreen({super.key});

  static const _title = 'My Orders & Tracking';

  @override
  Widget build(BuildContext context) {
    final repo = context.read<CustomerRepository>();
    return AsyncBuilder<List<Order>>(
      load: repo.myOrders,
      loading: Scaffold(
        appBar: AppBar(title: const Text(_title)),
        body: const LoadingView(message: 'Loading your orders...'),
      ),
      frame: (child) => Scaffold(appBar: AppBar(title: const Text(_title)), body: child),
      builder: (context, orders, reload) {
        final split = splitOrders(orders);
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text(_title),
              actions: [
                IconButton(
                  tooltip: 'Browse Products',
                  onPressed: () => context.go('/shop'),
                  icon: const Icon(Icons.storefront_outlined),
                ),
              ],
              bottom: TabBar(
                indicatorColor: WebColors.safety500,
                indicatorWeight: 3,
                labelColor: Colors.white,
                unselectedLabelColor: const Color(0xFF94A3B8),
                labelStyle: AppFonts.body(size: 13.5, weight: FontWeight.w600),
                dividerColor: Colors.transparent,
                tabs: [
                  Tab(text: 'Current Orders (${split.current.length})'),
                  Tab(text: 'Past Orders (${split.past.length})'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _OrderList(orders: split.current, reload: reload, active: true),
                _OrderList(orders: split.past, reload: reload, active: false),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OrderList extends StatelessWidget {
  const _OrderList({required this.orders, required this.reload, required this.active});

  final List<CustomerOrderView> orders;
  final Future<void> Function() reload;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: reload,
      child: orders.isEmpty
          ? ListView(
              children: [
                const SizedBox(height: 60),
                MessageView(
                  icon: Icons.inventory_2_outlined,
                  iconColor: WebColors.safety600,
                  title: active ? 'No Active Orders' : 'No Past Orders',
                  message: active
                      ? "You don't have any ongoing material orders right now. Request a quote or checkout to get started."
                      : 'Any completed or past orders will appear here for your reference.',
                  actionLabel: 'Order Materials Now',
                  onAction: () => context.go('/shop'),
                ),
              ],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: orders.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) => OrderSummaryCard(
                order: orders[i],
                onTap: () async {
                  final changed = await context.push<bool>('/orders/${orders[i].id}', extra: orders[i].order);
                  if (changed == true) reload();
                },
              ),
            ),
    );
  }
}

/// The order card: number, RFQ, date, status and payment pills, progress,
/// material, delivery and the order value.
class OrderSummaryCard extends StatelessWidget {
  const OrderSummaryCard({super.key, required this.order, required this.onTap});

  final CustomerOrderView order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final cancelled = isCancelledStatus(o.rawStatus);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: WebColors.slate200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrderHeadline(order: o),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [OrderStatusPill(order: o), PaymentStatusPill(status: o.payStatus)],
              ),
              if (cancelled && o.cancelReason.isNotEmpty) ...[
                const SizedBox(height: 10),
                CancellationNotice(reason: o.cancelReason),
              ],
              if (!cancelled) ...[
                const SizedBox(height: 12),
                OrderStageTrack(rawStatus: o.rawStatus),
              ],
              const Divider(height: 24),
              OrderMaterial(order: o, compact: true),
              const SizedBox(height: 12),
              OrderValuePanel(order: o),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: Text('View details ›',
                    style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.safety600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Order number (orderNumber || soNumber || id), RFQ chip and order date.
class OrderHeadline extends StatelessWidget {
  const OrderHeadline({super.key, required this.order});
  final CustomerOrderView order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(o.number, style: AppFonts.mono(size: 13.5, weight: FontWeight.w700, color: WebColors.slate900)),
        if (o.rfqNumber.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: WebColors.safety50,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: WebColors.safety200),
            ),
            child: Text('RFQ: ${o.rfqNumber}',
                style: AppFonts.body(size: 11, weight: FontWeight.w600, color: WebColors.safety700)),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.calendar_today_outlined, size: 12, color: WebColors.slate500),
            const SizedBox(width: 4),
            Text(webOrderDate(o.orderDate), style: AppFonts.body(size: 11.5, color: WebColors.slate500)),
          ],
        ),
      ],
    );
  }
}

/// Material, quantity, delivery location, vendor, delivery person and the
/// status description.
class OrderMaterial extends StatelessWidget {
  const OrderMaterial({super.key, required this.order, this.compact = false, this.onCall});

  final CustomerOrderView order;
  final bool compact;
  final VoidCallback? onCall;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: WebColors.safety100, borderRadius: BorderRadius.circular(12)),
          child: const Icon(Icons.inventory_2_outlined, color: WebColors.safety600, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text((o.product.isEmpty ? 'Construction Materials' : o.product).toUpperCase(),
                  style: AppFonts.display(size: 15, weight: FontWeight.w700, color: WebColors.slate900, height: 1.25)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: WebColors.slate100, borderRadius: BorderRadius.circular(5)),
                    child: Text('Qty: ${o.quantity.isEmpty ? 'Bulk' : o.quantity}',
                        style: AppFonts.body(size: 11.5, weight: FontWeight.w500, color: WebColors.slate700)),
                  ),
                  if (o.deliveryLocation.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.location_on_outlined, size: 13, color: WebColors.safety500),
                        const SizedBox(width: 2),
                        Flexible(
                          child: Text(o.deliveryLocation,
                              maxLines: compact ? 1 : 3,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.body(size: 11.5, color: WebColors.slate500)),
                        ),
                      ],
                    ),
                ],
              ),
              if (o.deliveryVendor.isNotEmpty) ...[
                const SizedBox(height: 8),
                _strip(
                  icon: Icons.storefront_outlined,
                  bg: const Color(0xFFF0FDFF),
                  border: const Color(0xFFA5F3FC),
                  fg: const Color(0xFF164E63),
                  label: 'Delivering via Vendor: ',
                  value: o.deliveryVendor,
                ),
              ],
              if (o.deliveryPerson.isNotEmpty) ...[
                const SizedBox(height: 6),
                _strip(
                  icon: Icons.local_shipping_outlined,
                  bg: const Color(0xFFF2FCF7),
                  border: const Color(0xFFA7F3D0),
                  fg: const Color(0xFF064E3B),
                  label: 'Delivery Person: ',
                  value: o.deliveryPerson,
                  trailing: o.deliveryPersonPhone.isEmpty
                      ? null
                      : GestureDetector(
                          onTap: onCall,
                          child: Text('📞 ${o.deliveryPersonPhone}',
                              style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: const Color(0xFF047857))),
                        ),
                ),
              ],
              const SizedBox(height: 6),
              Text(o.statusConfig.desc, style: AppFonts.body(size: 11.5, color: WebColors.slate500)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _strip({
    required IconData icon,
    required Color bg,
    required Color border,
    required Color fg,
    required String label,
    required String value,
    Widget? trailing,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(TextSpan(
                text: label,
                style: AppFonts.body(size: 11.5, color: fg),
                children: [TextSpan(text: value, style: AppFonts.body(size: 11.5, weight: FontWeight.w700, color: fg))],
              )),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing],
          ],
        ),
      );
}
