import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/motion.dart';
import '../widgets/chart_kit.dart' show ChartTip, ChartTipCard, ChartTipRow;
import '../widgets/staff_widgets.dart';
import 'website_common.dart';
import 'website_repository.dart';

/// The web chart palette (`iG`).
const _chartPalette = [
  Color(0xFF163B8A),
  Color(0xFFEA580C),
  Color(0xFFF59E0B),
  Color(0xFF2563EB),
  Color(0xFF10B981),
  Color(0xFF0284C7),
  Color(0xFF8B5CF6),
  Color(0xFFEF4444),
];

/// Website Management dashboard: mirrors the live web page `aG`
/// (/admin/website-dashboard): module selector, catalogue / blog KPIs,
/// category / deal / price-range charts, page links, catalog products and
/// the three shortcut cards.
class WebsiteDashboardScreen extends StatefulWidget {
  const WebsiteDashboardScreen({super.key});

  /// The web's module selector.
  static const modules = {
    'all': 'All Modules',
    'products': 'Products',
    'deals': 'Deals of the Day',
    'blogs': 'Blogs',
    'categories': 'Categories',
  };

  @override
  State<WebsiteDashboardScreen> createState() => _WebsiteDashboardScreenState();
}

class _WebsiteDashboardScreenState extends State<WebsiteDashboardScreen> {
  String _module = 'all';

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    // The web shows "Add Product" to everyone, but its create page needs the
    // products create right, so the button only appears for users who have it.
    final canCreateProduct = p.canCreate(kWebsiteModule, WebsiteSub.products);
    return RequireAccess(
      module: kWebsiteModule,
      title: 'Website Management',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context)
            ? null
            : AppBar(title: const LiveTitle(Text('Website Management')), flexibleSpace: const AppBarSkyline()),
        body: AsyncBuilder<WebsiteDashboardData>(
          load: () => WebsiteRepository.of(context).dashboard(),
          builder: (context, all, reload) {
            // Deals of the Day narrows the figures and charts to deal products.
            final data = all.forModule(_module);
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
                children: [
                  _Header(
                    canCreate: canCreateProduct,
                    onChanged: reload,
                    module: _module,
                    onModule: (m) => setState(() => _module = m),
                  ),
                  const SizedBox(height: 12),
                  _kpis(context, data),
                  const SizedBox(height: 12),
                  _ChartCard(
                    title: 'Category Distribution',
                    subtitle: 'Products by category',
                    badge: '${data.categoryDistribution.length} Categories',
                    child: _CategoryDonut(data: data),
                  ),
                  const SizedBox(height: 12),
                  _ChartCard(
                    title: 'Deal Status',
                    subtitle: 'Active deals vs regular products',
                    icon: Icons.local_fire_department_outlined,
                    iconColor: const Color(0xFFEA580C),
                    child: _DealRadial(data: data),
                  ),
                  const SizedBox(height: 12),
                  _ChartCard(
                    title: 'Price Range Distribution',
                    subtitle: 'Products by price range',
                    icon: Icons.currency_rupee_rounded,
                    iconColor: const Color(0xFF10B981),
                    child: _PriceRangeChart(data: data),
                  ),
                  const PanelSectionTitle('Website Pages & Sections'),
                  ..._sections(context),
                  PanelSectionTitle(
                    'Catalog Products',
                    trailing: TextButton(
                      onPressed: () => context.push('/staff/website/products'),
                      child: const Text('Manage Catalog'),
                    ),
                  ),
                  _CatalogProducts(products: data.products.take(5).toList()),
                  const SizedBox(height: 16),
                  ..._quickActions(context, canCreateProduct, reload),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// KPI tiles of the selected module ([d] is narrowed for Deals of the Day).
  Widget _kpis(BuildContext context, WebsiteDashboardData d) {
    final c = context.panel;
    final m = _module;
    void open(String route) => context.push(route);
    final value = Fmt.number(d.catalogValue);
    final tiles = [
      _Kpi(
        label: m == 'blogs'
            ? 'Total Blogs'
            : m == 'deals'
            ? 'Deal Products'
            : 'Total Products',
        value: m == 'blogs' ? '${d.blogs.length}' : '${d.products.length}',
        caption: m == 'blogs' ? 'Published articles' : 'Active items on online store',
        icon: m == 'blogs' ? Icons.article_outlined : Icons.shopping_bag_outlined,
        color: c.action,
        onTap: () => open(m == 'blogs' ? '/staff/website/blogs' : '/staff/website/products'),
      ),
      _Kpi(
        label: m == 'products'
            ? 'Catalog Value'
            : m == 'blogs'
            ? 'Active Blogs'
            : 'Deals of the Day',
        value: m == 'products'
            ? '₹$value'
            : m == 'blogs'
            ? '${d.activeBlogCount}'
            : '${d.dealCount} / ${WebsiteDashboardData.dealsLimit}',
        caption: m == 'products'
            ? 'Sum of product prices'
            : m == 'blogs'
            ? 'Visible on website'
            : 'Featured discount showcase',
        trend: m == 'products' || m == 'blogs' ? null : 'Showcase',
        icon: m == 'products'
            ? Icons.currency_rupee_rounded
            : m == 'blogs'
            ? Icons.article_outlined
            : Icons.local_fire_department_outlined,
        color: const Color(0xFFF59E0B),
        onTap: () => open(m == 'blogs' ? '/staff/website/blogs' : '/staff/website/deals'),
      ),
      _Kpi(
        label: 'Product Categories',
        value: '${d.categoryCount}',
        caption: 'Categorized material catalog',
        icon: Icons.category_outlined,
        color: const Color(0xFF8B5CF6),
        onTap: () => open('/staff/website/products'),
      ),
      _Kpi(
        label: m == 'deals' ? 'Deal Value' : 'Live Deal Products',
        value: m == 'deals' ? '₹$value' : '${d.liveDealCount}',
        caption: m == 'deals' ? 'Total deal products value' : 'Currently promoted on storefront',
        trend: m == 'deals' ? null : 'Live',
        icon: m == 'deals' ? Icons.currency_rupee_rounded : Icons.trending_up_rounded,
        color: c.success,
        onTap: () => open('/staff/website/deals'),
      ),
      if (m == 'all')
        _Kpi(
          label: 'Total Blogs',
          value: '${d.blogs.length}',
          caption: 'Published & draft articles',
          icon: Icons.article_outlined,
          color: c.info,
          onTap: () => open('/staff/website/blogs'),
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final w = (box.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < tiles.length; i++)
              SizedBox(width: i == tiles.length - 1 && tiles.length.isOdd ? box.maxWidth : w, child: tiles[i]),
          ],
        );
      },
    );
  }

  /// "Website Pages & Sections": the web lists these five links to everyone.
  List<Widget> _sections(BuildContext context) {
    const items = [
      (Icons.home_outlined, 'Home Page', 'Hero banners & featured tiles', '/staff/website/home'),
      (Icons.info_outline, 'About Us', 'Company history & leadership', '/staff/website/about'),
      (Icons.support_agent_outlined, 'Services', 'Service packages & details', '/staff/website/services'),
      (Icons.shopping_bag_outlined, 'Products Catalog', 'Inventory prices & specifications', '/staff/website/products'),
      (Icons.article_outlined, 'Blog Management', 'Banner, categories & Tiptap articles', '/staff/website/blogs'),
    ];
    return [
      for (final (icon, title, desc, route) in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _NavCard(icon: icon, title: title, description: desc, onTap: () => context.push(route)),
        ),
    ];
  }

  /// The three shortcut cards at the bottom of the web dashboard.
  List<Widget> _quickActions(BuildContext context, bool canCreateProduct, Future<void> Function() reload) {
    return [
      if (canCreateProduct)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _NavCard(
            icon: Icons.add_circle_outline_rounded,
            title: 'Add New Product',
            description: 'Upload images & specs',
            onTap: () async {
              final created = await context.push<bool>('/staff/website/products/new');
              if (created == true) await reload();
            },
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _NavCard(
          icon: Icons.local_fire_department_outlined,
          title: 'Manage Deals of the Day',
          description: 'Configure discounts',
          onTap: () async {
            await context.push('/staff/website/deals');
            await reload();
          },
        ),
      ),
      _NavCard(
        icon: Icons.home_outlined,
        title: 'Edit Home Page',
        description: 'Banners, stats & hero text',
        onTap: () => context.push('/staff/website/home'),
      ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.canCreate,
    required this.onChanged,
    required this.module,
    required this.onModule,
  });
  final bool canCreate;
  final Future<void> Function() onChanged;
  final String module;
  final ValueChanged<String> onModule;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    // The two actions share one row, equal widths, same height as the field.
    const buttonSize = Size(0, 42);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 10);
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final buttonText = AppFonts.panel(size: 13, weight: FontWeight.w600);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Website Management Dashboard',
            style: AppFonts.panel(size: 16, weight: FontWeight.w800, color: c.textPrimary),
          ),
          const SizedBox(height: 3),
          Text(
            'Content manager for RPC public website: landing pages, product catalog, services and deals.',
            style: AppFonts.panel(size: 12.5, color: c.textMuted),
          ),
          const SizedBox(height: 12),
          // The module selector: its list opens right below the field.
          MenuAnchor(
            alignmentOffset: const Offset(0, 4),
            builder: (context, controller, _) => DashboardFilterField(
              icon: Icons.apps_rounded,
              label: 'Module',
              value: WebsiteDashboardScreen.modules[module] ?? 'All Modules',
              active: module != 'all',
              onTap: () => controller.isOpen ? controller.close() : controller.open(),
            ),
            menuChildren: [
              for (final e in WebsiteDashboardScreen.modules.entries)
                MenuItemButton(
                  onPressed: () => onModule(e.key),
                  style: MenuItemButton.styleFrom(
                    minimumSize: const Size(200, 44),
                    backgroundColor: e.key == module ? c.actionSoft : null,
                    foregroundColor: e.key == module ? c.action : c.textPrimary,
                  ),
                  trailingIcon: e.key == module ? Icon(Icons.check_rounded, size: 18, color: c.action) : null,
                  child: Text(
                    e.value,
                    style: AppFonts.panel(size: 13.5, weight: e.key == module ? FontWeight.w700 : FontWeight.w500),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: buttonSize,
                    padding: buttonPadding,
                    shape: buttonShape,
                    textStyle: buttonText,
                  ),
                  onPressed: () => launchUrl(
                    Uri.parse('${AppConfig.serverOrigin}/'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  // Shrinks a little on a narrow phone rather than cut off.
                  label: const FittedBox(fit: BoxFit.scaleDown, child: Text('View Live Website')),
                ),
              ),
              if (canCreate) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: c.action,
                      foregroundColor: Colors.white,
                      minimumSize: buttonSize,
                      padding: buttonPadding,
                      shape: buttonShape,
                      textStyle: buttonText,
                    ),
                    onPressed: () async {
                      final created = await context.push<bool>('/staff/website/products/new');
                      if (created == true) await onChanged();
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Add Product')),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Website KPI tile with the web's caption line (labels keep their case).
class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.label,
    required this.value,
    required this.caption,
    required this.icon,
    required this.color,
    this.trend,
    this.onTap,
  });
  final String label;
  final String value;
  final String caption;

  /// The web card's small trend badge (`Showcase`, `Live`).
  final String? trend;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: c.textPrimary),
                  ),
                ),
              ),
              if (trend != null) ...[const SizedBox(width: 6), Pill(trend!, color: c.success, dense: true)],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 11, color: c.textMuted),
          ),
        ],
      ),
    );
  }
}

