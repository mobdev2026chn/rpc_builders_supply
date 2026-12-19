import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/catalog.dart';
import '../../../data/repositories/catalog_repository.dart';
import '../../../state/quote_cart.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../widgets/customer_widgets.dart';
import '../widgets/web_format.dart';
import 'product_web.dart';
import '../../../widgets/web_dropdown.dart';

class _DetailData {
  _DetailData(this.product, this.all, this.categories, this.reviews);
  final WebProduct? product;
  final List<Product> all;
  final List<Json> categories;
  final List<Json> reviews;
}

/// Product page (`Fw` on the website, /products/:id): gallery, stock, rate
/// with GST and MRP, quote-specification chips that re-price the product,
/// quantity, "Add to Quote Cart", specifications / description / documents /
/// video tabs, reviews, FAQ and recommended products.
class ProductDetailScreen extends StatelessWidget {
  const ProductDetailScreen({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<CatalogRepository>();
    final api = context.read<ApiClient>();
    return AsyncBuilder<_DetailData>(
      load: () async {
        Product? product;
        try {
          product = await repo.product(productId);
        } on ApiException catch (e) {
          if (e.statusCode != 404) rethrow;
        }
        final all = await repo.products().catchError((_) => <Product>[]);
        final categories = await repo
            .categories()
            .then((list) => list.map((c) => c.raw).toList())
            .catchError((_) => <Json>[]);
        final reviews = await api.get('/reviews').then((res) => listFrom(res)).catchError((_) => <Json>[]);
        final found = product == null || product.raw.isEmpty ? null : WebProduct(product.raw, routeId: productId);
        return _DetailData(found, all, categories, reviews);
      },
      frame: (child) => Scaffold(appBar: AppBar(), body: child),
      builder: (context, data, _) {
        final product = data.product;
        if (product == null) {
          return Scaffold(
            appBar: AppBar(),
            body: MessageView(
              icon: Icons.inventory_2_outlined,
              title: 'Product not found',
              message: "The product you're looking for doesn't exist or has been removed.",
              actionLabel: 'Back to Products',
              onAction: () => context.go('/shop'),
            ),
          );
        }
        return _ProductDetailView(
          product: product,
          all: data.all,
          categories: data.categories,
          reviews: data.reviews,
        );
      },
    );
  }
}

class _ProductDetailView extends StatefulWidget {
  const _ProductDetailView({required this.product, required this.all, required this.categories, required this.reviews});

  final WebProduct product;
  final List<Product> all;
  final List<Json> categories;
  final List<Json> reviews;

  @override
  State<_ProductDetailView> createState() => _ProductDetailViewState();
}

class _ProductDetailViewState extends State<_ProductDetailView> {
  late final Map<String, String> _selection = widget.product.defaultSelection;
  final _gallery = PageController();
  int _imageIndex = 0;
  int _quantity = 1;
  int _tab = 0;
  int _faqOpen = 0;

  WebProduct get p => widget.product;

  @override
  void dispose() {
    _gallery.dispose();
    super.dispose();
  }

  /// Picks a quote option; a new brand or grade shows the first picture.
  void _pick(String group, String option) {
    final brand = WebProduct.selectedBrand(_selection), grade = WebProduct.selectedGrade(_selection);
    setState(() {
      _selection[group] = option;
      if (WebProduct.selectedBrand(_selection) != brand || WebProduct.selectedGrade(_selection) != grade) {
        _imageIndex = 0;
        if (_gallery.hasClients) _gallery.jumpToPage(0);
      }
    });
  }

  void _increase() {
    final max = p.maxQuantity;
    if (_quantity + 1 > max) {
      showSnack(context, 'Maximum available stock reached ($max)');
      return;
    }
    setState(() => _quantity++);
  }

