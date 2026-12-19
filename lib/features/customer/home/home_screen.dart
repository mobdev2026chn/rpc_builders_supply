import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../auth/become_vendor_screen.dart';
import '../calculator/material_calculator_screen.dart';
import '../widgets/customer_widgets.dart';
import '../widgets/web_format.dart';
import 'home_data.dart';
import '../../../widgets/web_dropdown.dart';

/// Customer home — the website's home page (`pye`) section by section:
/// brand strip, hero slides, category cards, quick links, Deals of the Day,
/// stats, bulk quotation, material calculator, material dispatcher,
/// community, customer videos, testimonials and the FAQ.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeContent? _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await loadHomeContent(context.read<ApiClient>());
    if (mounted) setState(() => _data = data);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      backgroundColor: WebColors.bgMain,
      body: RefreshIndicator(
        color: WebColors.safety500,
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            const _HomeHeader(),
            const SliverToBoxAdapter(child: _BrandStrip()),
            if (data == null)
              const SliverFillRemaining(child: LoadingView())
            else ...[
              if (data.banners.isNotEmpty) SliverToBoxAdapter(child: _HeroCarousel(banners: data.banners)),
              if (data.categories.isNotEmpty) SliverToBoxAdapter(child: _CategoryCards(categories: data.categories)),
              const SliverToBoxAdapter(child: _QuickLinks()),
              if (data.deals.isNotEmpty) SliverToBoxAdapter(child: _Deals(deals: data.deals)),
              const SliverToBoxAdapter(child: _Stats()),
              const SliverToBoxAdapter(child: _BulkQuoteBanner()),
              const SliverToBoxAdapter(child: _CalculatorPromo()),
              SliverToBoxAdapter(child: _Dispatcher(categories: data.categories)),
              const SliverToBoxAdapter(child: _Community()),
              if (data.videos.isNotEmpty) SliverToBoxAdapter(child: _Videos(videos: data.videos)),
              if (data.reviews.isNotEmpty) SliverToBoxAdapter(child: _Testimonials(reviews: data.reviews)),
              const SliverToBoxAdapter(child: _Faq()),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Opens a website link inside the app: product, category and page links map
/// to the matching screens; external URLs open outside.
void openWebLink(BuildContext context, String href) {
  final l = href.trim();
  if (l.startsWith('http://') || l.startsWith('https://') || l.startsWith('tel:') || l.startsWith('mailto:')) {
    launchUrl(Uri.parse(l), mode: LaunchMode.externalApplication);
    return;
  }
  final uri = Uri.parse(l.startsWith('/') ? l : '/$l');
  final path = uri.path;
  if (path == '/products' || path == '/products/') {
    context.go(uri.queryParameters['deals'] == 'true' ? '/shop/search?deals=true' : '/shop');
  } else if (path.startsWith('/products/category/') || path.startsWith('/category/')) {
    final parts = path
        .replaceFirst('/products/category/', '')
        .replaceFirst('/category/', '')
        .split('/')
        .where((s) => s.isNotEmpty && s != 'subcategory')
        .toList();
    final sub = parts.length > 1 ? '?sub=${Uri.encodeQueryComponent(parts[1])}' : '';
    context.go('/shop/category/${parts.first}$sub');
  } else if (path.startsWith('/products/')) {
    context.push('/product/${path.substring('/products/'.length)}');
  } else if (path.startsWith('/material-calculator')) {
    openMaterialCalculator(context, category: uri.queryParameters['category']);
  } else if (const ['/become-vendor', '/become-a-vendor', '/vendor-registration'].contains(path)) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BecomeVendorScreen()));
  } else if (path == '/rfq') {
    context.go('/cart/checkout');
  } else if (path == '/cart') {
    context.go('/cart');
  } else if (path == '/my-orders' || path.startsWith('/account/orders')) {
    context.go('/orders');
  } else if (path == '/profile') {
    context.go('/account');
  } else if (path == '/' || path.isEmpty) {
    context.go('/home');
  } else {
    context.go('/shop');
  }
}

