import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../data/models/app_user.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/staff_models.dart';
import '../../../state/auth_controller.dart';
import '../../../state/notification_center.dart';
import '../../../state/theme_controller.dart';
import '../../../widgets/brand.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../../../widgets/theme_reveal.dart';
import '../demo_scope.dart';
import '../permissions.dart';
import '../staff_nav.dart';

/// Permissions of the signed-in staff user (rebuilt when the profile changes).
Permissions staffPermissions(BuildContext context, {bool listen = true}) {
  final auth = listen ? context.watch<AuthController>() : context.read<AuthController>();
  return Permissions.of(auth.user ?? AppUser.signedOut(SessionType.staff));
}

/// Card styled like the panel's `.card` (white / navy, soft border).
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    this.onTap,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Material(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderCard),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class PanelSectionTitle extends StatelessWidget {
  const PanelSectionTitle(
    this.title, {
    super.key,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(2, 18, 2, 10),
  });
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(color: c.action, borderRadius: BorderRadius.circular(4)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: AppFonts.panel(size: 15.5, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Compact KPI tile used on the dashboards.
class KpiTile extends StatelessWidget {
  const KpiTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppFonts.panel(
                      size: 16.5,
                      weight: FontWeight.w800,
                      color: c.textPrimary,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 11, weight: FontWeight.w500, color: c.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Coloured pill (lead stage, RFQ status, vendor status…).
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.color, this.dense = false});
  final String label;
  final Color color;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final dark = context.panel.isDark;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 7 : 9, vertical: dense ? 2 : 3.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppFonts.panel(size: dense ? 10.5 : 11.5, weight: FontWeight.w600, color: color),
      ),
    );
  }
}

/// Label / value line for detail screens.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.icon, this.onTap});
  final String label;
  final String value;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[Icon(icon, size: 17, color: c.textMuted), const SizedBox(width: 10)],
            SizedBox(
              width: 112,
              child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ),
            Expanded(
              child: Text(
                value.isEmpty ? '—' : value,
                style: AppFonts.panel(
                  size: 13.5,
                  weight: FontWeight.w500,
                  color: onTap != null ? c.primary : c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Search box used at the top of list screens.
class PanelSearchField extends StatefulWidget {
  const PanelSearchField({
    super.key,
    required this.onChanged,
    this.hint = 'Search…',
    this.debounce = const Duration(milliseconds: 350),
  });
  final ValueChanged<String> onChanged;
  final String hint;
  final Duration debounce;

  @override
  State<PanelSearchField> createState() => _PanelSearchFieldState();
}

class _PanelSearchFieldState extends State<PanelSearchField> {
  final _controller = TextEditingController();
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: widget.hint,
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _controller.clear();
                  setState(() {});
                  widget.onChanged('');
                },
              ),
      ),
      onChanged: (v) {
        setState(() {});
        _timer?.cancel();
        _timer = Timer(widget.debounce, () => widget.onChanged(v.trim()));
      },
      onSubmitted: (v) {
        _timer?.cancel();
        widget.onChanged(v.trim());
      },
    );
  }
}

/// Shows [child] only when the user may view `module[/submodule]`;
/// otherwise an access-denied message (same rule as the web route guards).
class RequireAccess extends StatelessWidget {
  const RequireAccess({
    super.key,
    required this.module,
    this.submodule,
    required this.title,
    required this.child,
  });
  final String module;
  final String? submodule;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    if (p.hasAccess(module, submodule)) return child;
    return Scaffold(
      appBar: EmbeddedDashboard.of(context)
          ? null
          : AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
      body: const MessageView(
        icon: Icons.lock_outline_rounded,
        title: 'Access restricted',
        message: 'Your role does not include this module. Contact your administrator if you need access.',
      ),
    );
  }
}