  Future<void> _typeQuantity() async {
    final controller = TextEditingController(text: '$_quantity');
    final typed = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Quantity', style: AppFonts.display(size: 20, weight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(hintText: 'Enter quantity', suffixText: p.unit.isEmpty ? null : p.unit),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Apply')),
        ],
      ),
    );
    if (typed == null || !mounted) return;
    final n = int.tryParse(typed);
    final max = p.maxQuantity;
    if (n != null && n > max) showSnack(context, 'Only $max items available in stock');
    setState(() => _quantity = n == null || n < 1 ? 1 : (n > max ? max : n));
  }

  void _addToCart(WebPrice rate, num shown, GalleryView? current) {
    final qty = _quantity < 1 ? 1 : _quantity;
    context.read<QuoteCart>().add(CartItem(
      id: p.cartLineId(_selection, rateLabel: rate.label, imageIndex: _imageIndex),
      productId: p.id,
      name: p.name,
      price: shown,
      mrp: rate.mrp,
      unit: p.unit,
      image: current?.src ?? p.image,
      category: p.category,
      subCategory: p.subCategory,
      selection: Map.of(_selection),
      specs: p.cartLineSpecs,
      specsSummary: p.cartSpecsSummary(_selection),
      quantity: qty,
    ));
    showSnack(context, 'Added $qty × ${p.name} to Quote Cart!');
  }

  Future<void> _share() async {
    await Clipboard.setData(ClipboardData(text: '${AppConfig.serverOrigin}/products/${p.id}'));
    if (mounted) showSnack(context, 'Product link copied to clipboard!');
  }

  Future<void> _open(String url) async {
    final resolved = AppConfig.resolveMediaUrl(url);
    if (resolved == null) return;
    final ok = await launchUrl(Uri.parse(resolved), mode: LaunchMode.externalApplication);
    if (!ok && mounted) showSnack(context, 'Could not open the link.');
  }

  void _openCategory() => context.push('/shop/category/${webSlug(p.category)}');

  @override
  Widget build(BuildContext context) {
    final brand = WebProduct.selectedBrand(_selection), grade = WebProduct.selectedGrade(_selection);
    final combo = p.comboRate(brand, grade);
    final rate = p.effectivePrice(_selection);
    final shown = p.displayPrice(rate.price);
    final gallery = p.gallery(combo: combo, categoryImage: categoryImageFor(p.category, widget.categories));
    final index = gallery.isEmpty ? 0 : _imageIndex.clamp(0, gallery.length - 1);
    final current = gallery.isEmpty ? null : gallery[index];
    final groups = p.quoteSpecGroups;
    final docs = p.documents(combo, rate.label);
    final brochure = p.brochureUrl(combo), testReport = p.testReportUrl(combo);
    final reviews = p.reviews(widget.reviews);
    final related = p.related(widget.all, brand: brand, grade: grade).take(8).where((r) => RelatedCardData(r).image != null);

    return Scaffold(
      appBar: AppBar(
        title: Text(p.category.isNotEmpty ? p.category : 'Product'),
        actions: [
          IconButton(tooltip: 'Share Product', onPressed: _share, icon: const Icon(Icons.share_outlined)),
          IconButton(onPressed: () => context.go('/cart'), icon: const CartBadgeIcon()),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _breadcrumbs(),
          _Gallery(
            views: gallery,
            index: index,
            controller: _gallery,
            name: p.name,
            onChanged: (i) => setState(() => _imageIndex = i),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _stockRow(),
                const SizedBox(height: 12),
                _titleBlock(reviews.length),
                const SizedBox(height: 14),
                _priceBlock(rate, shown),
                if (p.description.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(p.description, style: AppFonts.body(size: 14, color: WebColors.textSecondary, height: 1.55)),
                ],
              ],
            ),
          ),
          if (groups.isNotEmpty)
            _Section(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final g in groups) _specChips(g),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: WebColors.brand700),
                      onPressed: () => _showQuoteSpecs(groups, brand),
                      child: const Text('Request Bulk Quote'),
                    ),
                  ),
                ],
              ),
            ),
          _Section(child: _trustRow()),
          if (brochure != null || testReport != null)
            _Section(
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (brochure != null)
                    OutlinedButton.icon(
                      onPressed: () => _showDocument('Product Brochure', brochure),
                      icon: const Icon(Icons.zoom_in_rounded, size: 18),
                      label: const Text('View Brochure'),
                    ),
                  if (testReport != null)
                    OutlinedButton.icon(
                      onPressed: () => _showDocument('Test Report / Technical Specifications', testReport),
                      icon: const Icon(Icons.image_outlined, size: 18),
                      label: const Text('View Test Report'),
                    ),
                ],
              ),
            ),
          _tabs(docs, combo, rate.label),
          if (reviews.isNotEmpty) _reviewsSection(reviews),
          _faqSection(docs.isNotEmpty),
          if (related.isNotEmpty) _relatedSection(related.toList(), brand, grade),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: WebColors.border)),
          ),
          child: Row(
            children: [
              _QuantityBox(
                value: _quantity,
                onDecrease: p.inStock && _quantity > 1 ? () => setState(() => _quantity--) : null,
                onIncrease: p.inStock && !(jsTruthy(p.stockQuantity) && _quantity >= p.stockQuantity!) ? _increase : null,
                onTap: p.inStock ? _typeQuantity : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: p.inStock ? () => _addToCart(rate, shown, current) : null,
                  icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                  label: const Text('Add to Quote Cart'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Header pieces ─────────────────────────────────────────────────────

  Widget _breadcrumbs() {
    final style = AppFonts.body(size: 12, weight: FontWeight.w500, color: WebColors.textMuted);
    final link = AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textBrand);
    final tail = p.subCategory.isNotEmpty ? p.subCategory : p.brand;
    Widget sep() => Text('  ›  ', style: style);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          GestureDetector(onTap: () => context.go('/shop'), child: Text('Products', style: link)),
          sep(),
          GestureDetector(onTap: _openCategory, child: Text(p.category, style: link)),
          if (tail.isNotEmpty) ...[
            sep(),
            p.subCategory.isNotEmpty
                ? GestureDetector(
                    onTap: () => context.push('/shop/category/${webSlug(p.category)}?sub=${webSlug(p.subCategory)}'),
                    child: Text(tail, style: link),
                  )
                : Text(tail, style: style),
          ],
        ],
      ),
    );
  }

  Widget _stockRow() {
    final stock = p.stockQuantity;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: p.inStock
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: _Badge(
                    color: WebColors.brand50,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(color: WebColors.success, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'In Stock${stock == null ? '' : ' (${jsNumStr(stock)} available)'}',
                            style: AppFonts.body(size: 11, weight: FontWeight.w700, color: WebColors.textBrand),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Currently unavailable.',
                        style: AppFonts.body(size: 15, weight: FontWeight.w700, color: const Color(0xFFB12704))),
                    Text("We don't know when or if this item will be back in stock.",
                        style: AppFonts.body(size: 11.5, color: WebColors.textMuted)),
                  ],
                ),
        ),
        const SizedBox(width: 8),
        _Badge(
          color: WebColors.bgSurfaceMuted,
          border: WebColors.border,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.verified_user_outlined, size: 13, color: WebColors.textSecondary),
              const SizedBox(width: 5),
              Text('Verified Material Specs',
                  style: AppFonts.body(size: 11, weight: FontWeight.w600, color: WebColors.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _titleBlock(int reviewCount) {
    final rating = p.rating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(children: [
            if (p.category.isNotEmpty)
              TextSpan(
                text: p.category.toUpperCase(),
                style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: WebColors.textBrand, letterSpacing: 0.4),
              ),
            if (p.brand.isNotEmpty) ...[
              TextSpan(text: '  • Brand: ', style: AppFonts.body(size: 11.5, color: WebColors.textMuted)),
              TextSpan(
                text: p.brand,
                style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: WebColors.textPrimary),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 4),
        Text(p.name, style: AppFonts.display(size: 24, weight: FontWeight.w800, color: WebColors.textPrimary, height: 1.15)),
        if (p.productCode.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text('Code / SKU: ${p.productCode}', style: AppFonts.body(size: 11.5, color: WebColors.textSubtle)),
        ],
        if (rating != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              _Stars(value: rating, size: 15),
              const SizedBox(width: 6),
              Text(jsNumStr(rating),
                  style: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.textSecondary)),
              if (reviewCount > 0) ...[
                const SizedBox(width: 6),
                Text('Based on $reviewCount reviews', style: AppFonts.body(size: 13, color: WebColors.textMuted)),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _priceBlock(WebPrice rate, num shown) {
    final discount = p.discountPercent(rate);
    final pill = AppFonts.body(size: 11.5, weight: FontWeight.w700, color: Colors.white);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(WebFmt.inr(shown),
                style: AppFonts.display(size: 32, weight: FontWeight.w800, color: WebColors.textPrimary, height: 1.05)),
            if (p.hasGst && p.isTaxExclusive)
              Text('(Base: ${WebFmt.inr(rate.price)} + ${jsNumStr(p.gstPercentage!)}% GST)',
                  style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: WebColors.textMuted)),
            if (rate.mrp != 0 && rate.mrp > rate.price)
              Text(
                'M.R.P: ${WebFmt.inr(rate.mrp)}',
                style: AppFonts.body(size: 13, color: WebColors.textSubtle).copyWith(decoration: TextDecoration.lineThrough),
              ),
            if (p.offer.isNotEmpty) _Badge(color: const Color(0xFFDB2777), child: Text('🏷️ ${p.offer}', style: pill)),
            if (discount != null) _Badge(color: WebColors.bgAccent, child: Text('-${jsNumStr(discount)}% OFF', style: pill)),
            if (p.unit.isNotEmpty) Text('/ ${p.unit}', style: AppFonts.body(size: 12, color: WebColors.textMuted)),
            if (rate.label != null)
              _Badge(
                color: const Color(0xFFECFDF5),
                border: const Color(0xFFA7F3D0),
                radius: 99,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.local_offer_outlined, size: 12, color: Color(0xFF059669)),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text('Active Rate for ${rate.label}',
                          style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: const Color(0xFF047857))),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (p.hasGst) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Badge(
                color: const Color(0xFFECFDF5),
                border: const Color(0xFFA7F3D0),
                child: Text('✓ ${p.gstNote}',
                    style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: const Color(0xFF047857))),
              ),
              Text(p.gstSplit, style: AppFonts.body(size: 11.5, weight: FontWeight.w500, color: WebColors.textSecondary)),
            ],
          ),
        ],
      ],
    );
  }

  Widget _specChips(QuoteSpecGroup g) {
    final selected = _selection[g.name] ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(TextSpan(children: [
            TextSpan(
              text: '${g.name}: ',
              style: AppFonts.body(size: 12.5, weight: FontWeight.w700, color: WebColors.textPrimary),
            ),
            TextSpan(
              text: selected.isEmpty ? 'Select' : selected,
              style: AppFonts.body(size: 12.5, weight: FontWeight.w600, color: WebColors.textSecondary),
            ),
          ])),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in g.options)
                ChoiceChip(
                  label: Text(o),
                  selected: selected == o,
                  showCheckmark: false,
                  selectedColor: Colors.white,
                  backgroundColor: Colors.white,
                  side: BorderSide(
                    color: selected == o ? WebColors.bgAccent : WebColors.border,
                    width: selected == o ? 2 : 1,
                  ),
                  labelStyle: AppFonts.body(
                    size: 12,
                    weight: FontWeight.w700,
                    color: selected == o ? WebColors.textBrand : WebColors.textPrimary,
                  ),
                  onSelected: (_) => _pick(g.name, o),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// "Request Bulk Quote" opens the site's "Quote Specifications" picker.
  Future<void> _showQuoteSpecs(List<QuoteSpecGroup> groups, String brand) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final picked = WebProduct.selectedBrand(_selection);
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + MediaQuery.of(ctx).viewInsets.bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Quote Specifications (${p.category})',
                      style: AppFonts.display(size: 18, weight: FontWeight.w700, color: WebColors.textPrimary)),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final g in groups) ...[
                          Text(g.name,
                              style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textSecondary)),
                          const SizedBox(height: 4),
                          WebDropdownField<String>(
                            initialValue: (_selection[g.name] ?? '').isEmpty ? '' : _selection[g.name],
                            isExpanded: true,
                            items: [
                              DropdownMenuItem(value: '', child: Text('Select ${g.name}')),
                              for (final o in p.sheetOptions(g, picked))
                                DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis)),
                              if ((_selection[g.name] ?? '').isNotEmpty &&
                                  !p.sheetOptions(g, picked).contains(_selection[g.name]))
                                DropdownMenuItem(value: _selection[g.name], child: Text(_selection[g.name]!)),
                            ],
                            onChanged: (v) {
                              _pick(g.name, v ?? '');
                              setSheet(() {});
                            },
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                      const SizedBox(width: 8),
                      ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Save & Close')),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _trustRow() {
    Widget item(IconData icon, String title, String text) => Expanded(
      child: Column(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: WebColors.border)),
            child: Icon(icon, size: 18, color: WebColors.textBrand),
          ),
          const SizedBox(height: 6),
          Text(title,
              textAlign: TextAlign.center,
              style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.textPrimary)),
          Text(text,
              textAlign: TextAlign.center, style: AppFonts.body(size: 11, color: WebColors.textMuted, height: 1.3)),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        item(Icons.verified_user_outlined, 'Verified Quality', 'Specifications checked'),
        item(Icons.shopping_cart_outlined, 'Quote Before You Buy', 'Clear pricing and delivery'),
        item(Icons.layers_outlined, 'Project Support', 'Quantity and spec assistance'),
      ],
    );
  }

  // ── Brochure / test report viewer ─────────────────────────────────────

  Future<void> _showDocument(String title, String url) {
    final isPdf = url.endsWith('.pdf');
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppFonts.display(size: 18, weight: FontWeight.w700, color: WebColors.textPrimary)),
              const SizedBox(height: 2),
              Text(p.name, style: AppFonts.body(size: 12, color: WebColors.textMuted)),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.55),
                child: isPdf
                    ? Container(
                        height: 160,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: WebColors.bgSurfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.picture_as_pdf_outlined, size: 48, color: WebColors.textMuted),
                      )
                    : InteractiveViewer(child: AppNetworkImage(url, fit: BoxFit.contain, background: Colors.white)),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton.icon(
                  onPressed: () => _open(url),
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Open Full Screen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Tabs ──────────────────────────────────────────────────────────────

  Widget _tabs(List<WebDocument> docs, WebComboRate? combo, String? rateLabel) {
    final specs = p.specRows;
    final video = p.videoUrl(combo);
    final tabs = <(String, IconData?, Widget Function())>[
      if (specs.isNotEmpty) ('Specifications', Icons.layers_outlined, () => _specsTab(specs)),
      if (p.description.isNotEmpty) ('Description', null, _descriptionTab),
      if (docs.isNotEmpty) ('Documents', Icons.description_outlined, () => _documentsTab(docs)),
      if (video != null) ('Video', Icons.play_circle_outline_rounded, () => _videoTab(video, combo, rateLabel)),
    ];
    if (tabs.isEmpty) return const SizedBox.shrink();
    final active = _tab.clamp(0, tabs.length - 1);
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      avatar: tabs[i].$2 == null
                          ? null
                          : Icon(tabs[i].$2, size: 15, color: i == active ? WebColors.safety700 : WebColors.textMuted),
                      label: Text(tabs[i].$1),
                      selected: i == active,
                      showCheckmark: false,
                      selectedColor: WebColors.safety50,
                      side: BorderSide(color: i == active ? WebColors.safety500 : WebColors.border),
                      labelStyle: AppFonts.body(
                        size: 12.5,
                        weight: FontWeight.w600,
                        color: i == active ? WebColors.safety700 : WebColors.textSecondary,
                      ),
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          tabs[active].$3(),
        ],
      ),
    );
  }

  Widget _specsTab(List<MapEntry<String, String>> rows) => Column(
    children: [
      for (final r in rows)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: WebColors.concrete50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: WebColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(r.key.toUpperCase(),
                  style: AppFonts.body(size: 10.5, weight: FontWeight.w600, color: WebColors.textMuted, letterSpacing: 0.4)),
              const SizedBox(height: 3),
              Text(r.value, style: AppFonts.body(size: 13.5, weight: FontWeight.w600, color: WebColors.textPrimary)),
            ],
          ),
        ),
    ],
  );

  Widget _descriptionTab() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: WebColors.concrete50,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: WebColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, line) in p.description.split('\n').indexed)
          Padding(
            padding: EdgeInsets.only(top: i > 0 ? 8 : 0),
            child: Text(line, style: AppFonts.body(size: 13.5, color: WebColors.textSecondary, height: 1.55)),
          ),
      ],
    ),
  );

  Widget _documentsTab(List<WebDocument> docs) => Column(
    children: [
      for (final d in docs)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _open(d.url),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: WebColors.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: WebColors.bgBrandSoft, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.description_outlined, size: 18, color: WebColors.textBrand),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.body(size: 12.5, weight: FontWeight.w600, color: WebColors.textPrimary)),
                          Text(d.caption, style: AppFonts.body(size: 10.5, color: WebColors.textSubtle)),
                        ],
                      ),
                    ),
                    const Icon(Icons.download_rounded, size: 18, color: WebColors.textMuted),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _videoTab(String url, WebComboRate? combo, String? rateLabel) {
    final description = p.videoDescription(combo);
    Widget meta(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Text(label, style: AppFonts.body(size: 12, color: WebColors.textSubtle)),
          const Spacer(),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textPrimary)),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () => _open(url),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppNetworkImage(p.image, fit: BoxFit.contain, background: Colors.black),
                  Container(color: Colors.black38),
                  const Center(child: Icon(Icons.play_circle_fill_rounded, size: 56, color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(p.videoTitle(combo, rateLabel),
            style: AppFonts.body(size: 13.5, weight: FontWeight.w700, color: WebColors.textPrimary)),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(description, style: AppFonts.body(size: 12, color: WebColors.textMuted, height: 1.5)),
        ],
        const Divider(height: 20),
        if (p.category.isNotEmpty) meta('Product Category:', p.category),
        if (p.brand.isNotEmpty) meta('Brand / Origin:', p.brand),
        if (p.unit.isNotEmpty) meta('Dispatch Unit:', p.unit),
      ],
    );
  }

  // ── Reviews, FAQ, recommended products ───────────────────────────────

  Widget _reviewsSection(List<WebReview> reviews) {
    final average = reviews.fold<num>(0, (sum, r) => sum + r.rating) / reviews.length;
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Customer Reviews',
                  style: AppFonts.display(size: 19, weight: FontWeight.w700, color: WebColors.textPrimary)),
              const SizedBox(width: 8),
              _Stars(value: average, size: 13),
              const SizedBox(width: 4),
              Text(average.toStringAsFixed(1),
                  style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textSecondary)),
            ],
          ),
          Text('Feedback from builders and contractors in the RPC community.',
              style: AppFonts.body(size: 12, color: WebColors.textMuted)),
          const SizedBox(height: 12),
          SizedBox(
            height: 170,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: reviews.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final r = reviews[i];
                return Container(
                  width: 270,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: WebColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ClipOval(
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: r.avatar.isNotEmpty
                                  ? AppNetworkImage(r.avatar)
                                  : Container(
                                      color: WebColors.bgBrandSoft,
                                      alignment: Alignment.center,
                                      child: Text(r.name.isEmpty ? '?' : r.name[0].toUpperCase(),
                                          style: AppFonts.body(
                                              size: 12, weight: FontWeight.w700, color: WebColors.textBrand)),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.textPrimary)),
                                Text(r.role,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppFonts.body(size: 10.5, color: WebColors.textMuted)),
                              ],
                            ),
                          ),
                          _Stars(value: r.rating, size: 12),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: Text('"${r.quote}"',
                            overflow: TextOverflow.fade,
                            style: AppFonts.body(
                                size: 13, weight: FontWeight.w500, color: WebColors.textSecondary, height: 1.5)),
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

  Widget _faqSection(bool hasDocuments) {
    final faqs = p.faqs(hasDocuments: hasDocuments);
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('NEED TO KNOW',
              style: AppFonts.body(size: 11, weight: FontWeight.w700, color: WebColors.textBrand, letterSpacing: 0.5)),
          Text('Frequently Asked Questions',
              style: AppFonts.display(size: 19, weight: FontWeight.w700, color: WebColors.textPrimary)),
          const SizedBox(height: 10),
          for (final (i, f) in faqs.indexed)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: WebColors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () => setState(() => _faqOpen = _faqOpen == i ? -1 : i),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(f.key,
                                style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.textPrimary)),
                          ),
                          AnimatedRotation(
                            turns: _faqOpen == i ? 0.25 : 0,
                            duration: const Duration(milliseconds: 200),
                            child: Icon(Icons.chevron_right_rounded,
                                color: _faqOpen == i ? WebColors.textAccent : WebColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_faqOpen == i)
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      decoration: const BoxDecoration(
                        color: WebColors.concrete50,
                        border: Border(top: BorderSide(color: WebColors.border)),
                      ),
                      child: Text(f.value,
                          style: AppFonts.body(size: 13, color: WebColors.textSecondary, height: 1.5)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _relatedSection(List<Product> products, String brand, String grade) {
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.local_offer_outlined, size: 14, color: WebColors.textBrand),
                        const SizedBox(width: 5),
                        Text('RECOMMENDED PRODUCTS',
                            style: AppFonts.body(
                                size: 11, weight: FontWeight.w700, color: WebColors.textBrand, letterSpacing: 0.5)),
                      ],
                    ),
                    Text(WebProduct.relatedTitle(brand, grade),
                        style: AppFonts.display(size: 19, weight: FontWeight.w700, color: WebColors.textPrimary)),
                  ],
                ),
              ),
              TextButton(
                onPressed: _openCategory,
                child: Text('View all ›',
                    style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.textBrand)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 330,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: products.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _RelatedCard(product: products[i]),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Small widgets ────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  const _Section({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: child,
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.color, required this.child, this.border, this.radius = 6});
  final Color color;
  final Color? border;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: border == null ? null : Border.all(color: border!),
      ),
      child: child,
    );
  }
}

