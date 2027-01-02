import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../widgets/staff_widgets.dart';
import 'customer_detail_logic.dart';
import 'customer_detail_orders.dart' show CustomerTagChip;

/// Customer Detail → "Ordered Products" tab (Web `CustomerDetail.jsx` lines
/// 3794–4132): expandable Category → Subcategory → Product hierarchy synced
/// with customer orders and `/products`.
class CustomerOrderedProductsTab extends StatefulWidget {
  const CustomerOrderedProductsTab({
    super.key,
    required this.data,
    required this.onReload,
  });

  final CustomerDetailData data;
  final Future<void> Function() onReload;

  @override
  State<CustomerOrderedProductsTab> createState() => _CustomerOrderedProductsTabState();
}

class _CustomerOrderedProductsTabState extends State<CustomerOrderedProductsTab> {
  OrderedProductFilter _filter = OrderedProductFilter.all;
  final Set<String> _expanded = <String>{};
  int _page = 1;
  int _pageSize = 8;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final summary = buildCustomerOrderedProducts(
      orders: widget.data.orders,
      catalog: widget.data.products,
      filter: _filter,
    );
    final expandable = summary.expandableKeys;
    final isAllExpanded = expandable.isNotEmpty && expandable.every(_expanded.contains);
    final categories = summary.categories;
    final total = categories.length;
    final totalPages = total == 0 ? 1 : (total / _pageSize).ceil();
    final safePage = _page.clamp(1, totalPages);
    final startIndex = (safePage - 1) * _pageSize;
    final paged = categories.skip(startIndex).take(_pageSize).toList();
    final rangeStart = total == 0 ? 0 : startIndex + 1;
    final rangeEnd = (startIndex + paged.length).clamp(0, total);

