import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/catalog.dart';
import '../../../state/quote_cart.dart';
import '../../../widgets/common.dart';
import '../catalog/catalog_web.dart';
import 'web_format.dart';

/// Product card of the website's sub-category page (`zw`): image with
/// "% OFF", brand (or category) and grade, name, "Unit: x", price with struck
/// MRP and "Incl. of taxes", then "View Details" and an add-to-quote button.
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product, this.width, this.categoryTitle, this.subCategoryName});

  final Product product;
  final double? width;

  /// The page's category title (`T`) and sub-category name (`D`), which the
  /// web stores on the cart line.
  final String? categoryTitle;
  final String? subCategoryName;

  void _addToCart(BuildContext context) {
    final p = product;
    final price = zwPrice(p);
    final mrp = zwMrp(p);
    context.read<QuoteCart>().add(
      CartItem(
        id: p.id,
        productId: p.id,
        name: p.name,
        price: price,
        mrp: mrp,
        unit: p.unit,
        quantity: 1,
        image: p.image,
        category: categoryTitle ?? webCategory(p),
        subCategory: subCategoryName ?? '',
        // The web's listing add stores only `specs` (sent with the RFQ), so
        // the cart shows no "Quote Specs" line for it.
        specs: listingSpecs(p),
      ),
    );
    showSnack(context, 'Added ${p.name} to Quote Cart');
  }

  @override
  Widget build(BuildContext context) {
    final p = product;
    final price = zwPrice(p), mrp = zwMrp(p);
    final discount = mrp > price && mrp != 0 ? ((mrp - price) / mrp * 100).round() : 0;
    final label = p.brand.isNotEmpty ? p.brand : (categoryTitle ?? webCategory(p));
    final grade = p.grade;
    final unit = str(p.raw, const ['unit']);
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/product/${p.id}'),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: WebColors.border),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _imageSlot(
                    constraints,
                    Stack(
                      fit: StackFit.expand,
                      children: [
                        AppNetworkImage(
                          p.image,
                          background: WebColors.bgSurfaceMuted,
                          placeholderIcon: Icons.storefront_outlined,
                          iconColor: WebColors.textSubtle,
                        ),
                        if (discount > 0)
                          Positioned(
                            left: 6,
                            top: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                              decoration: BoxDecoration(
                                color: WebColors.bgAccent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '$discount% OFF',
                                style: AppFonts.body(size: 10, weight: FontWeight.w700, color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.body(size: 10.5, weight: FontWeight.w600, color: WebColors.textBrand),
                              ),
                            ),
                            if (grade.isNotEmpty) ...[
                              const SizedBox(width: 4),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: WebColors.bgSurfaceMuted,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    grade,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppFonts.body(size: 9.5, weight: FontWeight.w600, color: WebColors.textSecondary),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.textBody, height: 1.3),
                        ),
                        if (unit.isNotEmpty)
                          Text(
                            'Unit: $unit',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.body(size: 10.5, color: WebColors.textSecondary),
                          ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                WebFmt.inr(price),
                                style: AppFonts.body(size: 14.5, weight: FontWeight.w700, color: WebColors.textPrimary),
                              ),
                              if (mrp > price) ...[
                                const SizedBox(width: 4),
                                Text(
                                  WebFmt.inr(mrp),
                                  style: AppFonts.body(
                                    size: 11,
                                    color: WebColors.textSubtle,
                                  ).copyWith(decoration: TextDecoration.lineThrough),
                                ),
                              ],
                              const SizedBox(width: 4),
                              Text('Incl. of taxes', style: AppFonts.body(size: 9.5, color: WebColors.textMuted)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => context.push('/product/${p.id}'),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  height: 30,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    border: Border.all(color: WebColors.border),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'View Details',
                                          style: AppFonts.body(
                                            size: 11.5,
                                            weight: FontWeight.w600,
                                            color: WebColors.textPrimary,
                                          ),
                                        ),
                                        const Icon(Icons.chevron_right_rounded, size: 15, color: WebColors.textMuted),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: 'Add to Quote Cart',
                              child: Material(
                                color: WebColors.safety500,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  onTap: () => _addToCart(context),
                                  borderRadius: BorderRadius.circular(8),
                                  child: const SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: Icon(Icons.add_shopping_cart_rounded, size: 15, color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// In a fixed-height cell the image takes the space the details leave, so
  /// a long price or larger system text never pushes the card past its cell;
  /// elsewhere the image stays square.
  static Widget _imageSlot(BoxConstraints constraints, Widget image) =>
      constraints.hasBoundedHeight ? Expanded(child: image) : AspectRatio(aspectRatio: 1, child: image);
}

/// Grid of product cards that sizes columns to the screen width.
class ProductGrid extends StatelessWidget {
  const ProductGrid({
    super.key,
    required this.products,
    this.padding = const EdgeInsets.all(12),
    this.categoryTitle,
    this.subCategoryName,
  });

  final List<Product> products;
  final EdgeInsets padding;
  final String? categoryTitle;
  final String? subCategoryName;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: padding,
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final columns = width > 900
              ? 5
              : width > 640
              ? 4
              : width > 420
              ? 3
              : 2;
          final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: (width - padding.horizontal - (columns - 1) * 10) / columns + 150 * scale,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => ProductCard(
                product: products[i],
                categoryTitle: categoryTitle,
                subCategoryName: subCategoryName,
              ),
              childCount: products.length,
            ),
          );
        },
      ),
    );
  }
}

/// Cart icon with the web header's badge: the total quantity in the cart.
class CartBadgeIcon extends StatelessWidget {
  const CartBadgeIcon({super.key, this.color = Colors.white, this.selected = false});

  final Color color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final count = context.select<QuoteCart, int>((c) => c.count);
    return Badge(
      isLabelVisible: count > 0,
      backgroundColor: WebColors.safety500,
      label: Text(
        '$count',
        style: AppFonts.body(size: 10, weight: FontWeight.w700, color: Colors.white),
      ),
      child: Icon(selected ? Icons.request_quote_rounded : Icons.request_quote_outlined, color: color),
    );
  }
}
