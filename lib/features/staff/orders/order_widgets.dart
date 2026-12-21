import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/order.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../permissions.dart';
import '../staff_nav.dart';
import '../widgets/chart_kit.dart' as kit;
import '../widgets/staff_widgets.dart';

/// Role flags the order pages use on the web (Orders.jsx / PackingDispatch.jsx):
/// super admin (also a plain "admin" role), dispatch manager and vendor logins.
class OrderRoles {
  OrderRoles._(this.permissions, this.roleKey, this.designation, this.vendorId, this.userName);

  factory OrderRoles.of(BuildContext context) {
    final user = context.read<AuthController>().user;
    return OrderRoles._(
      staffPermissions(context, listen: false),
      user?.roleKey ?? '',
      user?.designation ?? '',
      user == null ? '' : '${user.raw['vendorId'] ?? ''}',
      user?.fullName ?? 'Staff',
    );
  }

  final Permissions permissions;
  final String roleKey;
  final String designation;
  final String vendorId;
  final String userName;

  bool get isSuperAdmin => permissions.isSuperAdmin || roleKey == 'superadmin' || roleKey == 'admin';
  bool get isDispatch => !isSuperAdmin && roleKey.contains('dispatch');
  bool get isVendor =>
      !isSuperAdmin &&
      (roleKey.contains('vendor') ||
          designation.toLowerCase() == 'vendor' ||
          (vendorId.isNotEmpty && vendorId != 'null'));

  bool get canUpdateOrders => permissions.canUpdate(ModuleKeys.orders, 'orders-list');
  bool get canDeleteOrders => permissions.canDelete(ModuleKeys.orders, 'orders-list');
  bool get canCreateDispatch => permissions.canCreate(ModuleKeys.orders, 'orders-dispatch');
  bool get canUpdateDispatch => permissions.canUpdate(ModuleKeys.orders, 'orders-dispatch');
  bool get canDeleteDispatch => permissions.canDelete(ModuleKeys.orders, 'orders-dispatch');
  bool get canCreatePayment => permissions.canCreate(ModuleKeys.payments, 'payments');
  bool get canUpdatePayment => permissions.canUpdate(ModuleKeys.payments, 'payments');
  bool get canDeletePayment => permissions.canDelete(ModuleKeys.payments, 'payments');
}

Future<void> callPhone(String phone) async {
  final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.isEmpty) return;
  await launchUrl(Uri(scheme: 'tel', path: digits));
}

/// Opens an uploaded receipt / proof file in an external viewer.
Future<void> openFileUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    showSnack(context, 'This file cannot be opened.');
    return;
  }
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showSnack(context, 'Could not open the file.');
}

bool looksLikeImage(String url) =>
    url.startsWith('data:image') ||
    RegExp(r'\.(png|jpe?g|webp|gif|bmp|avif)(\?|$)', caseSensitive: false).hasMatch(url);

class OrderStatusPill extends StatelessWidget {
  const OrderStatusPill(this.status, {super.key, this.dense = true});
  final String status;
  final bool dense;

  @override
  Widget build(BuildContext context) =>
      StatusBadge(label: OrderStatus.staffLabel(status), tone: OrderStatus.tone(status), dense: dense);
}

/// Label ··· amount row used in money summaries.
class MoneyLine extends StatelessWidget {
  const MoneyLine(this.label, this.value, {super.key, this.bold = false, this.color});
  final String label;
  final num value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppFonts.panel(
                size: 13.5,
                weight: bold ? FontWeight.w700 : FontWeight.w400,
                color: c.textSecondary,
              ),
            ),
          ),
          Text(
            Fmt.inr(value),
            style: AppFonts.panel(
              size: bold ? 15 : 13.5,
              weight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color ?? c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small stat block (value over label) used inside cards.
/// The web's "Product Details" button (eye icon, opens the order's items),
/// as a compact tinted button that fits on a card row.
class ProductDetailsButton extends StatelessWidget {
  const ProductDetailsButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: c.action,
        backgroundColor: c.action.withValues(alpha: c.isDark ? 0.16 : 0.08),
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: c.action.withValues(alpha: 0.3)),
        ),
      ),
      icon: const Icon(Icons.visibility_outlined, size: 15),
      label: Text('Product Details', style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.action)),
    );
  }
}

class MiniStat extends StatelessWidget {
  const MiniStat({super.key, required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: color ?? c.textPrimary),
          ),
        ),
      ],
    );
  }
}