/// Navy navbar: logo, delivery district, quote cart and the product search.
class _HomeHeader extends StatelessWidget {
  const _HomeHeader();

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    final district = user?.district ?? '';
    return SliverAppBar(
      pinned: true,
      backgroundColor: WebColors.bgHeader,
      toolbarHeight: 62,
      titleSpacing: 14,
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: Image.asset('assets/images/logo.png'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('RPC Builders Supply',
                    style: AppFonts.display(size: 17, weight: FontWeight.w700, color: Colors.white, height: 1.1)),
                if (district.isNotEmpty)
                  Row(
                    children: [
                      const Icon(Icons.location_on_rounded, size: 12, color: WebColors.safety400),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(district,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.body(size: 11, color: const Color(0xFFCBD5E1))),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(onPressed: () => context.go('/cart'), icon: const CartBadgeIcon()),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => context.go('/shop/search'),
              child: SizedBox(
                height: 42,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    const Icon(Icons.search_rounded, color: WebColors.textMuted, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Search products or specs...',
                          style: AppFonts.body(size: 13.5, color: WebColors.textSubtle)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `rc` — partner brand logos served with the website's assets.
const _brandLogos = [
  '/assets/client1-CJXFi9wD.png', '/assets/client2-C3RV1xuq.png', '/assets/client3-B5BQjc5P.png',
  '/assets/client4-C6jdZMvn.png', '/assets/client5-D_uz6upp.png', '/assets/client6-m08NHM1G.png',
  '/assets/client7-C8VwveH0.png', '/assets/client8-DFy--qYB.png', '/assets/client9-qR7EDXwG.png',
  '/assets/client10-04Tq5QaZ.png', '/assets/client11-mRPSCPyl.png', '/assets/client12-tPvDvQgw.png',
  '/assets/client13-BxxpubpV.png', '/assets/client14-D3EyYi_N.png', '/assets/client15-Cdnf4M9D.png',
  '/assets/client16-OFrSDOXX.png', '/assets/client17-CTNxBbd5.png', '/assets/client18-C9nTYoxE.png',
  '/assets/client19-CEtaGoex.png', '/assets/client20-DejwkkJt.png', '/assets/client21-DJSN4w4y.png',
];

/// The scrolling brand-logo strip shown above the hero on phones.
class _BrandStrip extends StatefulWidget {
  const _BrandStrip();

  @override
  State<_BrandStrip> createState() => _BrandStripState();
}

class _BrandStripState extends State<_BrandStrip> {
  final _controller = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!_controller.hasClients) return;
      final max = _controller.position.maxScrollExtent;
      if (max <= 0) return;
      final next = _controller.offset + 1;
      _controller.jumpTo(next >= max ? 0 : next);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: const BoxDecoration(
        color: WebColors.bgMain,
        border: Border(bottom: BorderSide(color: WebColors.border)),
      ),
      child: ListView.separated(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        itemCount: _brandLogos.length * 2,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) => Container(
          width: 76,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: WebColors.border),
          ),
          child: AppNetworkImage(_brandLogos[i % _brandLogos.length], fit: BoxFit.contain, background: Colors.white),
        ),
      ),
    );
  }
}

class _HeroCarousel extends StatefulWidget {
  const _HeroCarousel({required this.banners});
  final List<HomeBanner> banners;

