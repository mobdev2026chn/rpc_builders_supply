import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/order.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_logic.dart' show jsString, jsTruthy;
import 'order_widgets.dart';
import 'orders_repository.dart';

/// Order Flow Architecture — web Z1e: the RFQ → order → dispatch → delivery
/// pipeline with live counts per stage.
class OrderFlowScreen extends StatefulWidget {
  const OrderFlowScreen({super.key});

  @override
  State<OrderFlowScreen> createState() => _OrderFlowScreenState();
}

class _FlowData {
  _FlowData(this.orders, this.rfqs);
  final List<Order> orders;
  final int rfqs;

  // Web Z1e: `status: e.status || 'Pending'`, then lower-cased and trimmed.
  int _count(bool Function(String s) test) => orders
      .where((o) => test((jsTruthy(o.raw['status']) ? jsString(o.raw['status']) : 'Pending').toLowerCase().trim()))
      .length;

  int get pending => _count((s) => s == 'pending' || s == 'new');
  int get confirmed => _count((s) => s == 'confirmed');
  int get moveToDispatch => _count((s) => s.contains('move to dispatch') || s.contains('moved to dispatch'));
  int get dispatched => _count((s) => s == 'dispatched' || s == 'dispatch queue' || s == 'in transit');
  int get outForDelivery => _count((s) => s == 'out for delivery');
  int get delivered => _count((s) => s == 'delivered' || s == 'delivery');
}

class _OrderFlowScreenState extends State<OrderFlowScreen> {
  String _section = 'all';

  static const _sections = {
    'all': 'All',
    'rfq': '1. RFQ',
    'order_mgmt': '2. Orders',
    'dispatch': '3. Dispatch',
    'delivery': '4. Delivery',
  };

  Future<_FlowData> _load() async {
    final repo = OrdersRepository.of(context);
    final orders = await repo.orders();
    var rfqs = 0; // the web counts an empty list when GET /leads fails.
    try {
      rfqs = await repo.leadCount();
    } catch (_) {}
    return _FlowData(orders, rfqs);
  }

