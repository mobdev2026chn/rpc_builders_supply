import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/catalog.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../widgets/customer_widgets.dart';
import 'catalog_web.dart';
import '../../../widgets/web_dropdown.dart';

class _Data {
  _Data(this.categories, this.products);
  final List<ProductCategory> categories;
  final List<Product> products;
}

/// A category: the sub-category cards of the website's category page (`Vw`),
/// or — with `?sub=` (`all` for every product), or when the category has no
/// sub-categories — the product list of its sub-category page (`zw`).
class CategoryScreen extends StatelessWidget {
  const CategoryScreen({super.key, required this.slug, this.initialSub});

  final String slug;
  final String? initialSub;

  Future<_Data> _load(CatalogRepository repo) async {
    final results = await Future.wait([repo.categories(), repo.products()]);
    return _Data(results[0] as List<ProductCategory>, results[1] as List<Product>);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<CatalogRepository>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Products'),
        actions: [IconButton(onPressed: () => context.go('/cart'), icon: const CartBadgeIcon())],
      ),
      body: AsyncBuilder<_Data>(
        load: () => _load(repo),
        builder: (context, data, reload) {
          Future<void> refresh() async {
            repo.clear();
            await reload();
          }

          final record = findCategory(data.categories, slug);
          final sub = (initialSub ?? '').trim();
          if (sub.isEmpty) {
            final products = categoryProducts(data.products, slug, record);
            final subs = subCategoryEntries(record, products);
            if (subs.isNotEmpty) {
              return _SubCategoriesView(
                slug: slug,
                record: record,
                products: products,
                subs: subs,
                onRefresh: refresh,
              );
            }
          }
          return _ProductsView(
            slug: slug,
            sub: sub.isEmpty ? 'all' : sub,
            record: record,
            all: data.products,
            onRefresh: refresh,
          );
        },
      ),
    );
  }
}

String _title(ProductCategory? record, List<Product> products, String slug) {
  final t = categoryTitle(record);
  if (t.isNotEmpty) return t;
  if (products.isNotEmpty) return webCategory(products.first).trim();
  return titleFromSlug(slug.isEmpty ? 'Category' : slug);
}

Future<void> _copyLink(BuildContext context, String path, String message) async {
  await Clipboard.setData(ClipboardData(text: '${AppConfig.serverOrigin}$path'));
  if (context.mounted) showSnack(context, message);
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.parts, required this.onShare, required this.shareLabel});

  /// Label and tap action; the last one is the current page.
  final List<(String, VoidCallback?)> parts;
  final VoidCallback onShare;
  final String shareLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              for (var i = 0; i < parts.length; i++) ...[
                if (i > 0) Text('/', style: AppFonts.body(size: 12, color: WebColors.textSubtle)),
                GestureDetector(
                  onTap: parts[i].$2,
                  child: Text(
                    parts[i].$1,
                    style: AppFonts.body(
                      size: 12,
                      weight: i == parts.length - 1 ? FontWeight.w700 : FontWeight.w500,
                      color: i == parts.length - 1 ? WebColors.textPrimary : WebColors.textMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        TextButton.icon(
          onPressed: onShare,
          icon: const Icon(Icons.share_outlined, size: 15),
          label: Text(shareLabel),
        ),
      ],
    );
  }
}

/// `Vw`: sub-category cards of one category.
class _SubCategoriesView extends StatelessWidget {
  const _SubCategoriesView({
    required this.slug,
    required this.record,
    required this.products,
    required this.subs,
    required this.onRefresh,
  });