  @override
  State<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<_HeroCarousel> {
  final _controller = PageController();
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  /// Auto-advance every 5 s (`uye`), restarting after each change.
  void _restart() {
    _timer?.cancel();
    if (widget.banners.length < 2) return;
    _timer = Timer(const Duration(seconds: 5), () => _go(_index + 1));
  }

  void _go(int i) {
    if (!_controller.hasClients) return;
    final n = widget.banners.length;
    _controller.animateToPage((i % n + n) % n, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.banners.length;
    return SizedBox(
      height: 460,
      child: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: n,
            onPageChanged: (i) {
              setState(() => _index = i);
              _restart();
            },
            itemBuilder: (context, i) => _HeroSlide(banner: widget.banners[i]),
          ),
          if (n > 1)
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Row(
                children: [
                  Text('${(_index + 1).toString().padLeft(2, '0')} / ${n.toString().padLeft(2, '0')}',
                      style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: Colors.white)),
                  const Spacer(),
                  _arrow(Icons.chevron_left_rounded, () => _go(_index - 1)),
                  for (var i = 0; i < n; i++)
                    GestureDetector(
                      onTap: () => _go(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == _index ? 16 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == _index ? Colors.white : Colors.white38,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  _arrow(Icons.chevron_right_rounded, () => _go(_index + 1)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _arrow(IconData icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(padding: const EdgeInsets.all(4), child: Icon(icon, size: 18, color: Colors.white)),
      );
}

class _HeroSlide extends StatelessWidget {
  const _HeroSlide({required this.banner});
  final HomeBanner banner;

  @override
  Widget build(BuildContext context) {
    final b = banner;
    final accent = b.safety ? WebColors.safety500 : WebColors.brand600;
    return Stack(
      fit: StackFit.expand,
      children: [
        AppNetworkImage(b.image, background: WebColors.brand900),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x33000000), Color(0xCC0F172A)],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (b.eyebrow.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 6, height: 6, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text(b.eyebrow, style: AppFonts.body(size: 11, weight: FontWeight.w700, color: Colors.white)),
                    ],
                  ),
                ),
              Text(b.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.display(size: 28, weight: FontWeight.w700, color: Colors.white, height: 1.1)),
              const SizedBox(height: 8),
              Container(width: 80, height: 3, color: b.safety ? WebColors.safety400 : WebColors.brand400),
              if (b.subtitle.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(b.subtitle,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.body(size: 13.5, color: Colors.white.withValues(alpha: 0.85), height: 1.45)),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: accent),
                    onPressed: () => openWebLink(context, b.ctaHref),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                    iconAlignment: IconAlignment.end,
                    label: Text(b.ctaLabel),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70)),
                    onPressed: () => openWebLink(context, '/become-vendor'),
                    icon: const Icon(Icons.storefront_outlined, size: 14),
                    label: const Text('Become a Vendor'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Category cards built from the products (`getShopCategories`).
class _CategoryCards extends StatelessWidget {
  const _CategoryCards({required this.categories});
  final List<ShopCategory> categories;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.72,
            ),
            itemCount: categories.length,
            itemBuilder: (context, i) => _CategoryCard(category: categories[i]),
          ),
          if (categories.length > 4)
            Center(
              child: TextButton.icon(
                onPressed: () => context.go('/shop'),
                icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                iconAlignment: IconAlignment.end,
                label: const Text('View All Categories'),
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category});
  final ShopCategory category;

  @override
  Widget build(BuildContext context) {
    final c = category;
    void open() => context.go('/shop/category/${c.slug}');
    final grid = c.images.length >= 4;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.body(size: 13.5, weight: FontWeight.w700, color: WebColors.textPrimary)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: WebColors.safety50, borderRadius: BorderRadius.circular(99)),
                // The site prints `e.count || 'New'`; its cards carry `itemCount`, so every badge reads "New".
                child: Text('New', style: AppFonts.body(size: 10, weight: FontWeight.w700, color: WebColors.safety600)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: grid
                ? GridView.count(
                    crossAxisCount: 2,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    children: [
                      for (final img in c.images.take(4))
                        GestureDetector(
                          onTap: open,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: AppNetworkImage(img, background: WebColors.bgSurfaceMuted),
                          ),
                        ),
                    ],
                  )
                : GestureDetector(
                    onTap: open,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: AppNetworkImage(c.image.isNotEmpty ? c.image : c.images.firstOrNull,
                          background: WebColors.bgSurfaceMuted),
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          GestureDetector(
            onTap: open,
            child: Row(
              children: [
                Text('Shop now', style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textBrand)),
                const SizedBox(width: 2),
                const Icon(Icons.chevron_right_rounded, size: 14, color: WebColors.textBrand),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `dye` quick links.
class _QuickLinks extends StatelessWidget {
  const _QuickLinks();

  @override
  Widget build(BuildContext context) {
    final links = [
      (Icons.local_shipping_outlined, 'Track Order', '/account/orders'),
      (Icons.local_fire_department_outlined, 'Deals', '/products?deals=true'),
      (Icons.layers_outlined, 'Categories', '/products'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(
        children: [
          for (final (icon, label, href) in links)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => openWebLink(context, href),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: WebColors.border),
                      ),
                      child: Column(
                        children: [
                          Icon(icon, size: 20, color: WebColors.safety600),
                          const SizedBox(height: 4),
                          Text(label,
                              style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Deals extends StatelessWidget {
  const _Deals({required this.deals});
  final List<HomeDeal> deals;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(vertical: 16),
      color: WebColors.bgHeader,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                const Icon(Icons.bolt_rounded, color: WebColors.safety400, size: 20),
                const SizedBox(width: 4),
                Expanded(
                  child: Text('Deals of the Day',
                      style: AppFonts.display(size: 19, weight: FontWeight.w700, color: Colors.white)),
                ),
                const _Countdown(),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: () => openWebLink(context, '/products?deals=true'),
                  child: Text('See all',
                      style: AppFonts.body(size: 12.5, weight: FontWeight.w600, color: WebColors.safety300)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 262,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: deals.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) => _DealCard(deal: deals[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class _DealCard extends StatelessWidget {
  const _DealCard({required this.deal});
  final HomeDeal deal;

  @override
  Widget build(BuildContext context) {
    final d = deal;
    final off = d.discount;
    return SizedBox(
      width: 156,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/product/${d.id}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AppNetworkImage(d.image.isEmpty ? null : d.image,
                        background: WebColors.bgSurfaceMuted, placeholderIcon: Icons.storefront_outlined),
                    if (off > 0)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration:
                              BoxDecoration(color: WebColors.bgAccent, borderRadius: BorderRadius.circular(6)),
                          child: Text('$off% OFF',
                              style: AppFonts.body(size: 10, weight: FontWeight.w700, color: Colors.white)),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 8, 9, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.body(size: 10.5, weight: FontWeight.w500, color: WebColors.textBrand)),
                    Text(d.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.textBody, height: 1.3)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(WebFmt.inr(d.price),
                              style: AppFonts.body(size: 14.5, weight: FontWeight.w700, color: WebColors.textPrimary)),
                          if (off > 0) ...[
                            const SizedBox(width: 4),
                            Text(WebFmt.inr(d.mrp),
                                style: AppFonts.body(size: 11, color: WebColors.textSubtle)
                                    .copyWith(decoration: TextDecoration.lineThrough)),
                          ],
                        ],
                      ),
                    ),
                    Text('/ ${d.unit}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.body(size: 11, color: WebColors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Ends in HH:MM:SS" — time left until midnight, ticking every second.
class _Countdown extends StatefulWidget {
  const _Countdown();

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _timer;
  String _left = untilMidnight(DateTime.now());

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _left = untilMidnight(DateTime.now())));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Text('Ends in $_left', style: AppFonts.mono(size: 11, color: WebColors.safety300));
}

class _Stats extends StatelessWidget {
  const _Stats();

  static const _items = [
    (Icons.calendar_month_outlined, '2016', 'Founded', ['10+ years', 'of experience']),
    (Icons.apartment_outlined, '2.5K+', 'Projects Delivered', ['Construction sites', 'served successfully']),
    (Icons.thumb_up_alt_outlined, '98%', 'Client Satisfaction', ['Trusted by builders', 'across Tamil Nadu']),
    (Icons.factory_outlined, '300+', 'MANUFACTURING PARTNERS', ['In funding secured', 'for our clients']),
    (Icons.inventory_2_outlined, '500+', 'REGISTERED VENDORS', ['Manufacturers', 'suppliers onboard']),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (icon, title, subtitle, lines) in _items)
            Builder(
              builder: (context) => SizedBox(
                width: (MediaQuery.sizeOf(context).width - 34) / 2,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: WebColors.border),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 16, color: WebColors.safety600),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(subtitle,
                                style: AppFonts.body(size: 10.5, weight: FontWeight.w600, color: WebColors.textMuted)),
                            Text(title,
                                style: AppFonts.display(size: 20, weight: FontWeight.w700, color: WebColors.textPrimary)),
                            for (final l in lines)
                              Text(l, style: AppFonts.body(size: 11, color: WebColors.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `ic` — "Planning A Big Project?" banner opening the bulk quotation form.
class _BulkQuoteBanner extends StatelessWidget {
  const _BulkQuoteBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: WebColors.bgHeader, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: WebColors.safety500, borderRadius: BorderRadius.circular(99)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.sell_outlined, size: 11, color: Colors.white),
                const SizedBox(width: 4),
                Text('Wholesale Pricing', style: AppFonts.body(size: 11, weight: FontWeight.w700, color: Colors.white)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text('Planning A Big Project?',
              style: AppFonts.display(size: 22, weight: FontWeight.w700, color: Colors.white)),
          const SizedBox(height: 6),
          Text(
            'Get special wholesale prices on orders above ₹50,000. We supply cement, TMT steel, and M-Sand directly '
            'to your site anywhere in Tamil Nadu.',
            style: AppFonts.body(size: 13, color: const Color(0xFFCBD5E1), height: 1.5),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: () => context.push('/bulk-quote'),
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            iconAlignment: IconAlignment.end,
            label: const Text('Request Bulk Quote'),
          ),
        ],
      ),
    );
  }
}

/// `ac` — "Free Material Calculator" promo with its sample estimate card.
class _CalculatorPromo extends StatelessWidget {
  const _CalculatorPromo();

  @override
  Widget build(BuildContext context) {
    Widget mockStat(String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppFonts.body(size: 10.5, color: WebColors.textMuted)),
              Text(value, style: AppFonts.mono(size: 14, weight: FontWeight.w700, color: WebColors.textPrimary)),
            ],
          ),
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('PLAN BEFORE YOU ORDER',
              style: AppFonts.body(size: 11, weight: FontWeight.w700, letterSpacing: 1.2, color: WebColors.safety600)),
          const SizedBox(height: 4),
          Text('Free Material Calculator',
              style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary)),
          const SizedBox(height: 6),
          Text(
            '5 calculators in one — cement bags, paint litres, AAC blocks, TMT steel weight, and waterproofing. '
            'Instant estimates, live prices, and one-tap RFQ.',
            style: AppFonts.body(size: 13, color: WebColors.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in const ['Cement Bags', 'Paint Litres', 'AAC Blocks', 'TMT Steel Weight', 'Waterproofing'])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: WebColors.bgSurfaceMuted,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: WebColors.border),
                  ),
                  child: Text(item,
                      style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: WebColors.textSecondary)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: WebColors.safety500),
            onPressed: () => openMaterialCalculator(context),
            icon: const Icon(Icons.calculate_outlined, size: 16),
            label: const Text('Open Material Calculator'),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: WebColors.bgMain,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: WebColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calculate_outlined, size: 12, color: WebColors.textMuted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text('Cement Bags',
                          style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.textPrimary)),
                    ),
                    Text('Live', style: AppFonts.body(size: 11, weight: FontWeight.w700, color: const Color(0xFF059669))),
                  ],
                ),
                const SizedBox(height: 10),
                Row(children: [mockStat('Slab Volume', '12.5 m³'), mockStat('Mix Ratio', '1 : 2 : 4')]),
                const SizedBox(height: 10),
                Text('Estimated Requirement', style: AppFonts.body(size: 10.5, color: WebColors.textMuted)),
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: '240 '),
                    TextSpan(text: 'bags', style: AppFonts.body(size: 12, color: WebColors.textMuted)),
                  ]),
                  style: AppFonts.display(size: 24, weight: FontWeight.w700, color: WebColors.textPrimary),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: const LinearProgressIndicator(
                    value: 0.82,
                    minHeight: 6,
                    color: WebColors.safety500,
                    backgroundColor: WebColors.border,
                  ),
                ),
                const SizedBox(height: 6),
                Text('82% of stock reserved for same-week dispatch',
                    style: AppFonts.body(size: 11, color: WebColors.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `oc` — "Material Dispatcher": pick a category and delivery district.
class _Dispatcher extends StatefulWidget {
  const _Dispatcher({required this.categories});
  final List<ShopCategory> categories;

  @override
  State<_Dispatcher> createState() => _DispatcherState();
}

class _DispatcherState extends State<_Dispatcher> {
  String _category = '';
  String _area = '';

  static const _pins = [
    ('Chennai', 'https://www.google.com/maps/search/?api=1&query=Chennai%2C+Tamil+Nadu'),
    ('Coimbatore', 'https://www.google.com/maps/search/?api=1&query=Coimbatore%2C+Tamil+Nadu'),
    ('Erode', 'https://www.google.com/maps/search/?api=1&query=Erode%2C+Tamil+Nadu'),
    ('Krishnagiri', 'https://www.google.com/maps/search/?api=1&query=Krishnagiri%2C+Tamil+Nadu'),
  ];

  Widget _select(String label, String value, String empty, List<String> options, ValueChanged<String> onChanged) {
    return WebDropdownField<String>(
      initialValue: value,
      isExpanded: true,
      menuMaxHeight: 380,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
      items: [
        DropdownMenuItem(value: '', child: Text(empty)),
        for (final o in options) DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (v) => onChanged(v ?? ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('MATERIAL DISPATCHER',
              style: AppFonts.body(size: 11, weight: FontWeight.w700, letterSpacing: 1.2, color: WebColors.safety600)),
          const SizedBox(height: 4),
          Text('Site Ready When You Need It.',
              style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary)),
          const SizedBox(height: 6),
          Text(
            'Explore 1,850+ materials across our catalogue, pick a category, and get scheduled delivery straight to your site.',
            style: AppFonts.body(size: 13, color: WebColors.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 14),
          _select('Category', _category, 'Choose', [for (final c in widget.categories) c.name],
              (v) => setState(() => _category = v)),
          const SizedBox(height: 10),
          _select('Delivery Area', _area, 'Select District', tamilNaduDistricts, (v) => setState(() => _area = v)),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => openWebLink(context, _category.isEmpty ? '/products' : '/category/${webSlug(_category)}'),
            child: const Icon(Icons.arrow_forward_rounded, size: 16),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, url) in _pins)
                ActionChip(
                  avatar: const Icon(Icons.location_on_rounded, size: 14, color: WebColors.safety600),
                  label: Text(label),
                  onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// `sc` — community banner with the WhatsApp link.
class _Community extends StatelessWidget {
  const _Community();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: WebColors.bgHeader, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('BUILD TOGETHER WITH RPC',
              style: AppFonts.body(size: 11, weight: FontWeight.w700, letterSpacing: 1.2, color: WebColors.safety300)),
          const SizedBox(height: 4),
          Text("Join Tamil Nadu's Trusted Building Materials Network",
              style: AppFonts.display(size: 21, weight: FontWeight.w700, color: Colors.white)),
          const SizedBox(height: 8),
          Text(
            'Connect with verified suppliers, contractors, builders, engineers, and homeowners on one platform. Source '
            'quality building materials, compare quotations, and grow your business with RPC Builders Supply.',
            style: AppFonts.body(size: 13, color: const Color(0xFFCBD5E1), height: 1.5),
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: WebColors.safety500),
            onPressed: () => launchUrl(Uri.parse('https://wa.me/919876543210'), mode: LaunchMode.externalApplication),
            child: const Text('Join Community'),
          ),
        ],
      ),
    );
  }
}

class _Videos extends StatelessWidget {
  const _Videos({required this.videos});
  final List<HomeVideo> videos;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hear It From Our Customers',
                    style: AppFonts.display(size: 21, weight: FontWeight.w700, color: WebColors.textPrimary)),
                const SizedBox(height: 4),
                Text(
                  'Real sites, real deliveries — a quick look at builders across Tamil Nadu using RPC Builders Supply.',
                  style: AppFonts.body(size: 13, color: WebColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 260,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: videos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final v = videos[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    final uri = Uri.tryParse(v.video);
                    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                  child: Container(
                    width: 160,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: WebColors.slate900, borderRadius: BorderRadius.circular(16)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Align(
                          alignment: Alignment.topRight,
                          child: CircleAvatar(
                            radius: 13,
                            backgroundColor: Colors.white24,
                            child: Icon(Icons.play_arrow_rounded, size: 16, color: Colors.white),
                          ),
                        ),
                        const Spacer(),
                        Text(v.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.body(size: 13, weight: FontWeight.w700, color: Colors.white)),
                        Row(
                          children: [
                            const Icon(Icons.location_on_outlined, size: 10, color: Colors.white70),
                            const SizedBox(width: 2),
                            Flexible(
                              child: Text(v.city,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppFonts.body(size: 11, color: Colors.white70)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Testimonials extends StatelessWidget {
  const _Testimonials({required this.reviews});
  final List<HomeReview> reviews;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TESTIMONIALS',
                    style: AppFonts.body(
                        size: 11, weight: FontWeight.w700, letterSpacing: 1.2, color: WebColors.safety600)),
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'Satisfied Customers Are '),
                    TextSpan(text: 'Our Best Ads', style: TextStyle(color: WebColors.safety500)),
                  ]),
                  style: AppFonts.display(size: 21, weight: FontWeight.w700, color: WebColors.textPrimary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 230,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: reviews.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final r = reviews[i];
                return Container(
                  width: 280,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: WebColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.format_quote_rounded, size: 20, color: WebColors.safety500),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Text('"${r.quote}"',
                            overflow: TextOverflow.fade,
                            style: AppFonts.body(size: 12.5, color: WebColors.textSecondary, height: 1.5)),
                      ),
                      const Divider(height: 16),
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 15,
                            backgroundColor: WebColors.brand100,
                            child: Text(r.name.isEmpty ? '' : r.name.substring(0, 1),
                                style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.brand700)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppFonts.body(size: 12.5, weight: FontWeight.w700, color: WebColors.textPrimary)),
                                Text(r.role,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppFonts.body(size: 11, color: WebColors.textMuted)),
                              ],
                            ),
                          ),
                          for (var s = 0; s < 5; s++)
                            Icon(s < r.rating ? Icons.star_rounded : Icons.star_outline_rounded,
                                size: 13, color: const Color(0xFFF59E0B)),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// `cc` — "Got A Question For RPC?": callback number form and the FAQ list.
class _Faq extends StatefulWidget {
  const _Faq();

  @override
  State<_Faq> createState() => _FaqState();
}

class _FaqState extends State<_Faq> {
  final _mobile = TextEditingController();
  bool _sending = false;
  bool _sent = false;
  int _open = 0;

  static const _faqs = [
    (Icons.home_outlined, 'What is RPC Builders Supply?',
        "We're a bulk construction materials supplier based in Tamil Nadu, stocking cement, steel, aggregates, plumbing, electrical, and safety equipment for contractors and site teams."),
    (Icons.local_shipping_outlined, 'How do I book a delivery?',
        "Add materials to your quote from the Products page, then submit an RFQ with your delivery address. We'll confirm a dispatch window within a few hours."),
    (Icons.inventory_2_outlined, 'What kind of materials do you stock?',
        'Over 1,850 SKUs across cement & concrete, steel & rebar, bricks & blocks, aggregates, plumbing, electrical supplies, tools, and safety gear.'),
    (Icons.handshake_outlined, 'Can I become a supplier vendor?',
        'Yes — head to the Vendor Registration page and submit your company details. Our vendor relations team reviews applications within 2 business days.'),
  ];

  @override
  void dispose() {
    _mobile.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final p = _mobile.text;
    if (p.length != 10) {
      showSnack(context, 'Please enter a valid 10-digit mobile number');
      return;
    }
    setState(() => _sending = true);
    try {
      await submitCallbackNumber(context.read<ApiClient>(), p);
      if (!mounted) return;
      _mobile.clear();
      setState(() => _sent = true);
      showSnack(context, 'Thank you! We will reach out to you shortly.');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message.isEmpty ? 'Could not submit your request. Please try again.' : e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 22, 12, 0),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.help_outline_rounded, size: 14, color: WebColors.safety600),
              const SizedBox(width: 4),
              Text('FAQ', style: AppFonts.body(size: 11.5, weight: FontWeight.w700, color: WebColors.safety600)),
            ],
          ),
          const SizedBox(height: 6),
          Text('Got A Question For RPC?',
              style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary)),
          const SizedBox(height: 4),
          Text('If there are questions you want to ask, we will answer all your questions.',
              style: AppFonts.body(size: 13, color: WebColors.textSecondary)),
          const SizedBox(height: 14),
          if (_sent)
            Row(
              children: [
                const Icon(Icons.check_circle_outline_rounded, size: 18, color: Color(0xFF059669)),
                const SizedBox(width: 6),
                Text("Thanks — we'll be in touch shortly.",
                    style: AppFonts.body(size: 13, weight: FontWeight.w600, color: const Color(0xFF047857))),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _mobile,
                    enabled: !_sending,
                    keyboardType: TextInputType.number,
                    maxLength: 10,
                    onChanged: (v) {
                      final digits = v.replaceAll(RegExp(r'\D'), '');
                      if (digits != v) _mobile.value = TextEditingValue(text: digits);
                    },
                    decoration: InputDecoration(
                      hintText: 'Enter your mobile number',
                      counterText: '',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _sending ? null : _submit,
                  child: Text(_sending ? 'Sending...' : 'Submit'),
                ),
              ],
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final (icon, text) in const [
                (Icons.shield_outlined, 'IS-certified stock'),
                (Icons.groups_outlined, '310+ active accounts'),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 13, color: WebColors.textMuted),
                    const SizedBox(width: 4),
                    Text(text, style: AppFonts.body(size: 12, color: WebColors.textSecondary)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < _faqs.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: _open == i ? WebColors.brand50 : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _open == i ? WebColors.brand200 : WebColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _open = _open == i ? -1 : i),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(_faqs[i].$1, size: 16, color: _open == i ? WebColors.safety500 : WebColors.textMuted),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(_faqs[i].$2,
                                style: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.textPrimary)),
                          ),
                          Icon(_open == i ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                              size: 18, color: WebColors.textMuted),
                        ],
                      ),
                    ),
                  ),
                  if (_open == i)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(38, 0, 12, 12),
                      child: Text(_faqs[i].$3,
                          style: AppFonts.body(size: 12.5, color: WebColors.textSecondary, height: 1.5)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