/// One of the web's chart cards: title, grey subtitle, optional count badge
/// or icon.
class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.subtitle,
    required this.child,
    this.badge,
    this.icon,
    this.iconColor,
  });
  final String title;
  final String subtitle;
  final String? badge;

  /// The web's header icon (Deal Status, Price Range Distribution).
  final IconData? icon;
  final Color? iconColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
                    Text(subtitle, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  ],
                ),
              ),
              if (badge != null) Pill(badge!, color: c.action, dense: true),
              if (icon != null) Icon(icon, size: 18, color: iconColor),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Category Distribution, drawn like the web's Recharts pie: a donut (radii
/// 45 / 75, 5° between slices, from 3 o'clock anticlockwise), each slice
/// labelled with its share just outside it, the legend below with each
/// count and share. Tapping or hovering a slice, or tapping a legend entry,
/// shows its product count, name and share in the middle (the web's hover
/// tooltip "name : value").
class _CategoryDonut extends StatefulWidget {
  const _CategoryDonut({required this.data});
  final WebsiteDashboardData data;

  @override
  State<_CategoryDonut> createState() => _CategoryDonutState();
}

class _CategoryDonutState extends State<_CategoryDonut> {
  int? _picked;

  void _toggle(int? i) => setState(() => _picked = i == null || i == _picked ? null : i);