  final String slug;
  final ProductCategory? record;
  final List<Product> products;
  final List<SubCategoryEntry> subs;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final title = _title(record, products, slug);
    final recordImage = record == null ? null : categoryImages([record!]).values.firstOrNull;
    final fallback = recordImage ??
        products.map((p) => p.image).nonNulls.firstOrNull ??
        'https://placehold.co/600x400/f8fafc/94a3b8?text=RPC+Category';
    final n = subs.length, d = products.length;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 0),
              child: _Breadcrumb(
                parts: [('Products', () => context.go('/shop')), (title, null)],
                shareLabel: 'Share Category',
                onShare: () => _copyLink(context, '/category/$slug', 'Category link copied'),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Pill(icon: Icons.category_outlined, text: '$title Categories'),
                  const SizedBox(height: 6),
                  Text(
                    'Browse $title Sub Categories',
                    style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  // Text(
                  //   'Select a sub category below to view matching products, grades, and live wholesale quotes.',
                  //   style: AppFonts.body(size: 12.5, color: WebColors.textSecondary, height: 1.4),
                  // ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _Pill(text: '$n ${n == 1 ? 'Sub Category' : 'Sub Categories'}'),
                      if (d > 0) _Pill(text: '$d ${d == 1 ? 'Product' : 'Products'}'),
                    ],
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
              delegate: SliverChildBuilderDelegate((context, i) {
                final s = subs[i];
                return _SubCard(
                  entry: s,
                  image: s.image ?? fallback,
                  onTap: () => context.push('/shop/category/$slug?sub=${Uri.encodeQueryComponent(s.slug)}'),
                );
              }, childCount: subs.length),
            ),
          ),
          if (d > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/shop/category/$slug?sub=all'),
                  icon: const Icon(Icons.grid_view_rounded, size: 16),
                  label: Text('View All $title Products ($d)'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SubCard extends StatelessWidget {
  const _SubCard({required this.entry, required this.image, required this.onTap});
  final SubCategoryEntry entry;
  final String image;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = entry.count;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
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
                    AppNetworkImage(image, background: WebColors.bgSurfaceMuted),
                    if (c > 0)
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
                            '$c ${c == 1 ? 'item' : 'items'}',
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
                            entry.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.display(size: 15, weight: FontWeight.w700, color: WebColors.textPrimary),
                          ),
                          Text(
                            c > 0 ? '$c ${c == 1 ? 'Product available' : 'Products available'}' : '0 products',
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

class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: WebColors.safety50, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: WebColors.safety700), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.body(size: 11, weight: FontWeight.w700, color: WebColors.safety700),
            ),
          ),
        ],
      ),
    );
  }
}

/// `zw`: products of a sub-category (or of the whole category for `all`)
/// with search, brand, grade and sort.
class _ProductsView extends StatefulWidget {
  const _ProductsView({
    required this.slug,
    required this.sub,
    required this.record,
    required this.all,
    required this.onRefresh,
  });

  final String slug;
  final String sub;
  final ProductCategory? record;
  final List<Product> all;
  final Future<void> Function() onRefresh;

  @override
  State<_ProductsView> createState() => _ProductsViewState();
}

class _ProductsViewState extends State<_ProductsView> {
  final _search = TextEditingController();
  String _brand = 'all', _grade = 'all', _sort = 'relevance';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _filtered => _search.text.isNotEmpty || _brand != 'all' || _grade != 'all' || _sort != 'relevance';

  void _reset() {
    _search.clear();
    setState(() {
      _brand = 'all';
      _grade = 'all';
      _sort = 'relevance';
    });
  }