/// Coloured info / warning banner.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.color,
    required this.icon,
    required this.title,
    this.message,
    this.trailing,
  });
  final Color color;
  final IconData icon;
  final String title;
  final String? message;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: color),
                ),
                if (message != null && message!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(message!, style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Six-stage journey (OrderDetail.jsx "Dispatch Manager & Order Tracking Journey").
class StageTracker extends StatelessWidget {
  const StageTracker({super.key, required this.status, this.index});
  final String status;

  /// The current stage (0-5); defaults to the pipeline position of [status].
  final int? index;

  static const titles = [
    'Order Registered',
    'Inventory Confirmed',
    'Staged at Bay',
    'Departed Hub',
    'Out for Delivery',
    'Handover Complete',
  ];
  static const subtitles = [
    'Central Dispatch Hub',
    'Picking & Allocation',
    'Loaded into Vehicle',
    'In Transit En Route',
    'Final Destination Leg',
    'Signed by Customer',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final idx = index ?? OrderStatus.stepIndex(status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < titles.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 28,
                  child: Column(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < idx ? c.success : (i == idx ? c.action : c.bgMuted),
                          border: i == idx ? Border.all(color: c.actionBorder, width: 3) : null,
                        ),
                        child: i < idx
                            ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                            : Text(
                                '${i + 1}',
                                style: AppFonts.panel(
                                  size: 11,
                                  weight: FontWeight.w700,
                                  color: i == idx ? Colors.white : c.textSubtle,
                                ),
                              ),
                      ),
                      if (i < titles.length - 1)
                        Expanded(child: Container(width: 2, color: i < idx ? c.success : c.border)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titles[i],
                          style: AppFonts.panel(
                            size: 13.5,
                            weight: i == idx ? FontWeight.w700 : FontWeight.w500,
                            color: i <= idx ? c.textPrimary : c.textSubtle,
                          ),
                        ),
                        Text(subtitles[i], style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Stage config of OrderTracking.jsx's "GPS Live Route Progress".
class TrackingStage {
  const TrackingStage(
    this.step,
    this.percent,
    this.label,
    this.sublabel,
    this.type,
    this.badge,
    this.color,
    this.icon,
  );
  final int step;
  final int percent;
  final String label;
  final String sublabel;
  final String type;
  final String badge;
  final Color color;
  final IconData icon;

  bool get isLive => type == 'live';

  static TrackingStage of(String status) => switch (OrderStatus.normalize(status)) {
    OrderStatus.pending => const TrackingStage(
      1,
      16,
      'Order Logged',
      'Hub Staging Bay',
      'standby',
      'HUB QUEUE',
      Color(0xFFF59E0B),
      Icons.schedule_rounded,
    ),
    OrderStatus.confirmed => const TrackingStage(
      2,
      33,
      'Confirmed',
      'Picking & Allocation',
      'standby',
      'PACKING',
      Color(0xFF3B82F6),
      Icons.check_circle_outline,
    ),
    OrderStatus.moveToDispatch => const TrackingStage(
      3,
      50,
      'Staged for Loading',
      'Bay 3 • Assigned to Fleet',
      'active',
      'STAGED',
      Color(0xFF8B5CF6),
      Icons.directions_car_outlined,
    ),
    OrderStatus.dispatched => const TrackingStage(
      4,
      68,
      'In Transit',
      'Express Highway Corridor',
      'live',
      'LIVE GPS',
      Color(0xFFEA580C),
      Icons.local_shipping_outlined,
    ),
    OrderStatus.outForDelivery => const TrackingStage(
      5,
      85,
      'Out for Delivery',
      'Final Mile (< 5 km)',
      'live',
      'LIVE GPS',
      Color(0xFF0284C7),
      Icons.explore_outlined,
    ),
    OrderStatus.cancelled => const TrackingStage(
      0,
      0,
      'Cancelled',
      'Order Cancelled',
      'cancelled',
      'CANCELLED',
      Color(0xFFEF4444),
      Icons.block_rounded,
    ),
    OrderStatus.delivered => const TrackingStage(
      6,
      100,
      'Delivered',
      'Destination Reached',
      'delivered',
      'ARRIVED',
      Color(0xFF16A34A),
      Icons.check_circle_rounded,
    ),
    // OrderTracking.jsx treats unknown statuses (e.g. "In Transit", "New") as Pending.
    _ => const TrackingStage(
      1,
      16,
      'Order Logged',
      'Hub Staging Bay',
      'standby',
      'HUB QUEUE',
      Color(0xFFF59E0B),
      Icons.schedule_rounded,
    ),
  };
}

/// Hub → site road bar with the vehicle marker (OrderTracking.jsx).
class RouteProgress extends StatelessWidget {
  const RouteProgress({super.key, required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = TrackingStage.of(status);
    final delivered = s.type == 'delivered';
    final cancelled = s.type == 'cancelled';
    final pct = s.percent / 100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                cancelled ? 'Cancelled' : 'Step ${s.step}/6 • ${s.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textPrimary),
              ),
            ),
            if (s.isLive) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
            ],
            Text(
              s.isLive ? 'LIVE' : (delivered ? '✓ ARRIVED' : s.badge),
              style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: s.color),
            ),
            const SizedBox(width: 8),
            Text(
              '${s.percent}%',
              style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: c.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 26,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final markerX = (w * pct.clamp(0.06, 0.94)) - 12;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 9,
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(99)),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 9,
                    child: Container(
                      width: w * pct,
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        color: delivered ? const Color(0xFF16A34A) : null,
                        gradient: delivered
                            ? null
                            : const LinearGradient(
                                colors: [Color(0xFF3B82F6), Color(0xFFEA580C), Color(0xFFF97316)],
                              ),
                      ),
                    ),
                  ),
                  if (!cancelled)
                    Positioned(
                      left: markerX,
                      top: 1,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: s.color,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.bgCard, width: 2),
                          boxShadow: [
                            if (s.isLive)
                              BoxShadow(
                                color: s.color.withValues(alpha: 0.4),
                                blurRadius: 8,
                                spreadRadius: 2,
                              ),
                          ],
                        ),
                        child: Icon(s.icon, size: 13, color: Colors.white),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Icon(Icons.storefront_outlined, size: 13, color: c.textMuted),
            const SizedBox(width: 3),
            Text('Hub', style: AppFonts.panel(size: 11, color: c.textMuted)),
            Expanded(
              child: Text(
                s.sublabel,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(
                  size: 11,
                  weight: FontWeight.w600,
                  color: s.isLive ? s.color : c.textMuted,
                ),
              ),
            ),
            Text('Site', style: AppFonts.panel(size: 11, color: c.textMuted)),
            const SizedBox(width: 3),
            Icon(Icons.place_outlined, size: 13, color: c.textMuted),
          ],
        ),
      ],
    );
  }
}