/// Marks a module dashboard shown under the staff Dashboard's picker. There
/// the screen leaves out its own app bar — the Dashboard's bar (with the
/// bell) and the picker (with the module's name) are already above it, and
/// pull-to-refresh reloads it — so the page has one bar, not two.
class EmbeddedDashboard extends InheritedWidget {
  const EmbeddedDashboard({super.key, required super.child});

  /// Whether [context] is a module dashboard inside the Dashboard's picker.
  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<EmbeddedDashboard>() != null;

  @override
  bool updateShouldNotify(EmbeddedDashboard oldWidget) => false;
}

/// A dashboard filter as one full-width field: icon, a fixed-width label
/// ("Date", "Module"), the chosen value and a chevron — stacked fields line
/// up. Highlighted while a non-default choice is applied.
class DashboardFilterField extends StatelessWidget {
  const DashboardFilterField({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final accent = active ? c.action : c.textMuted;
    return Material(
      color: active ? c.actionSoft : c.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: active ? c.actionBorder : c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Icon(icon, size: 17, color: accent),
              const SizedBox(width: 10),
              SizedBox(
                width: 54,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: active ? c.action : c.textPrimary),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// One filter of a [DashboardFilterBar]. [label] ("Date", "Module") is its
/// tooltip and screen-reader name; the bar shows only the icon and value.
class DashboardFilter {
  const DashboardFilter({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  /// A non-default choice is applied: the segment is highlighted.
  final bool active;
}

/// A dashboard's filters on one line, each its own small card (icon, the
/// chosen value and a chevron) with a gap between. When every value fits,
/// each shows in full and the first card takes the spare room; on a narrower
/// screen they share the line in proportion to what each needs, and cut
/// their values short.
class DashboardFilterBar extends StatelessWidget {
  const DashboardFilterBar({super.key, required this.filters});
  final List<DashboardFilter> filters;

  /// Space between two cards.
  static const _gap = 8.0;

  /// A card's width besides its value: padding, icon, gaps and chevron.
  static const _chrome = 10.0 + 16 + 7 + 2 + 18 + 10;

  static TextStyle _valueStyle(Color color) => AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: color);

  /// The width [filter]'s segment needs to show its value in full.
  static double _need(DashboardFilter filter, BuildContext context) {
    // Measured as the Text draws it: merged into the inherited text style
    // (letter spacing and the like).
    final style = DefaultTextStyle.of(context).style.merge(_valueStyle(Colors.black));
    final painter = TextPainter(
      text: TextSpan(text: filter.value, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return _chrome + width.ceilToDouble() + 1;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final needs = [for (final f in filters) _need(f, context)];
        final room = box.maxWidth - _gap * (filters.length - 1);
        final fits = needs.fold<double>(0, (sum, n) => sum + n) <= room;
        Widget slot(int i) {
          final card = _card(context, filters[i]);
          if (!fits) return Expanded(flex: (needs[i] * 10).round(), child: card);
          return i == 0 ? Expanded(child: card) : SizedBox(width: needs[i], child: card);
        }

        return SizedBox(
          height: 42,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < filters.length; i++) ...[
                if (i > 0) const SizedBox(width: _gap),
                slot(i),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _card(BuildContext context, DashboardFilter f) {
    final c = context.panel;
    final accent = f.active ? c.action : c.textMuted;
    return Semantics(
      button: true,
      label: '${f.label}: ${f.value}',
      excludeSemantics: true,
      child: Tooltip(
        message: f.label,
        child: Material(
          color: f.active ? c.actionSoft : c.bgCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: f.active ? c.actionBorder : c.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: f.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(f.icon, size: 16, color: accent),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      f.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _valueStyle(f.active ? c.action : c.textPrimary),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// App-bar bell with the unread badge.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = context.select<NotificationCenter, int>((n) => n.unread);
    final c = context.panel;
    final label = unread > 99 ? '99+' : '$unread';
    return IconButton(
      tooltip: 'Notifications',
      onPressed: () => context.push('/staff/notifications'),
      padding: EdgeInsets.only(left: 8, right: unread > 0 ? 14 : 8),
      constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.notifications_none_rounded, size: 24),
          if (unread > 0)
            Positioned(
              top: -5,
              right: unread > 99 ? -12 : (unread > 9 ? -9 : -6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                decoration: BoxDecoration(
                  color: c.action,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: c.bgCard, width: 1.5),
                ),
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                alignment: Alignment.center,
                child: Text(
                  label,
                  style: AppFonts.panel(size: 9.5, weight: FontWeight.w700, color: Colors.white, height: 1.1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<ThemeController>().isDark;
    return IconButton(
      tooltip: dark ? 'Light mode' : 'Dark mode',
      constraints: const BoxConstraints(minWidth: 40, minHeight: 42),
      // The new theme spreads out from this button.
      onPressed: () => ThemeReveal.change(context, () => context.read<ThemeController>().toggle()),
      // Sun and moon spin into each other.
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        transitionBuilder: (child, animation) => RotationTransition(
          turns: Tween(begin: -0.5, end: 0.0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack)),
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, key: ValueKey(dark)),
      ),
    );
  }
}

class StaffAvatar extends StatelessWidget {
  const StaffAvatar({super.key, this.size = 34});
  final double size;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    final c = context.panel;
    final image = user?.profileImage ?? '';
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [c.action, c.actionActive]),
      ),
      child: image.isNotEmpty
          ? AppNetworkImage(image)
          : Center(
              child: Text(
                Fmt.initials(user?.fullName ?? ''),
                style: AppFonts.panel(size: size * 0.38, weight: FontWeight.w700, color: Colors.white),
              ),
            ),
    );
  }
}

/// Listens for live notifications and shows a toast while [child] is mounted.
class LiveNotificationToasts extends StatefulWidget {
  const LiveNotificationToasts({super.key, required this.child});
  final Widget child;

  @override
  State<LiveNotificationToasts> createState() => _LiveNotificationToastsState();
}

class _LiveNotificationToastsState extends State<LiveNotificationToasts> {
  StreamSubscription<AppNotification>? _sub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sub ??= context.read<NotificationCenter>().incoming.listen((n) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              n.message.isEmpty ? n.title : '${n.title}\n${n.message}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            action: SnackBarAction(label: 'View', onPressed: () => context.push('/staff/notifications')),
          ),
        );
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The sidebar entry the user opened last ('dashboard', 'profile', a module
/// key, or 'module/child' for a sub-menu), kept while the app runs so the
/// drawer can highlight it like the web sidebar's active item.
final ValueNotifier<String> staffNavSelection = ValueNotifier('dashboard');

/// Marks the sidebar entry of the page on top of [router]. A pushed page
/// counts: go_router keeps `currentConfiguration.uri` at the page below a
/// push, so the top page's own state is read instead.
void markStaffNavFromRouter(GoRouter router) {
  if (router.routerDelegate.currentConfiguration.isEmpty) return;
  final String path;
  try {
    path = router.state.uri.path;
  } catch (_) {
    return;
  }
  markStaffNavRoute(path);
}

/// Marks the sidebar entry of the page at [route], so the menu highlights the
/// page opened last however it was reached (menu, dashboard card, app-bar
/// icon, a link inside another page). A detail page marks the entry it sits
/// under (`/staff/settings/integrations/x` → System Settings). The dashboard
/// itself, unknown pages and modules hidden from the menu leave the mark as
/// it is. The app's router calls this (through
/// [markStaffNavFromRouter]) on every navigation.
void markStaffNavRoute(String route) {
  final soon = DemoScope.moduleOfComingSoon(route);
  if (soon != null) {
    staffNavSelection.value = soon;
    return;
  }
  final path = Uri.parse(route).path;
  if (path == '/staff/profile') {
    staffNavSelection.value = 'profile';
    return;
  }
  bool under(String entry) => path == entry || path.startsWith('$entry/');
  String? best;
  var bestLength = 0;
  for (final m in erpNavItems) {
    if (hiddenMenuModules.contains(m.key)) continue;
    final entries = m.children.isEmpty
        ? [(m.key, m.mobileRoute)]
        : [for (final child in m.children) ('${m.key}/${child.key}', child.mobileRoute)];
    for (final (id, entry) in entries) {
      if (entry == '/staff' || !under(entry)) continue;
      // The exact route, else the longest entry the page sits under.
      if (entry.length > bestLength) {
        best = id;
        bestLength = entry.length;
      }
    }
  }
  if (best != null) staffNavSelection.value = best;
}

/// Sidebar — permission-filtered and grouped exactly like AdminLayout.jsx.
/// The last opened entry is highlighted; when it sits below the fold the
/// drawer scrolls smoothly down to it and pulses the highlight.
class StaffDrawer extends StatefulWidget {
  const StaffDrawer({super.key});

  @override
  State<StaffDrawer> createState() => _StaffDrawerState();
}

class _StaffDrawerState extends State<StaffDrawer> with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _selectedKey = GlobalKey();
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    staffNavSelection.addListener(_selectionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
  }

  @override
  void dispose() {
    staffNavSelection.removeListener(_selectionChanged);
    _scroll.dispose();
    _pulse.dispose();
    super.dispose();
  }

  /// The menu can outlive the page it opens: its closing slide pauses while
  /// that page covers the dashboard, and on the way back this same menu opens
  /// again. So it follows the selection instead of reading it once.
  void _selectionChanged() {
    if (mounted) setState(() {});
  }

  /// Waits for the drawer's slide-in, scrolls to the selected entry when it is
  /// outside the visible list, then plays the highlight pulse.
  Future<void> _revealSelected() async {
    await Future<void>.delayed(const Duration(milliseconds: 260));
    if (!mounted) return;
    final tile = _selectedKey.currentContext;
    if (tile != null && tile.mounted && _scroll.hasClients) {
      final box = tile.findRenderObject() as RenderBox?;
      final viewport = _scroll.position.context.storageContext.findRenderObject() as RenderBox?;
      if (box != null && viewport != null && box.attached && viewport.attached) {
        final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
        final bottom = top + box.size.height;
        final visible = top >= 0 && bottom <= viewport.size.height;
        if (!visible) {
          await Scrollable.ensureVisible(
            tile,
            alignment: 0.45,
            duration: Duration(milliseconds: (380 + top.abs() * 0.35).clamp(450, 900).round()),
            curve: Curves.easeInOutCubic,
          );
        }
      }
    }
    if (mounted) _pulse.forward(from: 0);
  }

  /// Opens [route] from the menu. Going back from that page returns to the
  /// menu, not the bare dashboard: the drawer opens again once the page is
  /// popped and the dashboard is on top.
  Future<void> _open(String selection, String route) async {
    staffNavSelection.value = selection;
    final scaffold = Scaffold.maybeOf(context);
    final router = GoRouter.of(context);
    Navigator.pop(context);
    await router.push(route);
    if (scaffold == null || !scaffold.mounted || scaffold.isDrawerOpen) return;
    if (!(ModalRoute.of(scaffold.context)?.isCurrent ?? false)) return;
    scaffold.openDrawer();
    // This menu, kept while the page was open, opens again: bring the
    // highlighted entry into view as a new menu does.
    if (mounted) unawaited(_revealSelected());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final auth = context.watch<AuthController>();
    final user = auth.user ?? AppUser.signedOut(SessionType.staff);
    final p = Permissions.of(user);
    final groups = buildNavGroups(p);
    final designation = p.isSuperAdmin
        ? 'Super Admin'
        : (p.normalizedDesignation.isEmpty ? user.roleName : p.normalizedDesignation);
    final selected = staffNavSelection.value;

    Widget tile({
      required String id,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool indent = false,
      bool soon = false,
    }) {
      final active = id == selected;
      return _DrawerTile(
        key: active ? _selectedKey : null,
        icon: icon,
        label: label,
        indent: indent,
        active: active,
        soon: soon,
        pulse: active ? _pulse : null,
        onTap: onTap,
      );
    }

    return Drawer(
      width: 300,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  const BrandLogoTile(size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'RPC Builder Supply',
                          style: AppFonts.panel(size: 16, weight: FontWeight.w800, color: c.textPrimary),
                        ),
                        Text(
                          'Build Your Constructions',
                          style: AppFonts.panel(
                            size: 11,
                            weight: FontWeight.w500,
                            color: c.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.bgMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Row(
                children: [
                  const StaffAvatar(size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        Text(
                          designation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 11.5, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              // A Column (not a lazy ListView) so an entry near the bottom is
              // laid out and can be scrolled to when the drawer opens.
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _groupLabel(c, 'OVERVIEW'),
                    tile(
                      id: 'dashboard',
                      icon: Icons.space_dashboard_outlined,
                      label: 'Dashboard',
                      onTap: () {
                        staffNavSelection.value = 'dashboard';
                        Navigator.pop(context);
                        context.go('/staff');
                      },
                    ),
                    for (final g in groups) ...[
                      _groupLabel(c, g.title),
                      for (final m in g.modules)
                        // TEMPORARY demo scope: a module outside the business
                        // flow is one row that opens its "Coming soon" page.
                        if (!DemoScope.isLive(m.key))
                          tile(
                            id: m.key,
                            icon: m.icon,
                            label: m.label,
                            soon: true,
                            onTap: () => _open(m.key, DemoScope.comingSoonRoute(m.key)),
                          )
                        else if (m.hasChildren)
                          _DrawerModule(
                            module: m,
                            selectedChild: selected.startsWith('${m.key}/')
                                ? selected.substring(m.key.length + 1)
                                : null,
                            childBuilder: (child) => tile(
                              id: '${m.key}/${child.key}',
                              icon: child.icon,
                              label: child.label,
                              indent: true,
                              onTap: () => _open('${m.key}/${child.key}', routeFor(m, child)),
                            ),
                          )
                        else
                          tile(
                            id: m.key,
                            icon: m.icon,
                            label: m.label,
                            onTap: () => _open(m.key, routeFor(m)),
                          ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  tile(
                    id: 'profile',
                    icon: Icons.person_outline_rounded,
                    label: 'My Profile',
                    onTap: () => _open('profile', '/staff/profile'),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Logout'),
                            content: const Text('Are you sure you want to logout of your account?'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white),
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Logout'),
                              ),
                            ],
                          ),
                        );
                        if (confirm != true || !context.mounted) return;
                        staffNavSelection.value = 'dashboard';
                        Navigator.pop(context);
                        await context.read<AuthController>().signOut();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.danger,
                        backgroundColor: c.danger.withValues(alpha: 0.05),
                        side: BorderSide(color: c.danger.withValues(alpha: 0.32)),
                        alignment: Alignment.centerLeft,
                        minimumSize: const Size.fromHeight(44),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 19),
                      label: Text('Logout', style: AppFonts.panel(size: 14.5, weight: FontWeight.w600, color: c.danger)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupLabel(PanelColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
    child: Text(
      text,
      style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, letterSpacing: 1.2, color: c.textSubtle),
    ),
  );
}

/// One sidebar row. The active row gets the web sidebar's look (tinted
/// background, accent bar on the left, bold coloured label); [pulse] briefly
/// brightens it after the drawer scrolls to it.
class _DrawerTile extends StatelessWidget {
  const _DrawerTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.indent = false,
    this.active = false,
    this.soon = false,
    this.pulse,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool indent;
  final bool active;

  /// Adds a "Soon" tag (module outside the demo scope).
  final bool soon;
  final Animation<double>? pulse;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final accent = c.primary;
    Widget row(double t) {
      // t: 0 → 1 over the pulse; the extra glow peaks mid-way and settles.
      final glow = active ? math.sin(t * math.pi) * 0.16 : 0.0;
      final bar = active ? Curves.easeOutBack.transform(t.clamp(0.0, 1.0)) : 0.0;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: active ? accent.withValues(alpha: (c.isDark ? 0.2 : 0.1) + glow) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                if (active)
                  Positioned(
                    left: 0,
                    top: 8,
                    bottom: 8,
                    child: Transform.scale(
                      scaleY: bar,
                      child: Container(
                        width: 3.5,
                        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(indent ? 28 : 12, 10, 8, 10),
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: active ? accent : c.textMuted),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(
                            size: 14,
                            weight: active ? FontWeight.w700 : FontWeight.w500,
                            color: active ? accent : c.textSecondary,
                          ),
                        ),
                      ),
                      if (soon) ...[const SizedBox(width: 6), Pill('Soon', color: c.action, dense: true)],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final p = pulse;
    if (p == null) return row(1);
    return AnimatedBuilder(animation: p, builder: (_, _) => row(p.value));
  }
}

/// A module with sub-menus. It starts expanded (and coloured) when it holds
/// the highlighted entry, like the web sidebar's open group, and opens when
/// the highlight moves into it while the menu is kept.
class _DrawerModule extends StatefulWidget {
  const _DrawerModule({required this.module, required this.childBuilder, this.selectedChild});
  final NavNode module;
  final String? selectedChild;
  final Widget Function(NavNode child) childBuilder;

  @override
  State<_DrawerModule> createState() => _DrawerModuleState();
}

class _DrawerModuleState extends State<_DrawerModule> {
  final _expansion = ExpansibleController();

  @override
  void didUpdateWidget(_DrawerModule old) {
    super.didUpdateWidget(old);
    if (old.selectedChild != null || widget.selectedChild == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.selectedChild != null && !_expansion.isExpanded) _expansion.expand();
    });
  }

  @override
  void dispose() {
    _expansion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final module = widget.module;
    final open = widget.selectedChild != null;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        controller: _expansion,
        initiallyExpanded: open,
        maintainState: true,
        dense: true,
        visualDensity: const VisualDensity(vertical: -1),
        tilePadding: const EdgeInsets.only(left: 12, right: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(module.icon, size: 20, color: open ? c.primary : c.textMuted),
        iconColor: c.action,
        collapsedIconColor: c.textSubtle,
        title: Text(
          module.label,
          style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: open ? c.primary : c.textPrimary),
        ),
        children: [for (final child in module.children) widget.childBuilder(child)],
      ),
    );
  }
}

/// Result returned by [showCompactDateRangePicker].
class CompactDateRangeResult {
  const CompactDateRangeResult._({this.range, this.cleared = false});

  /// User selected and applied [range].
  const CompactDateRangeResult.picked(DateTimeRange range) : this._(range: range);

  /// User cleared the existing date range filter.
  const CompactDateRangeResult.clear() : this._(cleared: true);

  final DateTimeRange? range;
  final bool cleared;
}

/// Opens a small, simple dialog for picking a From/To date range without the
/// full-screen Material `showDateRangePicker`.
Future<CompactDateRangeResult?> showCompactDateRangePicker(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initialRange,
  String title = 'From Date – To Date',
}) {
  return showDialog<CompactDateRangeResult>(
    context: context,
    builder: (_) => _CompactDateRangeDialog(
      firstDate: firstDate,
      lastDate: lastDate,
      initialRange: initialRange,
      title: title,
    ),
  );
}

class _CompactDateRangeDialog extends StatefulWidget {
  const _CompactDateRangeDialog({
    required this.firstDate,
    required this.lastDate,
    required this.initialRange,
    required this.title,
  });

  final DateTime firstDate;
  final DateTime lastDate;
  final DateTimeRange? initialRange;
  final String title;

  @override
  State<_CompactDateRangeDialog> createState() => _CompactDateRangeDialogState();
}

class _CompactDateRangeDialogState extends State<_CompactDateRangeDialog> {
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  late DateTime? _from = widget.initialRange == null ? null : _day(widget.initialRange!.start);
  late DateTime? _to = widget.initialRange == null ? null : _day(widget.initialRange!.end);

  DateTime get _min => _day(widget.firstDate);
  DateTime get _max => _day(widget.lastDate);
  bool get _canApply => _from != null && _to != null && !_to!.isBefore(_from!);

  DateTime _clamp(DateTime d, DateTime min, DateTime max) {
    if (d.isBefore(min)) return min;
    if (d.isAfter(max)) return max;
    return d;
  }

  bool _matchesRange(DateTime start, DateTime end) =>
      _from != null && _to != null && _from == _day(start) && _to == _day(end);

  void _applyPreset(DateTime start, DateTime end) {
    final s = _clamp(_day(start), _min, _max);
    final e = _clamp(_day(end), s, _max);
    setState(() {
      _from = s;
      _to = e;
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = _day(DateTime.now());
    final min = isFrom ? _min : (_from != null && _from!.isAfter(_min) ? _from! : _min);
    final initial = _clamp((isFrom ? _from : _to) ?? _from ?? now, min, _max);
    final picked = await showDatePicker(
      context: context,
      firstDate: min,
      lastDate: _max,
      initialDate: initial,
      helpText: isFrom ? 'Select from date' : 'Select to date',
    );
    if (picked == null || !mounted) return;
    final day = _day(picked);
    setState(() {
      if (isFrom) {
        _from = day;
        if (_to != null && _to!.isBefore(day)) _to = null;
      } else {
        _to = day;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final today = _day(DateTime.now());
    final presets = [
      ('Today', today, today),
      ('Last 7 Days', today.subtract(const Duration(days: 6)), today),
      ('This Month', DateTime(today.year, today.month), today),
    ];

    Widget dateBox(String label, DateTime? value, {required bool isFrom}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textSecondary)),
          const SizedBox(height: 5),
          InkWell(
            onTap: () => _pickDate(isFrom: isFrom),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: c.bgInput,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: value == null ? c.borderInput : c.actionBorder),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 15,
                    color: value == null ? c.textMuted : c.action,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      value == null ? 'Select' : Fmt.date(value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(
                        size: 12.5,
                        weight: value == null ? FontWeight.w500 : FontWeight.w600,
                        color: value == null ? c.textMuted : c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return Dialog(
      backgroundColor: c.bgCard,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.borderCard),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: AppFonts.panel(size: 15.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                  if (_from != null || _to != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        if (widget.initialRange != null) {
                          Navigator.pop(context, const CompactDateRangeResult.clear());
                        } else {
                          setState(() {
                            _from = null;
                            _to = null;
                          });
                        }
                      },
                      child: const Text('Clear'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in presets)
                    ChoiceChip(
                      label: Text(p.$1),
                      selected: _matchesRange(p.$2, p.$3),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      selectedColor: c.actionSoft,
                      side: BorderSide(color: _matchesRange(p.$2, p.$3) ? c.actionBorder : c.border),
                      labelStyle: AppFonts.panel(
                        size: 12,
                        weight: _matchesRange(p.$2, p.$3) ? FontWeight.w700 : FontWeight.w500,
                        color: _matchesRange(p.$2, p.$3) ? c.action : c.textSecondary,
                      ),
                      onSelected: (_) => _applyPreset(p.$2, p.$3),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  dateBox('From Date', _from, isFrom: true),
                  const SizedBox(width: 10),
                  dateBox('To Date', _to, isFrom: false),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: c.action,
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: _canApply
                        ? () => Navigator.pop(
                            context,
                            CompactDateRangeResult.picked(DateTimeRange(start: _from!, end: _to!)),
                          )
                        : null,
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