  @override
  Widget build(BuildContext context) {
    final slug = widget.slug;
    final record = widget.record;
    final w = categoryProducts(widget.all, slug, record, matchName: true);
    final title = _title(record, w, slug);
    final entries = subCategoryEntries(record, w);
    final x = widget.sub == 'all' ? 'all' : iwSlug(widget.sub);
    String subName() {
      if (x == 'all') return 'All Products';
      final e = entries.where((e) => e.slug == x).firstOrNull;
      if (e != null) return e.name;
      final p = w.where((p) => iwSlug(pageSubCategory(p)) == x).firstOrNull;
      return p != null ? pageSubCategory(p) : titleFromSlug(widget.sub);
    }

    final d = subName();
    final inSub = x == 'all'
        ? w
        : w.where((p) {
            final t = pageSubCategory(p);
            return t.isNotEmpty && (iwSlug(t) == x || t.toLowerCase() == d.toLowerCase());
          }).toList();
    final brands = brandOptions(inSub);
    final grades = gradeOptions(inSub);
    if (!brands.contains(_brand)) _brand = 'all';
    if (!grades.contains(_grade)) _grade = 'all';
    final list = filterSubCategoryProducts(inSub, search: _search.text, brand: _brand, grade: _grade, sort: _sort);
    final n = list.length;

    void openSub(String s) => context.push('/shop/category/$slug?sub=${Uri.encodeQueryComponent(s)}');

    Widget select(String label, String value, List<(String, String)> options, ValueChanged<String> onChanged) {
      return WebDropdownField<String>(
        key: ValueKey('$label$value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(isDense: true, labelText: label),
        items: [for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2))],
        onChanged: (v) => setState(() => onChanged(v ?? 'all')),
      );
    }

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 0),
              child: _Breadcrumb(
                parts: [
                  ('Products', () => context.go('/shop')),
                  (title, x == 'all' ? null : () => openSub('all')),
                  (d, null),
                ],
                shareLabel: 'Share',
                onShare: () => _copyLink(
                  context,
                  '/category/$slug/${widget.sub == 'all' ? 'all' : x}',
                  'Page link copied to clipboard!',
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [_Pill(icon: Icons.category_outlined, text: title), const _Pill(text: 'Sub Category')],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          d,
                          style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        children: [
                          Text(
                            '$n',
                            style: AppFonts.display(size: 20, weight: FontWeight.w700, color: WebColors.safety600),
                          ),
                          Text(
                            n == 1 ? 'Product Listed' : 'Products Listed',
                            style: AppFonts.body(size: 10.5, color: WebColors.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      // text: 'Browse verified ',
                      children: [
                        TextSpan(text: d, style: const TextStyle(fontWeight: FontWeight.w700)),
                        // const TextSpan(
                        //   text: ' supplies. Click any product to inspect specifications, test reports, or request '
                        //       'customized bulk wholesale quotations.',
                        // ),
                      ],
                    ),
                    style: AppFonts.body(size: 12.5, color: WebColors.textSecondary, height: 1.4),
                  ),
                  if (entries.length > 1) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Other Sub Categories in $title:',
                      style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textMuted),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _SubChip(
                            label: 'All Products (${w.length})',
                            selected: x == 'all',
                            onTap: x == 'all' ? null : () => openSub('all'),
                          ),
                          for (final e in entries)
                            _SubChip(
                              label: e.count > 0 ? '${e.name} (${e.count})' : e.name,
                              selected: x == e.slug,
                              onTap: x == e.slug ? null : () => openSub(e.slug),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    style: AppFonts.body(size: 14, color: WebColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Search $d...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (brands.isNotEmpty) ...[
                    select('Brand:', _brand, [
                      ('all', 'All Brands (${brands.length})'),
                      for (final b in brands) (b, b),
                    ], (v) => _brand = v),
                    const SizedBox(height: 10),
                  ],
                  if (grades.isNotEmpty) ...[
                    select('Grade:', _grade, [
                      ('all', 'All Grades (${grades.length})'),
                      for (final g in grades) (g, g),
                    ], (v) => _grade = v),
                    const SizedBox(height: 10),
                  ],
                  select('Sort:', _sort, [for (final s in subCategorySorts) (s.$1, s.$2)], (v) => _sort = v),
                  if (_filtered)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _reset,
                        icon: const Icon(Icons.close_rounded, size: 15),
                        label: const Text('Reset'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (list.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.inventory_2_outlined, size: 34, color: WebColors.textSubtle),
                    const SizedBox(height: 8),
                    Text(
                      'No Products Found in $d',
                      textAlign: TextAlign.center,
                      style: AppFonts.display(size: 18, weight: FontWeight.w700, color: WebColors.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _filtered
                          ? 'No products matched your active search or filters. Try resetting the filters.'
                          : 'There are currently no products listed under this subcategory. Check back soon or '
                                'browse all category products.',
                      textAlign: TextAlign.center,
                      style: AppFonts.body(size: 13, color: WebColors.textSecondary, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        if (_filtered)
                          FilledButton.icon(
                            onPressed: _reset,
                            icon: const Icon(Icons.close_rounded, size: 16),
                            label: const Text('Clear All Filters'),
                          )
                        else
                          FilledButton(onPressed: () => openSub('all'), child: Text('View All $title Products')),
                        OutlinedButton.icon(
                          onPressed: () => context.go('/shop'),
                          icon: const Icon(Icons.arrow_back_rounded, size: 16),
                          label: const Text('All Products'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            ProductGrid(products: list, categoryTitle: title, subCategoryName: d),
        ],
      ),
    );
  }
}

class _SubChip extends StatelessWidget {
  const _SubChip({required this.label, required this.selected, this.onTap});
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        selectedColor: WebColors.safety500,
        labelStyle: AppFonts.body(
          size: 12,
          weight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? WebColors.textPrimary : WebColors.textSecondary,
        ),
        onSelected: (_) => onTap?.call(),
      ),
    );
  }
}