  bool _show(String id) => _section == 'all' || _section == id;

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.orders,
      submodule: 'orders-flow',
      title: 'Order Flow',
      child: AsyncBuilder<_FlowData>(
        load: _load,
        frame: (child) => Scaffold(
          appBar: AppBar(title: const LiveTitle(Text('Order Flow Architecture')), flexibleSpace: const AppBarSkyline()),
          body: child,
        ),
        builder: (context, data, reload) {
          final c = context.panel;
          final colors = _FlowColors(c);
          return Scaffold(
            appBar: AppBar(
              title: const LiveTitle(Text('Order Flow Architecture')),
              flexibleSpace: const AppBarSkyline(),
            ),
            body: RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
                children: [
                  Text(
                    'End-to-end pipeline: Customer RFQ → Approval → Order Management → Dispatch Manager → Delivery → Customer Review.',
                    style: AppFonts.panel(size: 12.5, color: c.textMuted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Pill('Live Real-time Sync', color: c.success),
                      Pill('Total Orders: ${data.orders.length}', color: c.action),
                      Pill('RFQs: ${data.rfqs}', color: c.info),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SegmentTabs(
                    options: _sections,
                    selected: _section,
                    onSelected: (v) => setState(() => _section = v),
                  ),
                  if (_show('rfq')) ..._rfqSection(context, data, colors),
                  if (_show('order_mgmt')) ..._orderSection(context, data, colors),
                  if (_show('dispatch')) ..._dispatchSection(context, data, colors),
                  if (_show('delivery')) ..._deliverySection(context, data, colors),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _rfqSection(BuildContext context, _FlowData d, _FlowColors k) => [
    _SectionHeader(
      badge: '01',
      color: k.brand,
      title: 'Customer RFQ Intake & Approval',
      link: 'Open RFQs',
      onLink: () => context.push('/staff/leads'),
    ),
    _StageCard(
      icon: Icons.public_rounded,
      color: k.brand,
      title: 'Customer Submits RFQ',
      body:
          'Customer visits website and submits a Request for Quotation with material specifications, quantity and delivery location.',
      footer: '${d.rfqs} Total RFQs Captured',
    ),
    _StageCard(
      icon: Icons.description_outlined,
      color: k.pending,
      title: 'Admin Reviews RFQ',
      body:
          'Admin / Sales Executive validates the enquiry, checks inventory, verifies pricing and confirms logistical feasibility.',
      footer: 'Awaiting Admin Decision',
    ),
    _StageCard(
      icon: Icons.bolt_rounded,
      color: k.confirmed,
      title: 'Three Decision Actions',
      body: 'Admin chooses one of three definitive outcomes for each incoming customer RFQ.',
      chips: [
        ('Accept & Convert to Order', k.delivered),
        ('Decline RFQ', k.pending),
        ('Delete Entry', k.danger),
      ],
    ),
    const _Connector('RFQ Decision Branches'),
    _StageCard(
      icon: Icons.check_circle_outline,
      color: k.delivered,
      title: 'ACCEPT',
      body:
          'RFQ is approved and converted into an official Sales Order. Moves seamlessly forward to Order Management.',
      chips: [('Moves to Order Management', k.delivered)],
    ),
    _StageCard(
      icon: Icons.cancel_outlined,
      color: k.pending,
      title: 'DECLINE',
      body:
          'RFQ is rejected (unserviceable area, out of scope, or pricing mismatch). Archived for sales audit & demand analytics.',
      chips: [('Archived RFQ (No Order Created)', k.pending)],
    ),
    _StageCard(
      icon: Icons.delete_outline_rounded,
      color: k.danger,
      title: 'DELETE',
      body:
          'RFQ is permanently purged from the system (spam, duplicate submissions, or internal test records).',
      chips: [('Permanent Record Removal', k.danger)],
    ),
  ];

  List<Widget> _orderSection(BuildContext context, _FlowData d, _FlowColors k) => [
    _SectionHeader(
      badge: '02',
      color: k.confirmed,
      title: 'Order Management & Sequential Progression Flow',
      link: 'Orders (${d.orders.length})',
      onLink: () => context.push('/staff/orders'),
    ),
    _StageCard(
      icon: Icons.schedule_rounded,
      color: k.pending,
      title: '1. Pending',
      tag: 'CUSTOMER CAN CANCEL',
      body:
          'Order is created awaiting admin verification. Customer has exclusive self-service cancellation access directly from the website.',
      footer: '${d.pending} Orders in Pending Bay',
      live: true,
    ),
    _StageCard(
      icon: Icons.check_circle_outline,
      color: k.confirmed,
      title: '2. Confirmed',
      tag: 'CUSTOMER LOCKED',
      tagColor: k.danger,
      body:
          'Order is confirmed by Management. Customer cancellation is permanently locked. Only Superadmin can cancel if needed.',
      footer: '${d.confirmed} Orders Confirmed',
      live: true,
    ),
    _StageCard(
      icon: Icons.directions_car_outlined,
      color: k.dispatch,
      title: '3. Move to Dispatch',
      tag: 'DISPATCH DOCK',
      body:
          'Pushes the confirmed order into the Dispatch Manager queue. Material packing begins and vehicle/driver allocation is initiated.',
      footer: 'Transferred to Dispatch (${d.moveToDispatch})',
      live: true,
    ),
    Padding(
      padding: const EdgeInsets.only(top: 4),
      child: NoticeBanner(
        color: k.pending,
        icon: Icons.rule_rounded,
        title: 'Strict Order Flow & Cancellation Policy Rules',
        message:
            '• Strict Sequence Enforced: Pending (1) → Confirmed (2) → Move to Dispatch (3) → Dispatched (4) → '
            'Out for Delivery (5) → Delivered (6). Skipping stages is blocked in both UI & API.\n'
            '• Cancellation Authority: Customers can cancel only while status is Pending. Once moved past Pending, customer cancellation is '
            'locked. Superadmin holds exclusive '
            'authority to cancel prior to final delivery.\n'
            '• Out for Delivery Guard: Orders can never move to "Out for Delivery" before "Dispatched".',
      ),
    ),
  ];

  List<Widget> _dispatchSection(BuildContext context, _FlowData d, _FlowColors k) => [
    _SectionHeader(
      badge: '03',
      color: k.dispatched,
      title: 'Dispatch Manager, GPS & Vendor Negotiation',
      link: 'Dispatch',
      onLink: () => context.push('/staff/orders/dispatch'),
    ),
    GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.25,
      children: [
        _MiniStage(
          icon: Icons.local_shipping_outlined,
          color: k.brand,
          title: '1. Receives Order',
          body: 'Dispatch Manager claims order from Pending Queue',
        ),
        _MiniStage(
          icon: Icons.place_outlined,
          color: k.confirmed,
          title: '2. Live GPS & KM',
          body: 'Live GPS from address · Tamil Nadu matrix distance',
        ),
        _MiniStage(
          icon: Icons.schedule_rounded,
          color: k.dispatch,
          title: '3. Dispatched (4)',
          body: 'Carrier leaves dock (${d.dispatched} in transit)',
        ),
        _MiniStage(
          icon: Icons.handshake_outlined,
          color: k.brand,
          title: '4. Negotiation',
          body: 'Competitive vendor quotes & vehicle allocation',
        ),
      ],
    ),
    const _Connector('Upon Carrier Departure & Dispatch Confirmation'),
    _StageCard(
      icon: Icons.explore_outlined,
      color: k.dispatched,
      title: '5. Out for Delivery',
      tag: 'REQUIRES DISPATCHED FIRST',
      body:
          'Carrier vehicle is on the final road corridor to the customer site (< 5 KM remaining). Real-time GPS coordinates are streaming.',
      footer: '${d.outForDelivery} Orders Out for Delivery',
      live: true,
    ),
    _StageCard(
      icon: Icons.public_rounded,
      color: k.brand,
      title: 'Customer Website — Instant Live Status Sync',
      body:
          "Every status update is instantly broadcast via WebSockets to the customer's portal under My Orders with real-time stage tracking.",
      chips: [
        ('1. Pending', k.pending),
        ('2. Confirmed', k.confirmed),
        ('3. Move to Dispatch', k.dispatch),
        ('4. Dispatched', k.dispatched),
        ('5. Out for Delivery', k.dispatched),
        ('6. Delivered', k.delivered),
      ],
    ),
  ];

  List<Widget> _deliverySection(BuildContext context, _FlowData d, _FlowColors k) => [
    _SectionHeader(badge: '04', color: k.delivered, title: 'Delivery Handover, Ratings & No Return Policy'),
    _StageCard(
      icon: Icons.task_alt_rounded,
      color: k.delivered,
      title: '6. Delivered (Final Stage)',
      body:
          'Vendor confirms successful material handover at site. Order status is marked Delivered. The order is permanently sealed and completed.',
      footer: '${d.delivered} Orders Successfully Delivered',
      live: true,
    ),
    _StageCard(
      icon: Icons.star_outline_rounded,
      color: k.rating,
      title: 'Customer Review & Ratings',
      body:
          'Upon delivery, customer opens the review dialog on the website to rate delivery service, driver conduct, and material condition.',
      chips: [('Rate Product / Material Quality', k.rating), ('Rate Delivery Vendor & Fleet', k.rating)],
    ),
    _StageCard(
      icon: Icons.verified_user_outlined,
      color: k.danger,
      title: 'NO RETURN POLICY',
      body:
          'Once an order is marked Delivered, returns or cancellations are strictly prohibited. All construction deliveries are final upon physical handover.',
      chips: [('Sealed • No Returns After Handover', k.danger)],
    ),
    const SizedBox(height: 8),
    NoticeBanner(
      color: k.delivered,
      icon: Icons.verified_rounded,
      title: 'Order Lifecycle Complete — Delivered & Verified under No-Return Policy',
    ),
  ];
}

class _FlowColors {
  _FlowColors(PanelColors c) : dark = c.isDark;
  final bool dark;
  Color get brand => const Color(0xFFEA580C);
  Color get pending => const Color(0xFFD97706);
  Color get confirmed => const Color(0xFF2563EB);
  Color get dispatch => const Color(0xFF7C3AED);
  Color get dispatched => const Color(0xFF0284C7);
  Color get delivered => const Color(0xFF059669);
  Color get danger => const Color(0xFFDC2626);
  Color get rating => const Color(0xFFCA8A04);
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.badge,
    required this.color,
    required this.title,
    this.link,
    this.onLink,
  });
  final String badge;
  final Color color;
  final String title;
  final String? link;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 20, 0, 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
            child: Text(
              badge,
              style: AppFonts.panel(size: 13, weight: FontWeight.w800, color: Colors.white),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
          if (link != null) TextButton(onPressed: onLink, child: Text(link!)),
        ],
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.footer,
    this.tag,
    this.tagColor,
    this.chips = const [],
    this.live = false,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final String? footer;
  final String? tag;
  final Color? tagColor;
  final List<(String, Color)> chips;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PanelCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 19, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                if (tag != null) Pill(tag!, color: tagColor ?? color, dense: true),
              ],
            ),
            const SizedBox(height: 8),
            Text(body, style: AppFonts.panel(size: 12.5, height: 1.45, color: c.textSecondary)),
            if (chips.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final (t, col) in chips) Pill(t, color: col, dense: true)],
              ),
            ],
            if (footer != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: c.isDark ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    if (live) ...[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        footer!,
                        style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: color),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniStage extends StatelessWidget {
  const _MiniStage({required this.icon, required this.color, required this.title, required this.body});
  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 11, color: c.textMuted),
          ),
        ],
      ),
    );
  }
}

class _Connector extends StatelessWidget {
  const _Connector(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_downward_rounded, size: 15, color: c.textMuted),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