/// Five stars, `Math.round(value)` of them filled (the site's `jw`).
class _Stars extends StatelessWidget {
  const _Stars({required this.value, this.size = 14});
  final num value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final filled = jsRound(value);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 5; i++)
          Icon(Icons.star_rounded, size: size, color: i < filled ? WebColors.bgAccent : WebColors.bgSurfaceMuted),
      ],
    );
  }
}

class _QuantityBox extends StatelessWidget {
  const _QuantityBox({required this.value, this.onDecrease, this.onIncrease, this.onTap});
  final int value;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, VoidCallback? onPressed, String label) => IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      color: WebColors.textPrimary,
      disabledColor: WebColors.concrete300,
      visualDensity: VisualDensity.compact,
    );
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: WebColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(Icons.remove_rounded, onDecrease, 'Decrease quantity'),
          GestureDetector(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 40),
              child: Text('$value',
                  textAlign: TextAlign.center,
                  style: AppFonts.body(size: 16, weight: FontWeight.w700, color: WebColors.textPrimary)),
            ),
          ),
          btn(Icons.add_rounded, onIncrease, 'Increase quantity'),
        ],
      ),
    );
  }
}

class _Gallery extends StatelessWidget {
  const _Gallery({
    required this.views,
    required this.index,
    required this.controller,
    required this.name,
    required this.onChanged,
  });