  void _hover(int? i) {
    if (i != _picked) setState(() => _picked = i);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final dist = widget.data.categoryDistribution;
    if (dist.isEmpty) return const _EmptyText('No product data available');
    final colors = [for (var i = 0; i < dist.length; i++) _chartPalette[i % _chartPalette.length]];
    final pie = _PieLayout([for (final e in dist) e.value.toDouble()]);
    final picked = _picked != null && _picked! < dist.length ? _picked : null;
    return TapRegion(
      onTapOutside: (_) => _hover(null),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final center = Offset(box.maxWidth / 2, _PieLayout.height / 2);
              return MouseRegion(
                onHover: (e) => _hover(pie.sliceAt(e.localPosition - center)),
                onExit: (_) => _hover(null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _toggle(pie.sliceAt(d.localPosition - center)),
                  child: ChartReveal(
                    chart: CustomPaint(
                      painter: _DonutPainter(
                        pie: pie,
                        colors: colors,
                        picked: picked,
                        labelStyle: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: c.textSecondary),
                      ),
                    ),
                    child: SizedBox(
                      width: box.maxWidth,
                      height: _PieLayout.height,
                      child: picked == null
                          ? null
                          : Center(
                              child: SizedBox(
                                width: _PieLayout.inner * 2 - 14,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${dist[picked].value}',
                                      style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary),
                                    ),
                                    Text(
                                      dist[picked].key,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: AppFonts.panel(size: 10, weight: FontWeight.w600, color: c.textSecondary),
                                    ),
                                    Text(
                                      '${pie.slices[picked].percent.toStringAsFixed(1)}%',
                                      style: AppFonts.panel(size: 10, color: c.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 2,
            children: [
              for (var i = 0; i < dist.length; i++)
                _LegendEntry(
                  color: colors[i],
                  label: dist[i].key,
                  value: '${dist[i].value} · ${pie.slices[i].percent.toStringAsFixed(0)}%',
                  selected: picked == i,
                  onTap: () => _toggle(i),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Slice angles of the web's pie (Recharts: start 0°, end 360°, 5° padding
/// after every slice, degrees anticlockwise from 3 o'clock).
class _PieLayout {
  _PieLayout(List<double> values) : total = values.fold<double>(0, (s, v) => s + v) {
    final room = 360 - values.length * padding;
    var start = 0.0;
    for (final v in values) {
      final sweep = total <= 0 ? 0.0 : v / total * room;
      slices.add((start: start, sweep: sweep, percent: total <= 0 ? 0.0 : v / total * 100));
      start += sweep + padding;
    }
  }

  static const height = 210.0;
  static const inner = 45.0;
  static const outer = 75.0;
  static const padding = 5.0;

  /// Recharts puts a pie label 20 px beyond the outer radius.
  static const labelRadius = outer + 20;

  final double total;
  final slices = <({double start, double sweep, double percent})>[];

  /// The slice under [p] (relative to the centre), or null.
  int? sliceAt(Offset p) {
    final r = p.distance;
    if (r < inner - 10 || r > outer + 14) return null;
    var deg = -math.atan2(p.dy, p.dx) * 180 / math.pi;
    if (deg < 0) deg += 360;
    for (var i = 0; i < slices.length; i++) {
      final s = slices[i];
      if (deg >= s.start - padding / 2 && deg <= s.start + s.sweep + padding / 2) return i;
    }
    return null;
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.pie, required this.colors, required this.picked, required this.labelStyle});
  final _PieLayout pie;
  final List<Color> colors;
  final int? picked;
  final TextStyle labelStyle;

  /// Recharts degrees (anticlockwise) → canvas radians (clockwise).
  static double _rad(double deg) => -deg * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (var i = 0; i < pie.slices.length; i++) {
      final s = pie.slices[i];
      if (s.sweep <= 0) continue;
      final outer = _PieLayout.outer + (i == picked ? 5 : 0);
      final path = Path()
        ..arcTo(Rect.fromCircle(center: center, radius: outer), _rad(s.start), _rad(s.sweep), true)
        ..arcTo(
          Rect.fromCircle(center: center, radius: _PieLayout.inner),
          _rad(s.start + s.sweep),
          -_rad(s.sweep),
          false,
        )
        ..close();
      final faded = picked != null && picked != i;
      canvas.drawPath(path, Paint()..color = faded ? colors[i].withValues(alpha: 0.4) : colors[i]);

      // The share just outside the slice, anchored like Recharts' label (in a
      // text colour, so it reads on light and dark cards).
      final mid = _rad(s.start + s.sweep / 2);
      final at = center + Offset(math.cos(mid), math.sin(mid)) * _PieLayout.labelRadius;
      final tp = TextPainter(
        text: TextSpan(text: '${s.percent.toStringAsFixed(0)}%', style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (at.dx - center.dx).abs() < 1
          ? -tp.width / 2
          : at.dx > center.dx
          ? 0.0
          : -tp.width;
      tp.paint(canvas, Offset(at.dx + dx, at.dy - tp.height / 2));
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.pie != pie || old.picked != picked || old.labelStyle != labelStyle;
}

/// A legend entry: dot, name and an optional [value] (count and share);
/// tappable when [onTap] is set.
class _LegendEntry extends StatelessWidget {
  const _LegendEntry({required this.color, required this.label, this.value, this.selected = false, this.onTap});
  final Color color;
  final String label;
  final String? value;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppFonts.panel(
                size: 11.5,
                weight: selected ? FontWeight.w700 : FontWeight.w400,
                color: selected ? c.textPrimary : c.textMuted,
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 5),
              Text(value!, style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: c.textPrimary)),
            ],
          ],
        ),
      ),
    );
  }
}

typedef _DealPart = ({String label, int value, Color color});

/// Deal Status, drawn like the web's Recharts radial bars: a half circle
/// (left over the top to the right) with one ring per part, Active Deals
/// (#ea580c) inside and Regular Products (#163b8a) outside, each on a grey
/// track, as long as its share of the larger value, with its count at its
/// start. Empty parts are left out, as on the web. The legend gives each
/// count and share; tapping or hovering a ring opens the web's tooltip (the
/// part over "N  pct%").
class _DealRadial extends StatefulWidget {
  const _DealRadial({required this.data});
  final WebsiteDashboardData data;

  @override
  State<_DealRadial> createState() => _DealRadialState();
}

class _DealRadialState extends State<_DealRadial> {
  int? _active;
  Offset _at = Offset.zero;

  void _set(int? i, [Offset? at]) {
    if (i == _active && (i == null || at == null || at == _at)) return;
    setState(() {
      _active = i;
      if (at != null) _at = at;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final data = widget.data;
    final deals = data.dealCount;
    final regular = math.max(0, data.products.length - deals);
    final parts = <_DealPart>[
      if (deals > 0) (label: 'Active Deals', value: deals, color: const Color(0xFFEA580C)),
      if (regular > 0) (label: 'Regular Products', value: regular, color: const Color(0xFF163B8A)),
    ];
    if (parts.isEmpty) return const _EmptyText('No deal data available');
    final total = parts.fold<int>(0, (s, p) => s + p.value);
    String share(int v) => '${(v / total * 100).round()}%';
    final active = _active != null && _active! < parts.length ? _active : null;
    return TapRegion(
      onTapOutside: (_) => _set(null),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final radius = math.min(box.maxWidth / 2 - 4, 115.0);
              final size = Size(box.maxWidth, radius + 4);
              int? ring(Offset p) => _RadialBarsPainter.ringAt(p, size, radius, parts.length);
              return MouseRegion(
                onHover: (e) => _set(ring(e.localPosition), e.localPosition),
                onExit: (_) => _set(null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) {
                    final i = ring(d.localPosition);
                    _set(i == active ? null : i, d.localPosition);
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ChartReveal(
                        style: ChartRevealStyle.arc,
                        chart: CustomPaint(
                          size: size,
                          painter: _RadialBarsPainter(
                            parts: parts,
                            radius: radius,
                            track: c.bgMuted,
                            active: active,
                            labelStyle: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: Colors.white),
                            outsideStyle: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ),
                      ),
                      if (active != null)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomSingleChildLayout(
                              delegate: _TipAt(_at),
                              child: ChartTipCard(
                                title: parts[active].label,
                                rows: [
                                  ChartTipRow(
                                    '${parts[active].value}',
                                    name: share(parts[active].value),
                                    color: parts[active].color,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              for (final (i, p) in parts.indexed)
                _LegendEntry(
                  color: p.color,
                  label: p.label,
                  value: '${p.value} · ${share(p.value)}',
                  selected: active == i,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Places a tooltip card beside [at], above it when there is room.
class _TipAt extends SingleChildLayoutDelegate {
  _TipAt(this.at);
  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.min(230, constraints.maxWidth));

  @override
  Offset getPositionForChild(Size size, Size child) {
    var left = at.dx + 12;
    if (left + child.width > size.width) left = at.dx - 12 - child.width;
    left = left.clamp(0.0, math.max(0.0, size.width - child.width)).toDouble();
    var top = at.dy - child.height - 12;
    if (top < 0) top = at.dy + 12;
    top = top.clamp(0.0, math.max(0.0, size.height - child.height)).toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_TipAt old) => old.at != at;
}

class _RadialBarsPainter extends CustomPainter {
  _RadialBarsPainter({
    required this.parts,
    required this.radius,
    required this.track,
    required this.labelStyle,
    required this.outsideStyle,
    this.active,
  });
  final List<_DealPart> parts;
  final double radius;
  final Color track;

  /// The count on the bar, and past its end when the bar is too short.
  final TextStyle labelStyle;
  final TextStyle outsideStyle;

  /// The ring under the tooltip; the other steps back.
  final int? active;

  // Recharts: rings from 30% to 100% of the radius, 10% gap either side.
  static Offset _center(Size size) => Offset(size.width / 2, size.height - 2);
  static double _inner(double radius) => radius * 0.3;

  /// The ring (with its track) under [p], or null.
  static int? ringAt(Offset p, Size size, double radius, int count) {
    final d = p - _center(size);
    if (d.dy > 6 || count == 0) return null;
    final band = (radius - _inner(radius)) / count;
    final i = ((d.distance - _inner(radius)) / band).floor();
    return i >= 0 && i < count ? i : null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = _center(size);
    final inner = _inner(radius);
    final band = (radius - inner) / parts.length;
    final thickness = band * 0.8;
    final max = parts.map((p) => p.value).reduce(math.max);
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      final r = inner + band * i + band / 2;
      final rect = Rect.fromCircle(center: center, radius: r);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness;
      canvas.drawArc(rect, math.pi, math.pi, false, stroke..color = track);
      final sweep = p.value / max * math.pi;
      final dim = active != null && active != i;
      canvas.drawArc(rect, math.pi, sweep, false, stroke..color = dim ? p.color.withValues(alpha: 0.45) : p.color);

      // The count at the start of the bar, along the ring; past the bar's
      // end when the bar is too short to hold it.
      final tp = TextPainter(
        text: TextSpan(text: '${p.value}', style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final fits = sweep * r >= tp.width + 12;
      final at = math.pi + (fits ? 6 / r : sweep + 4 / r);
      if (!fits) {
        tp.text = TextSpan(text: '${p.value}', style: outsideStyle);
        tp.layout();
      }
      canvas.save();
      canvas.translate(center.dx + r * math.cos(at), center.dy + r * math.sin(at));
      canvas.rotate(at + math.pi / 2);
      tp.paint(canvas, Offset(0, -tp.height / 2));
      canvas.restore();
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _RadialBarsPainter old) =>
      old.parts != parts ||
      old.radius != radius ||
      old.track != track ||
      old.active != active ||
      old.labelStyle != labelStyle ||
      old.outsideStyle != outsideStyle;
}

/// Recharts' nice ticks for a count axis from 0 (5 ticks, getNiceTickValues).
List<double> _niceTicks(double max, {int count = 5}) {
  if (max <= 0) return [for (var i = 0; i < count; i++) i.toDouble()];
  double stepFor(int correction) {
    final rough = max / (count - 1);
    final digits = (math.log(rough) / math.ln10).floor() + 1;
    final unit = math.pow(10, digits).toDouble();
    final scale = digits != 1 ? 0.05 : 0.1;
    final step = ((rough / unit / scale).ceil() + correction) * scale * unit;
    return double.parse(step.toStringAsFixed(6));
  }

  var correction = 0;
  var step = stepFor(0);
  while ((max / step).ceil() + 1 > count) {
    step = stepFor(++correction);
  }
  return [for (var i = 0; i < count; i++) double.parse((i * step).toStringAsFixed(6))];
}

/// A count-axis tick as recharts prints it (0.75, 1.5, 3), not rounded.
String _tickLabel(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// Price Range Distribution, drawn like the web's Recharts bar chart: one
/// horizontal bar per price band in the chart colours, the bands named on
/// the left, a count axis below with dashed grid lines. Each bar's count,
/// which the web shows on hover, is written at its end, and tapping or
/// hovering a bar opens the web's tooltip.
class _PriceRangeChart extends StatelessWidget {
  const _PriceRangeChart({required this.data});
  final WebsiteDashboardData data;

  static const _labelWidth = 66.0;
  static const _rowHeight = 34.0;
  static const _axisHeight = 22.0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final ranges = data.priceRanges;
    final ticks = _niceTicks(ranges.fold<int>(0, (m, e) => math.max(m, e.value)).toDouble());
    final top = ticks.last;
    final plotHeight = _rowHeight * ranges.length;
    final muted = AppFonts.panel(size: 10.5, color: c.textMuted);
    return LayoutBuilder(
      builder: (context, box) {
        const left = _labelWidth + 8;
        final right = box.maxWidth - 12;
        double x(num v) => left + (top <= 0 ? 0 : v / top * (right - left));
        return SizedBox(
          height: plotHeight + _axisHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: ChartReveal(
                  style: ChartRevealStyle.wipe,
                  chart: CustomPaint(
                    painter: _PriceBarsPainter(
                      values: [for (final r in ranges) r.value],
                      ticks: ticks,
                      left: left,
                      right: right,
                      rowHeight: _rowHeight,
                      grid: c.borderSubtle,
                      axis: c.border,
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < ranges.length; i++) ...[
                Positioned(
                  left: 0,
                  width: _labelWidth,
                  top: i * _rowHeight,
                  height: _rowHeight,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(ranges[i].key, maxLines: 1, style: muted),
                  ),
                ),
                // Near the right edge the count goes inside the bar.
                if (top > 0 && ranges[i].value / top > 0.85)
                  Positioned(
                    right: box.maxWidth - x(ranges[i].value) + 6,
                    top: i * _rowHeight,
                    height: _rowHeight,
                    child: Center(
                      child: Text(
                        '${ranges[i].value}',
                        style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                  )
                else
                  Positioned(
                    left: x(ranges[i].value) + 5,
                    top: i * _rowHeight,
                    height: _rowHeight,
                    child: Center(
                      child: Text(
                        '${ranges[i].value}',
                        style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                  ),
              ],
              for (final t in ticks)
                Positioned(
                  left: x(t) - 20,
                  width: 40,
                  top: plotHeight + 5,
                  child: Text(_tickLabel(t), textAlign: TextAlign.center, style: muted),
                ),
              // The web's bar tooltip on tap or hover: the band over "N Products".
              for (var i = 0; i < ranges.length; i++)
                Positioned(
                  left: 0,
                  right: 0,
                  top: i * _rowHeight,
                  height: _rowHeight,
                  child: ChartTip(
                    title: ranges[i].key,
                    rows: [
                      ChartTipRow(
                        '${ranges[i].value}',
                        name: 'Products',
                        color: _chartPalette[i % _chartPalette.length],
                      ),
                    ],
                    child: const SizedBox.expand(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PriceBarsPainter extends CustomPainter {
  _PriceBarsPainter({
    required this.values,
    required this.ticks,
    required this.left,
    required this.right,
    required this.rowHeight,
    required this.grid,
    required this.axis,
  });
  final List<int> values;
  final List<double> ticks;
  final double left;
  final double right;
  final double rowHeight;
  final Color grid;
  final Color axis;

  @override
  void paint(Canvas canvas, Size size) {
    final bottom = rowHeight * values.length;
    final top = ticks.last;
    double x(num v) => left + (top <= 0 ? 0 : v / top * (right - left));

    // Dashed vertical grid lines at the ticks (strokeDasharray 3 3).
    final dash = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final t in ticks.skip(1)) {
      for (var y = 0.0; y < bottom; y += 6) {
        canvas.drawLine(Offset(x(t), y), Offset(x(t), math.min(y + 3, bottom)), dash);
      }
    }
    // The axes, with tick marks under the count axis.
    final line = Paint()
      ..color = axis
      ..strokeWidth = 1;
    canvas.drawLine(Offset(left, 0), Offset(left, bottom), line);
    canvas.drawLine(Offset(left, bottom), Offset(right, bottom), line);
    for (final t in ticks) {
      canvas.drawLine(Offset(x(t), bottom), Offset(x(t), bottom + 4), line);
    }
    // Bars: 80% of the row, rounded on the right (radius [0, 4, 4, 0]).
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final h = rowHeight * 0.8;
      final rect = Rect.fromLTRB(left, i * rowHeight + (rowHeight - h) / 2, x(values[i]), i * rowHeight + (rowHeight + h) / 2);
      canvas.drawRRect(
        RRect.fromRectAndCorners(rect, topRight: const Radius.circular(4), bottomRight: const Radius.circular(4)),
        Paint()..color = _chartPalette[i % _chartPalette.length],
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PriceBarsPainter old) =>
      old.values != values || old.ticks != ticks || old.left != left || old.right != right || old.grid != grid;
}

class _NavCard extends StatelessWidget {
  const _NavCard({required this.icon, required this.title, required this.description, required this.onTap});
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.action.withValues(alpha: c.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: c.action),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.textSubtle),
        ],
      ),
    );
  }
}

/// Catalog Products: the web table's first five rows (Product, Category, Price).
class _CatalogProducts extends StatelessWidget {
  const _CatalogProducts({required this.products});
  final List<WebsiteProduct> products;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              'Latest products listed on the public e-commerce store',
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ),
          if (products.isEmpty) const _EmptyText('No data'),
          for (var i = 0; i < products.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.borderSubtle),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          products[i].name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                        const SizedBox(height: 3),
                        Pill(products[i].category, color: const Color(0xFFEA580C), dense: true),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '₹${Fmt.number(WebsiteDashboardData.priceOf(products[i]))}',
                    style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyText extends StatelessWidget {
  const _EmptyText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: Text(text, style: AppFonts.panel(size: 13, color: c.textMuted)),
      ),
    );
  }
}
