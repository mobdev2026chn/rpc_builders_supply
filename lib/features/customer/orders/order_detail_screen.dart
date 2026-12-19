import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/order.dart';
import '../../../data/repositories/customer_repository.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import 'customer_order_widgets.dart';
import 'customer_orders.dart';
import 'my_orders_screen.dart';

/// One order of My Orders & Tracking with the actions of its website card:
/// Rate & Review, Payment Status & Receipts, View Receipt and Cancel Order.
/// There is no customer detail endpoint, so the order comes from the My
/// Orders list (passed in, or re-fetched by id).
class OrderDetailScreen extends StatelessWidget {
  const OrderDetailScreen({super.key, required this.orderId, this.initial});

  final String orderId;
  final Order? initial;

  @override
  Widget build(BuildContext context) {
    if (initial != null) return _OrderDetailView(order: CustomerOrderView(initial!));
    final repo = context.read<CustomerRepository>();
    return AsyncBuilder<Order?>(
      load: () async => (await repo.myOrders()).where((o) => o.id == orderId).firstOrNull,
      frame: (child) => Scaffold(appBar: AppBar(), body: child),
      builder: (context, order, _) => order == null
          ? Scaffold(
              appBar: AppBar(),
              body: const MessageView(icon: Icons.search_off_rounded, title: 'Order not found'),
            )
          : _OrderDetailView(order: CustomerOrderView(order)),
    );
  }
}

class _OrderDetailView extends StatelessWidget {
  const _OrderDetailView({required this.order});
  final CustomerOrderView order;

  Future<void> _cancel(BuildContext context) async {
    final cancelled = await showCancelOrderSheet(context, order);
    if (cancelled && context.mounted) context.pop(true);
  }

  Future<void> _call() => launchUrl(Uri.parse('tel:${order.deliveryPersonPhone}'));

  @override
  Widget build(BuildContext context) {
    final o = order;
    final cancelled = isCancelledStatus(o.rawStatus);
    final delivered = isDeliveredStatus(o.rawStatus);
    return Scaffold(
      appBar: AppBar(title: Text(o.number)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrderHeadline(order: o),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OrderStatusPill(order: o),
                    PaymentStatusPill(status: o.payStatus),
                    ActionChip(
                      avatar: const Icon(Icons.star_rounded, size: 16, color: rateStarColor),
                      label: Text('Rate & Review',
                          style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: const Color(0xFF92400E))),
                      backgroundColor: const Color(0xFFFFFBEB),
                      side: const BorderSide(color: Color(0xFFFCD34D)),
                      shape: const StadiumBorder(),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showReviewSheet(context, o),
                    ),
                  ],
                ),
                if (cancelled && o.cancelReason.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  CancellationNotice(reason: o.cancelReason),
                ],
                if (!cancelled) ...[
                  const SizedBox(height: 14),
                  OrderStageTrack(rawStatus: o.rawStatus),
                ],
              ],
            ),
          ),
          _Card(child: OrderMaterial(order: o, onCall: _call)),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OrderValuePanel(order: o),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => showPaymentStatusSheet(context, o),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: WebColors.safety700,
                    backgroundColor: WebColors.safety50,
                    side: const BorderSide(color: WebColors.safety200),
                  ),
                  icon: const Icon(Icons.credit_card_rounded, size: 16),
                  label: const Text('Payment Status & Receipts'),
                ),
                if (o.receipt.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => openReceipt(context, o.receipt),
                    icon: const Icon(Icons.receipt_long_rounded, size: 16, color: WebColors.safety600),
                    label: const Text('View Receipt'),
                  ),
                ],
                const SizedBox(height: 8),
                if (isPendingStatus(o.rawStatus))
                  OutlinedButton.icon(
                    onPressed: () => _cancel(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _rose,
                      backgroundColor: const Color(0xFFFFF1F2),
                      side: const BorderSide(color: Color(0xFFFDA4AF)),
                    ),
                    icon: const Icon(Icons.cancel_outlined, size: 16),
                    label: const Text('Cancel Order'),
                  )
                else if (cancelled)
                  const _Note(
                    text: 'Order Cancelled',
                    fg: _rose,
                    bg: Color(0xFFFFF1F2),
                    border: Color(0xFFFECDD3),
                  )
                else if (delivered)
                  const _Note(
                    icon: Icons.check_circle_rounded,
                    text: 'Delivered • Standard No-Return Policy',
                    fg: Color(0xFF065F46),
                    bg: Color(0xFFECFDF5),
                    border: Color(0xFFA7F3D0),
                  )
                else if (isConfirmedStatus(o.rawStatus))
                  const _Note(
                    icon: Icons.check_circle_rounded,
                    text: 'Order Confirmed • Processing Allocation',
                    fg: Color(0xFF1E40AF),
                    bg: Color(0xFFEFF6FF),
                    border: Color(0xFFBFDBFE),
                  )
                else
                  const _Note(
                    icon: Icons.local_shipping_outlined,
                    text: 'In Dispatch / Delivery • Locked',
                    fg: WebColors.slate700,
                    bg: WebColors.slate50,
                    border: WebColors.slate200,
                  ),
                if (delivered) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => showReviewSheet(context, o),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF92400E),
                      backgroundColor: const Color(0xFFFFFBEB),
                      side: const BorderSide(color: Color(0xFFFCD34D)),
                    ),
                    icon: const Icon(Icons.star_rounded, size: 16, color: rateStarColor),
                    label: const Text('Rate Vendor & Delivery'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _rose = Color(0xFFBE123C);

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.fg, required this.bg, required this.border, this.icon});

  final String text;
  final Color fg;
  final Color bg;
  final Color border;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: border)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 6)],
          Flexible(
            child: Text(text,
                textAlign: TextAlign.center, style: AppFonts.body(size: 12, weight: FontWeight.w600, color: fg)),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebColors.slate200),
      ),
      child: child,
    );
  }
}