class ChartSlice {
  const ChartSlice(this.label, this.value, this.color);
  final String label;
  final num value;
  final Color color;
}

/// Donut of the [slices] above 0 (the chart kit's interactive donut): tapping
/// or hovering a slice lifts it and shows its value, name and share in the
/// centre, which otherwise shows [centerValue] / [centerLabel].
class DonutChart extends StatelessWidget {
  const DonutChart({super.key, required this.slices, this.size = 150, this.centerLabel, this.centerValue});
  final List<ChartSlice> slices;
  final double size;
  final String? centerLabel;
  final String? centerValue;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return kit.InteractiveDonut(
      size: size,
      thickness: size * 0.16,
      track: c.bgMuted,
      slices: [
        for (final s in slices)
          if (s.value > 0) kit.ChartSlice(s.label, s.value, s.color),
      ],
      center: centerValue == null && centerLabel == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (centerValue != null)
                  Text(
                    centerValue!,
                    style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: c.textPrimary),
                  ),
                if (centerLabel != null) Text(centerLabel!, style: AppFonts.panel(size: 11, color: c.textMuted)),
              ],
            ),
    );
  }
}

/// Legend entry: colour dot, label and value.
class LegendRow extends StatelessWidget {
  const LegendRow({super.key, required this.color, required this.label, required this.value});
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
          ),
          Text(
            value,
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
        ],
      ),
    );
  }
}