  final List<GalleryView> views;
  final int index;
  final PageController controller;
  final String name;
  final ValueChanged<int> onChanged;

  void _go(int i) {
    final target = (i + views.length) % views.length;
    if (controller.hasClients) controller.jumpToPage(target);
    onChanged(target);
  }

  void _zoom(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 5,
              child: AppNetworkImage(views[index].src, fit: BoxFit.contain, background: Colors.transparent),
            ),
          ),
          Positioned(
            top: MediaQuery.of(ctx).padding.top + 8,
            right: 8,
            child: IconButton(
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (views.isEmpty) {
      return Container(
        color: Colors.white,
        child: AspectRatio(
          aspectRatio: 1.15,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.image_outlined, size: 48, color: WebColors.concrete300),
              const SizedBox(height: 8),
              Text('No image available', style: AppFonts.body(size: 12, color: WebColors.textMuted)),
            ],
          ),
        ),
      );
    }
    Widget arrow(IconData icon, VoidCallback onTap, {required bool left}) => Positioned(
      left: left ? 10 : null,
      right: left ? null : 10,
      top: 0,
      bottom: 0,
      child: Center(
        child: Material(
          color: Colors.white.withValues(alpha: 0.95),
          shape: const CircleBorder(side: BorderSide(color: WebColors.border)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(6), child: Icon(icon, size: 20, color: WebColors.textPrimary)),
          ),
        ),
      ),
    );
    return Container(
      color: Colors.white,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1.15,
            child: Stack(
              children: [
                PageView.builder(
                  controller: controller,
                  itemCount: views.length,
                  onPageChanged: onChanged,
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: () => _zoom(context),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: AppNetworkImage(views[i].src, fit: BoxFit.contain, background: Colors.white),
                    ),
                  ),
                ),
                if (views.length > 1) ...[
                  arrow(Icons.chevron_left_rounded, () => _go(index - 1), left: true),
                  arrow(Icons.chevron_right_rounded, () => _go(index + 1), left: false),
                ],
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _zoom(context),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.zoom_in_rounded, size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (views.length > 1)
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                itemCount: views.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => _go(i),
                  child: Opacity(
                    opacity: i == index ? 1 : 0.7,
                    child: Container(
                      width: 66,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: i == index ? WebColors.bgAccent : WebColors.border, width: 2),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: AppNetworkImage(views[i].src, fit: BoxFit.contain, background: Colors.white),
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

/// A card of the "Recommended Products" rail.
class _RelatedCard extends StatelessWidget {
  const _RelatedCard({required this.product});
  final Product product;

  @override
  Widget build(BuildContext context) {
    final w = WebProduct(product.raw);
    final data = RelatedCardData(product);
    final discount = data.discount;
    final rating = w.rating;
    final reviews = product.raw['reviews'];
    void open() => context.push('/product/${product.id}');
    return Container(
      width: 220,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: open,
            child: AspectRatio(
              aspectRatio: 1.35,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: AppNetworkImage(data.image, fit: BoxFit.contain, background: WebColors.bgSurfaceMuted),
                    ),
                    if (discount != null)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: _Badge(
                          color: WebColors.bgAccent,
                          child: Text('-$discount%',
                              style: AppFonts.body(size: 10.5, weight: FontWeight.w700, color: Colors.white)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(children: [
              if (w.category.isNotEmpty)
                TextSpan(
                  text: w.category.toUpperCase(),
                  style: AppFonts.body(size: 10.5, weight: FontWeight.w700, color: WebColors.textBrand),
                ),
              if (w.brand.isNotEmpty)
                TextSpan(text: '  • ${w.brand}', style: AppFonts.body(size: 10.5, color: WebColors.textMuted)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          GestureDetector(
            onTap: open,
            child: Text(w.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.textPrimary, height: 1.3)),
          ),
          if (rating != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                _Stars(value: rating, size: 12),
                if (jsTruthy(reviews)) ...[
                  const SizedBox(width: 4),
                  Text('(${jsString(reviews)})', style: AppFonts.body(size: 10.5, color: WebColors.textSubtle)),
                ],
              ],
            ),
          ],
          const Spacer(),
          const Divider(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(WebFmt.inr(data.price),
                              style: AppFonts.body(size: 15, weight: FontWeight.w800, color: WebColors.textPrimary)),
                          if (data.mrp != null && data.mrp! > data.price) ...[
                            const SizedBox(width: 5),
                            Text(WebFmt.inr(data.mrp),
                                style: AppFonts.body(size: 11, color: WebColors.textSubtle)
                                    .copyWith(decoration: TextDecoration.lineThrough)),
                          ],
                        ],
                      ),
                    ),
                    if (w.unit.isNotEmpty)
                      Text('/ ${w.unit}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.body(size: 10, color: WebColors.textMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton(
                onPressed: open,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: const Text('View'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
