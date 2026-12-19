import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/catalog.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../calculator/material_calculator_screen.dart';
import '../widgets/web_format.dart';
import 'catalog_web.dart';
import '../../../widgets/web_dropdown.dart';

class _Data {
  _Data(this.categories, this.products);
  final List<ProductCategory> categories;
  final List<Product> products;
}

/// `!!product.isDeal`.
bool _isDeal(Product p) {
  final v = p.raw['isDeal'];
  return !(v == null || v == false || v == 0 || v == '');
}

/// The website's products page (`Dye`): "Now browsing" hero, calculator strip,
/// title with counts, search, sort, active filter chips, then either the
/// category cards (no filter) or one card per matching product.
class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key, this.initialQuery = '', this.deals = false});

  final String initialQuery;
  final bool deals;

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  late final TextEditingController _search = TextEditingController(text: widget.initialQuery);
  late String _query = widget.initialQuery.trim();
  late bool _deals = widget.deals;
  String _sort = 'relevance';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String value) => setState(() => _query = value.trim());

  void _clearQuery() {
    _search.clear();
    _setQuery('');
  }

  void _clearAll() {
    _search.clear();
    setState(() {
      _query = '';
      _sort = 'relevance';
      _deals = false;
    });
  }

  Future<_Data> _load(CatalogRepository repo) async {
    final results = await Future.wait([repo.categories(), repo.products()]);
    return _Data(results[0] as List<ProductCategory>, results[1] as List<Product>);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<CatalogRepository>();
    return AsyncBuilder<_Data>(
      load: () => _load(repo),
      builder: (context, data, reload) {
        final all = data.products;
        final noFilter = _query.isEmpty && !_deals && _sort == 'relevance';
        var matches = all.where((p) => matchesSearch(p, _query)).toList();
        if (_deals) matches = matches.where(_isDeal).toList();
        final cards = searchCards(sortProducts(matches, _sort), categoryImages(data.categories));
        final browse = browseCategories(data.categories, all);
        final images = categoryImages(data.categories).values;
        final heroImage = images.isNotEmpty ? images.first : browse.where((c) => c.image != null).firstOrNull?.image;
        final count = noFilter ? all.length : cards.length;
        final countLabel = noFilter
            ? '$count product${count == 1 ? '' : 's'} available'
            : '$count product${count == 1 ? '' : 's'} found';

        return RefreshIndicator(
          onRefresh: () async {
            repo.clear();
            await reload();
          },
          child: CustomScrollView(
            slivers: [
              if (!_deals) SliverToBoxAdapter(child: _NowBrowsing(image: heroImage)),
              const SliverToBoxAdapter(child: _CalculatorStrip()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _deals ? "Today's Deals" : 'All Products',
                        style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary),
                      ),
                      if (_query.isNotEmpty)
                        Text.rich(
                          TextSpan(
                            text: 'Showing results for ',
                            children: [
                              TextSpan(
                                text: '“$_query”',
                                style: const TextStyle(fontWeight: FontWeight.w700, color: WebColors.textPrimary),
                              ),
                            ],
                          ),
                          style: AppFonts.body(size: 13, color: WebColors.textSecondary),
                        ),
                      Text(countLabel, style: AppFonts.body(size: 12.5, color: WebColors.textMuted)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        onChanged: _setQuery,
                        onSubmitted: _setQuery,
                        style: AppFonts.body(size: 14, color: WebColors.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Search products or specs...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: _clearQuery),
                        ),
                      ),
                      const SizedBox(height: 10),
                      WebDropdownField<String>(
                        key: ValueKey(_sort),
                        initialValue: _sort,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true),
                        items: [
                          for (final s in productsPageSorts) DropdownMenuItem(value: s.$1, child: Text(s.$2)),
                        ],
                        onChanged: (v) => setState(() => _sort = v ?? 'relevance'),
                      ),
                      if (_query.isNotEmpty || _deals) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (_query.isNotEmpty) InputChip(label: Text('“$_query”'), onDeleted: _clearQuery),
                            if (_deals)
                              InputChip(label: const Text('Deals'), onDeleted: () => setState(() => _deals = false)),
                            TextButton.icon(
                              onPressed: _clearAll,
                              icon: const Icon(Icons.close_rounded, size: 16),
                              label: const Text('Clear all'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (noFilter) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 18, 14, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Browse Product Categories',
                          style: AppFonts.display(size: 18, weight: FontWeight.w700, color: WebColors.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Select a category below to view matching products and filter by brand or specifications.',
                          style: AppFonts.body(size: 12.5, color: WebColors.textSecondary, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.all(12),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.8,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => _CategoryCard(category: browse[i]),
                      childCount: browse.length,
                    ),
                  ),
                ),
              ] else if (cards.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.all(12),
                  sliver: SliverLayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.crossAxisExtent;
                      final columns = width > 640 ? 4 : (width > 420 ? 3 : 2);
                      final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
                      return SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          mainAxisExtent: (width - (columns - 1) * 10) / columns + 120 * scale,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => _ProductCard(card: cards[i]),
                          childCount: cards.length,
                        ),
                      );
                    },
                  ),
                )
              else
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('🔍', style: TextStyle(fontSize: 34)),
                        const SizedBox(height: 8),
                        Text(
                          'No products found',
                          style: AppFonts.display(size: 18, weight: FontWeight.w700, color: WebColors.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _query.isNotEmpty
                              ? 'No products found matching “$_query”.'
                              : 'No products currently available.',
                          textAlign: TextAlign.center,
                          style: AppFonts.body(size: 13, color: WebColors.textSecondary),
                        ),
                        const SizedBox(height: 14),
                        FilledButton(onPressed: _clearAll, child: const Text('View All Products')),
                      ],
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],
          ),
        );
      },
    );
  }
}