/// Horizontal progress row ("Delivered 4 (40%)"). Tapping (or hovering) it
/// shows the label with the count and its share of [total].
class ProgressRow extends StatelessWidget {
  const ProgressRow({
    super.key,
    required this.label,
    required this.value,
    required this.total,
    required this.color,
    this.icon,
    this.valueText,
  });
  final String label;
  final num value;
  final num total;
  final Color color;
  final IconData? icon;
  final String? valueText;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final frac = total <= 0 ? 0.0 : (value / total).clamp(0, 1).toDouble();
    final countShare = '${Fmt.number(value)} (${(frac * 100).round()}%)';
    return kit.ChartTip(
      title: label,
      rows: [kit.ChartTipRow(countShare, color: color)],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 6)],
                Expanded(
                  child: Text(
                    label,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w500, color: c.textPrimary),
                  ),
                ),
                Text(
                  valueText ?? countShare,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: frac,
                minHeight: 8,
                backgroundColor: c.bgMuted,
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thumbnail of a proof / receipt image; tap for a full-screen preview.
class ProofThumb extends StatelessWidget {
  const ProofThumb({super.key, required this.url, this.size = 56});
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (!looksLikeImage(url)) {
      return OutlinedButton.icon(
        onPressed: () => openFileUrl(context, url),
        icon: const Icon(Icons.description_outlined, size: 18),
        label: const Text('Open file'),
      );
    }
    return InkWell(
      onTap: () => showImagePreview(context, url),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.border),
        ),
        child: AppNetworkImage(url, fit: BoxFit.cover),
      ),
    );
  }
}

Future<void> showImagePreview(BuildContext context, String url) => showDialog<void>(
  context: context,
  builder: (ctx) => Dialog(
    insetPadding: const EdgeInsets.all(14),
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: InteractiveViewer(child: AppNetworkImage(url, fit: BoxFit.contain)),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (url.startsWith('http'))
              TextButton.icon(
                onPressed: () => openFileUrl(ctx, url),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Open original'),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ],
    ),
  ),
);

/// Chip that opens a date-range picker; long-press / ✕ clears it.
class DateRangeChip extends StatelessWidget {
  const DateRangeChip({super.key, required this.range, required this.onChanged, this.label = 'Date range'});
  final DateTimeRange? range;
  final ValueChanged<DateTimeRange?> onChanged;

  /// Text shown while no range is picked.
  final String label;

  @override
  Widget build(BuildContext context) {
    final r = range;
    final text = r == null ? label : '${Fmt.date(r.start)} – ${Fmt.date(r.end)}';
    return InputChip(
      // No checkmark: Material draws it over the avatar and hides the icon.
      showCheckmark: false,
      avatar: Icon(Icons.date_range_rounded, size: 18, color: r != null ? context.panel.action : null),
      label: Text(text),
      selected: r != null,
      onPressed: () async {
        final now = DateTime.now();
        final res = await showCompactDateRangePicker(
          context,
          firstDate: DateTime(now.year - 5),
          lastDate: DateTime(now.year + 1, 12, 31),
          initialRange: r,
        );
        if (res != null) onChanged(res.cleared ? null : res.range);
      },
      onDeleted: r == null ? null : () => onChanged(null),
    );
  }
}

/// True when [d] falls inside [range] (whole days, inclusive).
bool inRange(DateTime? d, DateTimeRange? range) {
  if (range == null) return true;
  if (d == null) return false;
  final from = DateTime(range.start.year, range.start.month, range.start.day);
  final to = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59, 999);
  return !d.isBefore(from) && !d.isAfter(to);
}

/// Segmented pill selector (tabs inside a page).
class SegmentTabs extends StatelessWidget {
  const SegmentTabs({super.key, required this.options, required this.selected, required this.onSelected});
  final Map<String, String> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final e in options.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(e.value),
                selected: selected == e.key,
                onSelected: (_) => onSelected(e.key),
                selectedColor: c.actionSoft,
                showCheckmark: false,
                labelStyle: AppFonts.panel(
                  size: 12.5,
                  weight: selected == e.key ? FontWeight.w700 : FontWeight.w500,
                  color: selected == e.key ? c.action : c.textSecondary,
                ),
                side: BorderSide(color: selected == e.key ? c.actionBorder : c.border),
              ),
            ),
        ],
      ),
    );
  }
}

/// Header tag shown under the app bar for scoped roles.
class ScopeTag extends StatelessWidget {
  const ScopeTag({super.key, required this.roles});
  final OrderRoles roles;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final (text, color) = roles.isSuperAdmin
        ? ('Superadmin: All Orders', c.danger)
        : roles.isDispatch
        ? ('Dispatch Manager: Move-to-Dispatch Orders', c.info)
        : roles.isVendor
        ? ('Vendor Portal: Assigned Orders Only', c.action)
        : ('', c.textMuted);
    if (text.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: Pill(text, color: color, dense: true),
    );
  }
}