    return RefreshIndicator(
      onRefresh: widget.onReload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          if (widget.data.ordersError != null)
            _NoticeBanner('Could not load customer orders: ${widget.data.ordersError}'),
          if (widget.data.productsError != null)
            _NoticeBanner('Could not load catalog products: ${widget.data.productsError}'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _FilterChipButton(
                    label: 'All (${summary.allCount})',
                    selected: _filter == OrderedProductFilter.all,
                    onTap: () => _selectFilter(OrderedProductFilter.all),
                  ),
                  _FilterChipButton(
                    label: 'Primary (${summary.primaryCount})',
                    selected: _filter == OrderedProductFilter.primary,
                    onTap: () => _selectFilter(OrderedProductFilter.primary),
                  ),
                  _FilterChipButton(
                    label: 'Secondary (${summary.secondaryCount})',
                    selected: _filter == OrderedProductFilter.secondary,
                    onTap: () => _selectFilter(OrderedProductFilter.secondary),
                  ),
                  _FilterChipButton(
                    label: 'Bought Only (${summary.boughtCount})',
                    selected: _filter == OrderedProductFilter.bought,
                    onTap: () => _selectFilter(OrderedProductFilter.bought),
                  ),
                  if (expandable.isNotEmpty)
                    _FilterChipButton(
                      label: isAllExpanded ? 'Collapse All' : 'Expand All',
                      selected: false,
                      onTap: () => setState(() {
                        if (isAllExpanded) {
                          _expanded.clear();
                        } else {
                          _expanded
                            ..clear()
                            ..addAll(expandable);
                        }
                      }),
                    ),
                ],
              ),
              Text(
                'Auto-synced from ${summary.activeOrderCount} customer order(s)',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (paged.isEmpty)
            PanelCard(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              child: Column(
                children: [
                  Icon(Icons.grid_view_outlined, size: 38, color: c.textSubtle),
                  const SizedBox(height: 8),
                  Text(
                    'No products found',
                    style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _filter == OrderedProductFilter.bought
                        ? 'This customer has not purchased any products matching the current filter.'
                        : 'No catalog or ordered products match this filter.',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12, color: c.textMuted),
                  ),
                ],
              ),
            )
          else ...[
            Container(
              decoration: BoxDecoration(
                color: c.bgCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _tableHeader(c),
                    for (final cat in paged) ..._buildCategoryRows(c, cat),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    '$rangeStart-$rangeEnd of $total categories',
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12, color: c.textMuted),
                  ),
                ),
                if (totalPages > 1) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: safePage <= 1 ? null : () => setState(() => _page = safePage - 1),
                    icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: c.action,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$safePage',
                      style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: safePage >= totalPages ? null : () => setState(() => _page = safePage + 1),
                    icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  ),
                ],
                const SizedBox(width: 6),
                PopupMenuButton<int>(
                  tooltip: 'Categories per page',
                  initialValue: _pageSize,
                  onSelected: (v) => setState(() {
                    _pageSize = v;
                    _page = 1;
                  }),
                  itemBuilder: (_) => [
                    for (final opt in const [5, 8, 10, 20, 50])
                      PopupMenuItem(value: opt, child: Text('$opt / page')),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: c.bgCard,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$_pageSize / page', style: AppFonts.panel(size: 12, color: c.textPrimary)),
                        const SizedBox(width: 2),
                        Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: c.textMuted),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _selectFilter(OrderedProductFilter next) {
    setState(() {
      _filter = next;
      _page = 1;
    });
  }

  void _toggleExpand(String key) {
    setState(() {
      if (!_expanded.remove(key)) _expanded.add(key);
    });
  }

  static const double _wName = 270;
  static const double _wBought = 84;
  static const double _wType = 112;
  static const double _wCount = 112;
  static const double _wQty = 90;

  Widget _tableHeader(PanelColors c) {
    final style = AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textSecondary, letterSpacing: 0.3);
    return Container(
      color: c.bgMuted,
      child: Row(
        children: [
          _headCell('CATEGORY / SUBCATEGORY / PRODUCT', _wName, style),
          _headCell('BOUGHT', _wBought, style, align: TextAlign.center),
          _headCell('PRODUCT TYPE', _wType, style),
          _headCell('BOUGHT COUNT', _wCount, style, align: TextAlign.center),
          _headCell('TOTAL QTY', _wQty, style, align: TextAlign.end),
        ],
      ),
    );
  }

  Widget _headCell(String text, double width, TextStyle style, {TextAlign align = TextAlign.start}) => SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Text(text, textAlign: align, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
    ),
  );

  List<Widget> _buildCategoryRows(PanelColors c, OrderedProductCategory cat) {
    final catExpanded = _expanded.contains(cat.key);
    final rows = <Widget>[
      _hierarchyRow(
        c,
        onTap: () => _toggleExpand(cat.key),
        indent: 0,
        expanded: catExpanded,
        canExpand: cat.subcategories.isNotEmpty,
        nameWidget: Row(
          children: [
            Flexible(child: CustomerTagChip(cat.name, color: tagGeekBlue)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '(${cat.subcategories.length} ${cat.subcategories.length == 1 ? 'subcategory' : 'subcategories'}, '
                '${cat.productCount} ${cat.productCount == 1 ? 'product' : 'products'})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 11.5, color: c.textMuted),
              ),
            ),
          ],
        ),
        boughtWidget: _ratioTag(c, cat.boughtProductCount, cat.productCount),
        typeWidget: Text('—', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
        buyCount: cat.buyCount,
        totalQty: cat.totalQty,
      ),
    ];

    if (catExpanded) {
      for (final sub in cat.subcategories) {
        final subExpanded = _expanded.contains(sub.key);
        rows.add(
          _hierarchyRow(
            c,
            onTap: () => _toggleExpand(sub.key),
            indent: 18,
            expanded: subExpanded,
            canExpand: sub.products.isNotEmpty,
            nameWidget: Row(
              children: [
                Flexible(child: CustomerTagChip(sub.name, color: tagCyan)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '(${sub.productCount} ${sub.productCount == 1 ? 'product' : 'products'})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ),
              ],
            ),
            boughtWidget: _ratioTag(c, sub.boughtProductCount, sub.productCount),
            typeWidget: Text('—', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            buyCount: sub.buyCount,
            totalQty: sub.totalQty,
          ),
        );

        if (subExpanded) {
          for (final prod in sub.products) {
            rows.add(
              _hierarchyRow(
                c,
                indent: 40,
                expanded: false,
                canExpand: false,
                nameWidget: Text(
                  prod.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(
                    size: 12.5,
                    weight: prod.bought ? FontWeight.w700 : FontWeight.w500,
                    color: c.textPrimary,
                  ),
                ),
                boughtWidget: prod.bought
                    ? Icon(Icons.check_circle_outline_rounded, size: 18, color: c.success)
                    : Text('—', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                typeWidget: CustomerTagChip(
                  prod.productType == 'primary' ? 'Primary' : 'Secondary',
                  color: prod.productType == 'primary' ? tagBlue : tagPurple,
                ),
                buyCount: prod.buyCount,
                totalQty: prod.totalQty,
              ),
            );
          }
        }
      }
    }
    return rows;
  }

  Widget _hierarchyRow(
    PanelColors c, {
    VoidCallback? onTap,
    required double indent,
    required bool expanded,
    required bool canExpand,
    required Widget nameWidget,
    required Widget boughtWidget,
    required Widget typeWidget,
    required int buyCount,
    required num totalQty,
  }) {
    final qtyText = totalQty == 0 ? '0' : Fmt.number(totalQty);
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.borderSubtle)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: _wName,
              child: Padding(
                padding: EdgeInsets.fromLTRB(10 + indent, 9, 8, 9),
                child: Row(
                  children: [
                    if (canExpand)
                      Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: c.bgCard,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: c.border),
                        ),
                        child: Icon(
                          expanded ? Icons.remove_rounded : Icons.add_rounded,
                          size: 13,
                          color: c.textSecondary,
                        ),
                      ),
                    Expanded(child: nameWidget),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: _wBought,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                child: Center(child: boughtWidget),
              ),
            ),
            SizedBox(
              width: _wType,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                child: Align(alignment: Alignment.centerLeft, child: typeWidget),
              ),
            ),
            SizedBox(
              width: _wCount,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                child: Center(child: _countTag(c, buyCount)),
              ),
            ),
            SizedBox(
              width: _wQty,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                child: Text(
                  qtyText,
                  textAlign: TextAlign.end,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textPrimary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ratioTag(PanelColors c, int bought, int total) {
    final hasBought = bought > 0;
    final fg = hasBought ? tagGreen : c.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: hasBought ? tagGreen.withValues(alpha: c.isDark ? 0.18 : 0.1) : c.bgSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: hasBought ? tagGreen.withValues(alpha: 0.35) : c.border),
      ),
      child: Text('$bought/$total', style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: fg)),
    );
  }

  Widget _countTag(PanelColors c, int count) {
    final has = count > 0;
    final fg = has ? tagOrange : c.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: has ? tagOrange.withValues(alpha: c.isDark ? 0.18 : 0.1) : c.bgSubtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: has ? tagOrange.withValues(alpha: 0.35) : c.border),
      ),
      child: Text(
        '$count ${count == 1 ? 'time' : 'times'}',
        style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: fg),
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? c.action : c.bgCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? c.action : c.border),
        ),
        child: Text(
          label,
          style: AppFonts.panel(
            size: 12,
            weight: FontWeight.w600,
            color: selected ? Colors.white : c.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFD97706).withValues(alpha: context.panel.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.35)),
      ),
      child: Text(message, style: AppFonts.panel(size: 12, color: context.panel.textPrimary)),
    );
  }
}