/// `wye` for the page without a category: "All Products & Materials".
class _NowBrowsing extends StatelessWidget {
  const _NowBrowsing({required this.image});
  final String? image;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: WebColors.bgHeader, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NOW BROWSING',
                  style: AppFonts.body(
                    size: 10.5,
                    weight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: WebColors.textAccentLight,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'All Products & Materials',
                  style: AppFonts.display(size: 20, weight: FontWeight.w700, color: Colors.white, height: 1.2),
                ),
                const SizedBox(height: 4),
                Text(
                  'Certified construction materials & technical specifications',
                  style: AppFonts.body(size: 12.5, color: const Color(0xFFCBD5E1), height: 1.4),
                ),
              ],
            ),
          ),
          if (image != null) ...[
            const SizedBox(width: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AppNetworkImage(image, width: 76, height: 76),
            ),
          ],
        ],
      ),
    );
  }
}

/// `Tye`: the material calculator strip with its quick-launch categories.
class _CalculatorStrip extends StatelessWidget {
  const _CalculatorStrip();

  static const _quick = [
    ('Cement Bags', 'Cement'),
    ('TMT Steel & BOM', 'Steel & Rebar'),
    ('Sand & Aggregates', 'Blue Metal'),
    ('Clay Bricks', 'Bricks'),
    ('AAC Blocks', 'Blocks'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.calculate_outlined, size: 20, color: WebColors.safety600),
              Text(
                'Civil Material & Quantity Calculator',
                style: AppFonts.display(size: 15.5, weight: FontWeight.w700, color: WebColors.textPrimary),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: WebColors.safety50, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  'Live Catalogue Rates',
                  style: AppFonts.body(size: 10, weight: FontWeight.w700, color: WebColors.safety700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Calculate exact bags, tonnes, brass, lorry loads, or square footage for your site. Add direct to Quote '
            'Request (RFQ) or Cart with verified Indian market standards.',
            style: AppFonts.body(size: 12.5, color: WebColors.textSecondary, height: 1.45),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () => openMaterialCalculator(context),
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            label: const Text('Open Calculator Suite'),
          ),
          const SizedBox(height: 10),
          Text('Quick Launch:', style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textMuted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final q in _quick)
                ActionChip(
                  avatar: const Icon(Icons.calculate_outlined, size: 15),
                  label: Text(q.$1),
                  onPressed: () => openMaterialCalculator(context, category: q.$2),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A "Browse Product Categories" card.
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category});
  final BrowseCategory category;

  @override
  Widget build(BuildContext context) {
    final c = category;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/shop/category/${c.slug}'),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: WebColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    c.image != null
                        ? AppNetworkImage(c.image, background: WebColors.bgSurfaceMuted)
                        : const ColoredBox(
                            color: WebColors.bgSurfaceMuted,
                            child: Center(child: Text('📦', style: TextStyle(fontSize: 30))),
                          ),
                    if (c.count > 0)
                      Positioned(
                        right: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${c.count} ${c.count == 1 ? 'item' : 'items'}',
                            style: AppFonts.body(size: 10, weight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.display(size: 15, weight: FontWeight.w700, color: WebColors.textPrimary),
                          ),
                          Text(
                            c.priceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: WebColors.textBrand),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 18, color: WebColors.safety500),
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

/// `Cye`: image, "% OFF", brand / category, name, price (or price range),
/// "Calculate" for materials the calculator covers, and "Details".
class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.card});
  final SearchCardData card;

  @override
  Widget build(BuildContext context) {
    final p = card.product;
    void open() => context.push('/product/${p.id}');
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: WebColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: InkWell(
                onTap: open,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AppNetworkImage(
                      card.image ?? 'https://placehold.co/400x400/f8fafc/94a3b8?text=RPC+Product',
                      background: WebColors.bgSurfaceMuted,
                    ),
                    if (card.discount > 0)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(color: WebColors.bgAccent, borderRadius: BorderRadius.circular(6)),
                          child: Text(
                            '${card.discount}% OFF',
                            style: AppFonts.body(size: 10, weight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.body(size: 10.5, weight: FontWeight.w600, color: WebColors.textBrand),
                  ),
                  GestureDetector(
                    onTap: open,
                    child: Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.textBody, height: 1.3),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      card.priceLabel(WebFmt.inr),
                      style: AppFonts.body(size: 14, weight: FontWeight.w700, color: WebColors.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (card.showCalculate) ...[
                        Expanded(
                          child: _SmallButton(
                            label: 'Calculate',
                            outlined: true,
                            onTap: () {
                              final cat = webCategory(p);
                              openMaterialCalculator(context, category: cat.isEmpty ? 'Cement' : cat, productId: p.id);
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(child: _SmallButton(label: 'Details', onTap: open)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.label, required this.onTap, this.outlined = false});
  final String label;
  final VoidCallback onTap;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: outlined ? Colors.white : WebColors.bgAccent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 30,
          alignment: Alignment.center,
          decoration: outlined
              ? BoxDecoration(border: Border.all(color: WebColors.border), borderRadius: BorderRadius.circular(8))
              : null,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: AppFonts.body(
                size: 11.5,
                weight: FontWeight.w700,
                color: outlined ? WebColors.textPrimary : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
