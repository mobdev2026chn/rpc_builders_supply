import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_core_widgets.dart' show PagerBar;
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'website_common.dart';
import 'website_repository.dart';

// Products Management (live panel /admin/products, component cOe): a
// Categories tab (order, image + slug, sub categories, product count with the
// "Customize Product Order" dialog, status, edit / delete) and a Products tab
// (search, category filter, product tags, price + GST, stock, deal and
// visibility switches, view / edit / delete), plus the "Product Details" view.

// ─── Web parity helpers (ported from cOe's useMemo chain) ────────────────────

final _wholeInr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

/// The panel's price format (`Intl.NumberFormat('en-IN', {currency: 'INR', maximumFractionDigits: 0})`).
String productPriceText(num value) => _wholeInr.format(value);

/// `category` of a catalogue row: `productCategory` when it is a string, else
/// the populated category's `Title || name`, else `category || 'General'`.
String productCategoryOf(WebsiteProduct p) {
  final pc = p.raw['productCategory'];
  if (pc is String) return pc;
  final c = p.raw['category'];
  if (c == null) return '';
  if (c is Map) return str(asJson(c), const ['Title', 'name']);
  final s = c is num ? numText(c) : c.toString();
  return s.isEmpty || s == '0' || s == 'false' ? 'General' : s;
}

/// The Products tab search: name, category, productCode or sku contain the text.
bool productMatchesSearch(WebsiteProduct p, String query) {
  if (query.trim().isEmpty) return true;
  final q = query.toLowerCase();
  bool has(String s) => s.toLowerCase().contains(q);
  return has(p.name) ||
      has(productCategoryOf(p)) ||
      has(str(p.raw, const ['productCode', 'sku'])) ||
      has(str(p.raw, const ['sku', 'productCode']));
}

/// A product's type: `productType` lower-cased, `primary` when unset.
String productTypeOf(WebsiteProduct p) {
  final t = '${p.raw['productType'] ?? ''}'.trim();
  return t.isEmpty ? 'primary' : t.toLowerCase();
}

/// Products tab: matches [query], the category filter ('ALL' = any) and the
/// product types (none = any), in custom order.
List<WebsiteProduct> filterCatalogProducts(
  List<WebsiteProduct> products, {
  String query = '',
  String category = 'ALL',
  Set<String> types = const {},
}) {
  return sortProductsByCustomOrder(
    products.where((p) {
      final inCategory = category == 'ALL' || productCategoryOf(p).toLowerCase() == category.toLowerCase();
      final inType = types.isEmpty || types.contains(productTypeOf(p));
      return productMatchesSearch(p, query) && inCategory && inType;
    }),
  );
}

int _compareNames(String a, String b) {
  final c = a.toLowerCase().compareTo(b.toLowerCase());
  return c != 0 ? c : a.compareTo(b);
}

String _slugify(String name) => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

/// Category filter options: saved categories (`Title || title || name`, API
/// order), then categories that only exist on products, A→Z.
List<String> productFilterCategories(List<ProductCategory> categories, List<WebsiteProduct> products) {
  final seen = <String>{};
  final saved = <String>[];
  for (final c in categories) {
    final name = str(c.raw, const ['Title', 'title', 'name']);
    if (name.isNotEmpty && seen.add(name.toLowerCase())) saved.add(name);
  }
  final extra = <String>[];
  for (final p in products) {
    final name = productCategoryOf(p).trim();
    if (name.isNotEmpty && seen.add(name.toLowerCase())) extra.add(name);
  }
  extra.sort(_compareNames);
  return [...saved, ...extra];
}

/// Products whose category is [name], in the catalogue's custom order.
List<WebsiteProduct> productsInCategory(String name, List<WebsiteProduct> products) {
  final key = name.trim().toLowerCase();
  return sortProductsByCustomOrder(products.where((p) => productCategoryOf(p).trim().toLowerCase() == key));
}

/// A row of the Categories tab: a saved category, or one that only exists on
/// products (listed after the saved ones, A→Z, and not reorderable).
class ProductCategoryRow {
  ProductCategoryRow({
    required this.name,
    required this.slug,
    required this.image,
    required this.productCount,
    required this.isActive,
    required this.subcategories,
    this.category,
  });

  final String name;
  final String slug;
  final String image;
  final int productCount;
  final bool isActive;
  final List<String> subcategories;

  /// The saved category (null for one that only exists on products).
  final ProductCategory? category;

  bool get persisted => category != null && category!.id.isNotEmpty && !category!.id.startsWith('prod-cat-');
}

String _categoryImage(Json raw) {
  final img = raw['image'];
  final cat = raw['categoryImage'];
  if (cat is Map && str(asJson(cat), const ['url']).isNotEmpty) return str(asJson(cat), const ['url']);
  if (img is Map && str(asJson(img), const ['url']).isNotEmpty) return str(asJson(img), const ['url']);
  if (img is String && img.isNotEmpty) return img;
  if (cat is String) return cat;
  return '';
}

/// The Categories tab rows exactly as the panel builds them.
List<ProductCategoryRow> productCategoryRows(List<ProductCategory> categories, List<WebsiteProduct> products) {
  int countFor(String name) => productsInCategory(name, products).length;
  final seen = <String>{};
  final saved = <ProductCategoryRow>[];
  final others = <ProductCategoryRow>[];
  for (final c in categories) {
    final name = str(c.raw, const ['name', 'title', 'Title']);
    if (name.isEmpty) continue;
    seen.add(name.toLowerCase());
    final row = ProductCategoryRow(
      name: name,
      slug: str(c.raw, const ['slug'], _slugify(name)),
      image: _categoryImage(c.raw),
      productCount: countFor(name),
      isActive: c.raw['isActive'] != false,
      subcategories: c.subcategories.map((s) => s.name).toList(),
      category: c,
    );
    (row.persisted ? saved : others).add(row);
  }
  for (final p in products) {
    final name = productCategoryOf(p).trim();
    if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
    others.add(
      ProductCategoryRow(
        name: name,
        slug: _slugify(name),
        image: '',
        productCount: countFor(name),
        isActive: true,
        subcategories: const [],
      ),
    );
  }
  others.sort((a, b) => _compareNames(a.name, b.name));
  return [...saved, ...others];
}

/// One "Filters & Specs" tag of a product: [color] is the panel's tag colour
/// (`blue` for brand, `purple` for grade, `cyan` otherwise).
class ProductSpecTag {
  const ProductSpecTag(this.label, this.color);
  final String label;
  final String color;
}

String _jsText(dynamic v) {
  if (v == null) return '';
  if (v is num) return numText(v);
  if (v is List) return v.map(_jsText).join(',');
  if (v is Map) return '[object Object]';
  return v.toString();
}

bool _truthy(dynamic v) => v != null && v != false && v != '' && v != 0;

/// The panel's spec tags: `specificationFields` "Name: value" (value list
/// joined, else the options), else "Brand: …" / "Grade: …".
List<ProductSpecTag> productSpecTags(WebsiteProduct p) {
  String colorOf(String name) {
    final l = name.toLowerCase();
    return l.contains('brand')
        ? 'blue'
        : l.contains('grade')
        ? 'purple'
        : 'cyan';
  }

  final out = <ProductSpecTag>[];
  final fields = p.raw['specificationFields'];
  if (fields is List && fields.isNotEmpty) {
    for (final f in fields) {
      if (f is! Map) continue;
      final m = asJson(f);
      final name = str(m, const ['name', 'key', 'fieldName']);
      final v = m['value'];
      final opts = m['options'];
      final value = v != null
          ? (v is List ? v.map(_jsText).join(', ') : _jsText(v))
          : opts is List
          ? opts.map(_jsText).join(', ')
          : '';
      if (name.isNotEmpty && value.isNotEmpty) out.add(ProductSpecTag('$name: $value', colorOf(name)));
    }
    return out;
  }
  if (fields is Map && fields.isNotEmpty) {
    asJson(fields).forEach((k, v) {
      if (k.isNotEmpty && _truthy(v)) out.add(ProductSpecTag('$k: ${_jsText(v)}', colorOf(k)));
    });
    return out;
  }
  if (p.brand.isNotEmpty) out.add(ProductSpecTag('Brand: ${p.brand}', 'blue'));
  if (p.grade.isNotEmpty) out.add(ProductSpecTag('Grade: ${p.grade}', 'purple'));
  return out;
}

/// `gstPercentage || 18` as the panel prints it.
String productGstText(WebsiteProduct p) => '${numText(p.gstPercentage == 0 ? 18 : p.gstPercentage)}%';

/// Antd tag colours used by the panel.
class _Tag {
  _Tag._();
  static const orange = Color(0xFFEA580C);
  static const volcano = Color(0xFFE5482A);
  static const magenta = Color(0xFFD9338A);
  static const blue = Color(0xFF1677FF);
  static const purple = Color(0xFF7A3FD6);
  static const cyan = Color(0xFF0E9AA0);
  static const green = Color(0xFF389E0D);
  static const red = Color(0xFFDC2626);

  static Color of(String name) => switch (name) {
    'blue' => blue,
    'purple' => purple,
    _ => cyan,
  };
}

class _CatalogData {
  _CatalogData(this.products, this.categories);
  final List<WebsiteProduct> products;
  final List<ProductCategory> categories;

  late final rows = productCategoryRows(categories, products);
}

/// /staff/website/products — Products Management with the Categories
/// (default, as on the web) and Products tabs.
class WebsiteProductsScreen extends StatefulWidget {
  const WebsiteProductsScreen({super.key, this.initialTab = 0});

  /// 0 = Categories, 1 = Products.
  final int initialTab;

  @override
  State<WebsiteProductsScreen> createState() => _WebsiteProductsScreenState();
}

class _WebsiteProductsScreenState extends State<WebsiteProductsScreen> with SingleTickerProviderStateMixin {
  final _key = GlobalKey<AsyncBuilderState<_CatalogData>>();
  late final TabController _tabs = TabController(length: 2, vsync: this, initialIndex: widget.initialTab.clamp(0, 1))
    ..addListener(_onTab);

  void _onTab() {
    if (!_tabs.indexIsChanging && mounted) setState(() {});
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTab);
    _tabs.dispose();
    super.dispose();
  }

  Future<_CatalogData> _load() async {
    final repo = WebsiteRepository.of(context);
    final results = await Future.wait([repo.products(), repo.productCategories()]);
    return _CatalogData(results[0] as List<WebsiteProduct>, results[1] as List<ProductCategory>);
  }

  Future<void> _reload() async => _key.currentState?.reload();

  Future<void> _newProduct() async {
    final created = await context.push<bool>('/staff/website/products/new');
    if (created == true) await _reload();
  }

  Future<void> _openCategoryForm({ProductCategoryRow? row}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProductCategoryFormScreen(
          category: row?.category,
          initialName: row?.name ?? '',
          editingRow: row != null,
        ),
      ),
    );
    if (saved == true) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final perms = WebsitePerms.of(context, WebsiteSub.products);
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.products,
      title: 'Products',
      child: AsyncBuilder<_CatalogData>(
        key: _key,
        load: _load,
        frame: (child) => Scaffold(
          appBar: AppBar(title: const LiveTitle(Text('Products Management')), flexibleSpace: const AppBarSkyline()),
          body: child,
        ),
        builder: (context, data, reload) => _page(context, data, perms, reload),
      ),
    );
  }

  Widget _page(BuildContext context, _CatalogData data, WebsitePerms perms, Future<void> Function() reload) {
    final c = context.panel;
    final deals = data.products.where((p) => p.isDeal).length;
    final onCategories = _tabs.index == 0;
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Products Management'),
              Text(
                '${data.products.length} materials · ${data.rows.length} categories',
                style: AppFonts.panel(size: 12, color: c.textMuted),
              ),
            ],
          ),
        ),
flexibleSpace: const AppBarSkyline(),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextButton.icon(
              onPressed: () async {
                await context.push('/staff/website/deals');
                await reload();
              },
              icon: Icon(Icons.local_fire_department_outlined, size: 18, color: c.action),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [const Text('Deals'), const SizedBox(width: 6), _CountBadge(deals, color: c.action, filled: true)],
              ),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: c.action,
          indicatorColor: c.action,
          unselectedLabelColor: c.textMuted,
          labelStyle: AppFonts.panel(size: 13.5, weight: FontWeight.w700),
          unselectedLabelStyle: AppFonts.panel(size: 13.5, weight: FontWeight.w500),
          tabs: [
            Tab(
              height: 44,
              child: _TabLabel(icon: Icons.category_outlined, label: 'Categories', count: data.rows.length, color: _Tag.blue),
            ),
            Tab(
              height: 44,
              child: _TabLabel(
                icon: Icons.inventory_2_outlined,
                label: 'Products',
                count: data.products.length,
                color: _Tag.orange,
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: perms.canCreate
          ? FloatingActionButton.extended(
              heroTag: 'website-products-fab-${_tabs.index}',
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              onPressed: onCategories ? () => _openCategoryForm() : _newProduct,
              icon: const Icon(Icons.add_rounded),
              label: Text(onCategories ? 'New Category' : 'New Product'),
            )
          : null,
      body: TabBarView(
        controller: _tabs,
        children: [
          _CategoriesTab(
            data: data,
            perms: perms,
            reload: reload,
            onEdit: (row) => _openCategoryForm(row: row),
            onCreate: () => _openCategoryForm(),
          ),
          WebsiteProductsList(
            products: data.products,
            categories: data.categories,
            perms: perms,
            reload: reload,
            onCreate: _newProduct,
          ),
        ],
      ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  const _TabLabel({required this.icon, required this.label, required this.count, required this.color});
  final IconData icon;
  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17),
        const SizedBox(width: 6),
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 6),
        _CountBadge(count, color: color),
      ],
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge(this.count, {required this.color, this.filled = false});
  final int count;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final dark = context.panel.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: dark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(10),
        border: filled ? null : Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$count',
        style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: filled ? Colors.white : color),
      ),
    );
  }
}

// ─── Categories tab ──────────────────────────────────────────────────────────

class _CategoriesTab extends StatefulWidget {
  const _CategoriesTab({
    required this.data,
    required this.perms,
    required this.reload,
    required this.onEdit,
    required this.onCreate,
  });
  final _CatalogData data;
  final WebsitePerms perms;
  final Future<void> Function() reload;
  final ValueChanged<ProductCategoryRow> onEdit;
  final VoidCallback onCreate;

  @override
  State<_CategoriesTab> createState() => _CategoriesTabState();
}

class _CategoriesTabState extends State<_CategoriesTab> {
  String _query = '';
  int _page = 1;
  int _pageSize = 10;
  bool _saving = false;

  /// Saves [ordered] (all rows, new order) like the panel: PUT
  /// /product-categories/reorder with the saved categories' ids.
  Future<void> _saveOrder(List<ProductCategoryRow> ordered) async {
    final ids = [for (final r in ordered.where((r) => r.persisted)) r.category!.id];
    if (ids.isEmpty) return;
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => WebsiteRepository.of(context).reorderProductCategories(ids),
      success: 'Category order updated',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) await widget.reload();
  }

  void _move(List<ProductCategoryRow> rows, int index, int delta) {
    final to = index + delta;
    if (to < 0 || to >= rows.length) return;
    if (!rows[index].persisted || !rows[to].persisted) {
      showSnack(context, 'Save unpersisted categories first before reordering them');
      return;
    }
    final next = [...rows];
    next.insert(to, next.removeAt(index));
    _saveOrder(next);
  }

  Future<void> _dragReorder(List<ProductCategoryRow> rows) async {
    final persisted = rows.where((r) => r.persisted).toList();
    final ordered = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ReorderScreen(
          title: 'Category Order',
          items: [for (final r in persisted) ReorderItem(r.category!.id, r.name, r.image)],
          onSave: (ids) => WebsiteRepository.of(context).reorderProductCategories(ids),
          successMessage: 'Category order updated',
        ),
      ),
    );
    if (ordered == true) await widget.reload();
  }

  Future<void> _orderProducts(ProductCategoryRow row) async {
    final ordered = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProductOrderScreen(
          category: row.name,
          products: productsInCategory(row.name, widget.data.products),
          canUpdate: widget.perms.canUpdate,
        ),
      ),
    );
    if (ordered == true) await widget.reload();
  }

  Future<void> _delete(ProductCategoryRow row) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Category',
      message: row.productCount > 0
          ? 'Category "${row.name}" is used by ${row.productCount} product(s).'
          : 'Delete category "${row.name}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runAction(
      context,
      () => WebsiteRepository.of(context).deleteProductCategory(row.category!.id),
      success: 'Category "${row.name}" deleted successfully.',
    );
    if (done) await widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final perms = widget.perms;
    final rows = widget.data.rows;
    final q = _query.toLowerCase().trim();
    final searching = q.isNotEmpty;
    final visible = !searching
        ? rows
        : rows.where((r) => r.name.toLowerCase().contains(q) || r.slug.toLowerCase().contains(q)).toList();
    final page = PagerBar.slice(visible, _page, _pageSize);
    final canDrag = perms.canUpdate && !searching && rows.where((r) => r.persisted).length > 1;

    return RefreshIndicator(
      onRefresh: widget.reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          PanelSearchField(
            hint: 'Search categories...',
            onChanged: (v) => setState(() {
              _query = v;
              _page = 1;
            }),
          ),
          if (canDrag)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _saving ? null : () => _dragReorder(rows),
                icon: const Icon(Icons.swap_vert_rounded, size: 18),
                label: const Text('Reorder'),
              ),
            )
          else
            const SizedBox(height: 10),
          if (visible.isEmpty)
            MessageView(
              icon: Icons.category_outlined,
              title: 'No product categories found',
              actionLabel: perms.canCreate ? 'Create Category' : null,
              onAction: perms.canCreate ? widget.onCreate : null,
            ),
          for (final row in page) ...[
            _CategoryCard(
              row: row,
              position: rows.indexOf(row),
              rows: rows,
              canUpdate: perms.canUpdate,
              searching: searching,
              saving: _saving,
              onMove: (delta) => _move(rows, rows.indexOf(row), delta),
              onProducts: () => _orderProducts(row),
              actions: [
                if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, () => widget.onEdit(row)),
                if (perms.canDelete && row.persisted)
                  CardAction('Delete', Icons.delete_outline_rounded, () => _delete(row), destructive: true),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (visible.isNotEmpty)
            PagerBar(
              total: visible.length,
              page: _page,
              pageSize: _pageSize,
              sizes: const [5, 10, 20, 50, 100],
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _pageSize = s;
                _page = 1;
              }),
            ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.row,
    required this.position,
    required this.rows,
    required this.canUpdate,
    required this.searching,
    required this.saving,
    required this.onMove,
    required this.onProducts,
    required this.actions,
  });
  final ProductCategoryRow row;

  /// Index of [row] in the full (unfiltered) list.
  final int position;
  final List<ProductCategoryRow> rows;
  final bool canUpdate;
  final bool searching;
  final bool saving;
  final ValueChanged<int> onMove;
  final VoidCallback onProducts;
  final List<CardAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final movable = canUpdate && row.persisted && !searching;
    final canUp = movable && position > 0 && rows[position - 1].persisted && !saving;
    final canDown = movable && position < rows.length - 1 && rows[position + 1].persisted && !saving;
    return WebsiteItemCard(
      title: row.name,
      subtitle: 'slug: ${row.slug}',
      imageUrl: row.image,
      icon: Icons.category_outlined,
      pills: [
        Pill(position >= 0 ? '#${position + 1}' : '-', color: c.textMuted, dense: true),
        ActivePill(row.isActive),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (row.subcategories.isEmpty)
            Text('Sub Categories: None', style: AppFonts.panel(size: 12, color: c.textMuted))
          else
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [for (final s in row.subcategories) Pill(s, color: _Tag.blue, dense: true)],
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Tooltip(
                message: 'Customize product order for "${row.name}"',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onProducts,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: (row.productCount > 0 ? _Tag.orange : c.textMuted).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (row.productCount > 0 ? _Tag.orange : c.textMuted).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 13,
                          color: row.productCount > 0 ? _Tag.orange : c.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${row.productCount} product${row.productCount == 1 ? '' : 's'}',
                          style: AppFonts.panel(
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: row.productCount > 0 ? _Tag.orange : c.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              if (canUpdate) ...[
                IconButton(
                  tooltip: 'Move up',
                  visualDensity: VisualDensity.compact,
                  onPressed: canUp ? () => onMove(-1) : null,
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
                IconButton(
                  tooltip: 'Move down',
                  visualDensity: VisualDensity.compact,
                  onPressed: canDown ? () => onMove(1) : null,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
              ],
            ],
          ),
        ],
      ),
      actions: actions,
    );
  }
}

// ─── Customize Product Order ─────────────────────────────────────────────────

/// The panel's "Customize Product Order" dialog for one category: drag or use
/// the arrows, then Save Order (PUT /products/reorder). View-only without
/// update rights. Pops `true` once saved.
class ProductOrderScreen extends StatefulWidget {
  const ProductOrderScreen({super.key, required this.category, required this.products, required this.canUpdate});
  final String category;
  final List<WebsiteProduct> products;
  final bool canUpdate;

  @override
  State<ProductOrderScreen> createState() => _ProductOrderScreenState();
}

class _ProductOrderScreenState extends State<ProductOrderScreen> {
  late final List<WebsiteProduct> _items = [...widget.products];
  bool _saving = false;

  void _move(int from, int to) {
    if (!widget.canUpdate) return;
    setState(() => _items.insert(to, _items.removeAt(from)));
  }

  Future<void> _save() async {
    final ids = _items.map((p) => p.id).where((id) => id.isNotEmpty).toList();
    if (ids.isEmpty) return;
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => WebsiteRepository.of(context).reorderProducts(ids),
      success: 'Product order updated for "${widget.category}"',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final n = _items.length;
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Customize Product Order'),
              Text(widget.category, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: _Tag.orange)),
            ],
          ),
        ),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: c.bgCard,
            border: Border(top: BorderSide(color: c.borderSubtle)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$n ${n == 1 ? 'product' : 'products'} — drag rows or use arrows to reorder',
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
              ),
              if (widget.canUpdate && n > 0) ...[
                const SizedBox(width: 10),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Save Order'),
                ),
              ],
            ],
          ),
        ),
      ),
      body: n == 0
          ? MessageView(icon: Icons.inventory_2_outlined, title: 'No products found in "${widget.category}"')
          : ReorderableListView.builder(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
              itemCount: n,
              onReorderItem: _move,
              itemBuilder: (context, i) {
                final p = _items[i];
                return Padding(
                  key: ValueKey(p.id.isEmpty ? 'p-$i' : p.id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: PanelCard(
                    padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                    child: Row(
                      children: [
                        Pill('${i + 1}', color: c.textSecondary, dense: true),
                        const SizedBox(width: 8),
                        WebsiteThumb(url: p.image, icon: Icons.inventory_2_outlined, size: 42, radius: 9),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                              ),
                              const SizedBox(height: 3),
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (p.subCategory.isNotEmpty) Pill(p.subCategory, color: _Tag.blue, dense: true),
                                  if (p.brand.isNotEmpty) Pill(p.brand, color: _Tag.cyan, dense: true),
                                  if (p.productCode.isNotEmpty) Pill(p.productCode, color: c.textMuted, dense: true),
                                  Text(productPriceText(p.price), style: AppFonts.panel(size: 11, color: c.textMuted)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Pill(
                          p.isActive ? 'Visible' : 'Hidden',
                          color: p.isActive ? _Tag.green : c.textMuted,
                          dense: true,
                        ),
                        if (widget.canUpdate) ...[
                          IconButton(
                            tooltip: 'Move up',
                            visualDensity: VisualDensity.compact,
                            onPressed: i == 0 || _saving ? null : () => _move(i, i - 1),
                            icon: const Icon(Icons.keyboard_arrow_up_rounded),
                          ),
                          IconButton(
                            tooltip: 'Move down',
                            visualDensity: VisualDensity.compact,
                            onPressed: i == n - 1 || _saving ? null : () => _move(i, i + 1),
                            icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.drag_indicator_rounded, color: c.textSubtle),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ─── Products tab ────────────────────────────────────────────────────────────

/// Searchable, category-filtered product list (10 per page) with the panel's
/// row data, deal / visibility switches and actions.
class WebsiteProductsList extends StatefulWidget {
  const WebsiteProductsList({
    super.key,
    required this.products,
    required this.perms,
    required this.reload,
    this.categories = const [],
    this.onCreate,
  });
  final List<WebsiteProduct> products;
  final WebsitePerms perms;
  final Future<void> Function() reload;

  /// Saved categories (GET /product-categories): first in the category filter.
  final List<ProductCategory> categories;

  /// "Add Product" in the empty state (creators only).
  final VoidCallback? onCreate;

  @override
  State<WebsiteProductsList> createState() => _WebsiteProductsListState();
}

class _WebsiteProductsListState extends State<WebsiteProductsList> {
  String _query = '';
  String _category = 'ALL';

  /// "All Product Types (Primary / Secondary)": none picked = every type.
  final Set<String> _types = {};

  /// Bumped by Reset so the search box starts empty again.
  int _searchGen = 0;
  int _page = 1;
  int _pageSize = 10;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final all = widget.products;
    final options = productFilterCategories(widget.categories, all);
    final visible = filterCatalogProducts(all, query: _query, category: _category, types: _types);
    final filtered = _query.trim().isNotEmpty || _category != 'ALL' || _types.isNotEmpty;
    final page = PagerBar.slice(visible, _page, _pageSize);

    return RefreshIndicator(
      onRefresh: widget.reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          PanelSearchField(
            key: ValueKey('product-search-$_searchGen'),
            hint: 'Search products...',
            onChanged: (v) => setState(() {
              _query = v;
              _page = 1;
            }),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: options.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final o = i == 0 ? 'ALL' : options[i - 1];
                final on = o == _category;
                return ChoiceChip(
                  label: Text(i == 0 ? 'All Categories' : o),
                  selected: on,
                  showCheckmark: false,
                  selectedColor: c.actionSoft,
                  labelStyle: AppFonts.panel(
                    size: 12.5,
                    weight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? c.action : c.textSecondary,
                  ),
                  side: BorderSide(color: on ? c.actionBorder : c.border),
                  onSelected: (_) => setState(() {
                    _category = o;
                    _page = 1;
                  }),
                );
              },
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (value, label) in const [
                      ('', 'All Product Types'),
                      ('primary', 'Primary'),
                      ('secondary', 'Secondary'),
                    ])
                      () {
                        final on = value.isEmpty ? _types.isEmpty : _types.contains(value);
                        return FilterChip(
                          label: Text(label),
                          selected: on,
                          showCheckmark: value.isNotEmpty,
                          checkmarkColor: c.action,
                          selectedColor: c.actionSoft,
                          labelStyle: AppFonts.panel(
                            size: 12.5,
                            weight: on ? FontWeight.w700 : FontWeight.w500,
                            color: on ? c.action : c.textSecondary,
                          ),
                          side: BorderSide(color: on ? c.actionBorder : c.border),
                          onSelected: (_) => setState(() {
                            if (value.isEmpty) {
                              _types.clear();
                            } else if (!_types.remove(value)) {
                              _types.add(value);
                            }
                            _page = 1;
                          }),
                        );
                      }(),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: filtered
                    ? () => setState(() {
                        _query = '';
                        _category = 'ALL';
                        _types.clear();
                        _searchGen++;
                        _page = 1;
                      })
                    : null,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reset'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (visible.isEmpty)
            MessageView(
              icon: Icons.inventory_2_outlined,
              title: 'No products found',
              actionLabel: widget.perms.canCreate && widget.onCreate != null ? 'Add Product' : null,
              onAction: widget.perms.canCreate ? widget.onCreate : null,
            ),
          for (final p in page) ...[
            ProductCard(product: p, perms: widget.perms, onChanged: widget.reload),
            const SizedBox(height: 10),
          ],
          if (visible.isNotEmpty)
            PagerBar(
              total: visible.length,
              page: _page,
              pageSize: _pageSize,
              sizes: const [5, 10, 20, 50, 100],
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _pageSize = s;
                _page = 1;
              }),
            ),
        ],
      ),
    );
  }
}

/// Visibility / deal / delete actions of a product row (same calls and
/// messages as the panel).
class ProductActions {
  ProductActions._();

  /// PUT /products/:id { isActive }.
  static Future<bool> toggleActive(BuildContext context, WebsiteProduct p) {
    final next = !p.isActive;
    return runAction(
      context,
      () => WebsiteRepository.of(context).setProductActive(p.id, next),
      success: 'Product visibility set to ${next ? 'Visible' : 'Hidden'} for "${p.name}".',
    );
  }

  /// PUT /products/:id { isDeal }.
  static Future<bool> toggleDeal(BuildContext context, WebsiteProduct p) {
    final next = !p.isDeal;
    return runAction(
      context,
      () => WebsiteRepository.of(context).setProductDeal(p.id, next),
      success: 'Deal of Day ${next ? 'enabled' : 'disabled'} for "${p.name}".',
    );
  }

  /// "Delete Product" confirm, then DELETE /products/:id.
  static Future<bool> delete(BuildContext context, WebsiteProduct p) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Product',
      message: 'Are you sure you want to delete "${p.name}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return false;
    return runAction(
      context,
      () => WebsiteRepository.of(context).deleteProduct(p.id),
      success: 'Product "${p.name}" deleted.',
    );
  }
}

/// A product row of the panel as a card: tags, price / unit / GST, stock,
/// Deal of Day and visibility switches, View / Edit / Delete.
class ProductCard extends StatefulWidget {
  const ProductCard({super.key, required this.product, required this.perms, required this.onChanged});
  final WebsiteProduct product;
  final WebsitePerms perms;
  final Future<void> Function() onChanged;

  @override
  State<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<ProductCard> {
  bool _busy = false;

  Future<void> _run(Future<bool> Function() action) async {
    setState(() => _busy = true);
    final ok = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = widget.product;
    final perms = widget.perms;
    final category = productCategoryOf(p);
    final inStock = p.stock > 0;

    Future<void> open() async {
      final changed = await context.push<bool>('/staff/website/products/${p.id}');
      if (changed == true) await widget.onChanged();
    }

    Future<void> edit() async {
      final saved = await context.push<bool>('/staff/website/products/${p.id}/edit');
      if (saved == true) await widget.onChanged();
    }

    return WebsiteItemCard(
      title: p.name,
      imageUrl: p.image,
      icon: Icons.inventory_2_outlined,
      thumbSize: 56,
      onTap: perms.canUpdate ? edit : open,
      pills: [
        if (category.isNotEmpty) Pill(category, color: _Tag.orange, dense: true),
        if (p.subCategory.isNotEmpty) Pill('📂 ${p.subCategory}', color: _Tag.volcano, dense: true),
        for (final t in productSpecTags(p)) Pill(t.label, color: _Tag.of(t.color), dense: true),
        if (p.offer.isNotEmpty) Pill('🏷️ ${p.offer}', color: _Tag.magenta, dense: true),
        if (p.productCode.isNotEmpty) Pill(p.productCode, color: c.textMuted, dense: true),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              Text(
                productPriceText(p.price),
                style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: c.textPrimary),
              ),
              Text('/ ${p.unit}', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              Pill('GST ${productGstText(p)}', color: _Tag.green, dense: true),
            ],
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'Stock: ', style: AppFonts.panel(size: 12, color: c.textMuted)),
                TextSpan(
                  text: numText(p.stock),
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: inStock ? _Tag.green : _Tag.red),
                ),
                TextSpan(text: '  ·  ${inStock ? 'In Stock' : 'Out'}', style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _MiniSwitch(
                label: 'Deal of Day',
                value: p.isDeal,
                color: _Tag.orange,
                onChanged: perms.canUpdate && !_busy ? (_) => _run(() => ProductActions.toggleDeal(context, p)) : null,
              ),
              _MiniSwitch(
                label: p.isActive ? 'Visible' : 'Hidden',
                value: p.isActive,
                color: c.action,
                onChanged: perms.canUpdate && !_busy ? (_) => _run(() => ProductActions.toggleActive(context, p)) : null,
              ),
            ],
          ),
        ],
      ),
      actions: [
        CardAction('View', Icons.visibility_outlined, open),
        if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, edit),
        if (perms.canDelete)
          CardAction('Delete', Icons.delete_outline_rounded, () async {
            if (await ProductActions.delete(context, p)) await widget.onChanged();
          }, destructive: true),
      ],
    );
  }
}

class _MiniSwitch extends StatelessWidget {
  const _MiniSwitch({required this.label, required this.value, required this.color, required this.onChanged});
  final String label;
  final bool value;
  final Color color;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform.scale(
          scale: 0.75,
          child: Switch.adaptive(value: value, onChanged: onChanged, activeThumbColor: color),
        ),
        Text(label, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary)),
      ],
    );
  }
}

// ─── Product details ─────────────────────────────────────────────────────────

/// /staff/website/products/:id — the panel's "Product Details" view: image,
/// name, category / brand / grade / code tags, price (tax inc.), MRP, stock,
/// GST and description, with Edit Product. Pops `true` after an edit.
class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});
  final String productId;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final _key = GlobalKey<AsyncBuilderState<WebsiteProduct>>();
  bool _changed = false;

  @override
  Widget build(BuildContext context) {
    final perms = WebsitePerms.of(context, WebsiteSub.products);
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.products,
      title: 'Product',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: AsyncBuilder<WebsiteProduct>(
          key: _key,
          load: () => WebsiteRepository.of(context).product(widget.productId),
          frame: (child) => Scaffold(
            appBar: AppBar(title: const LiveTitle(Text('Product Details')), flexibleSpace: const AppBarSkyline()),
            body: child,
          ),
          builder: (context, p, reload) => Scaffold(
            appBar: AppBar(title: const LiveTitle(Text('Product Details')), flexibleSpace: const AppBarSkyline()),
            bottomNavigationBar: perms.canUpdate
                ? SubmitBar(
                    label: 'Edit Product',
                    icon: Icons.edit_outlined,
                    onPressed: () async {
                      final saved = await context.push<bool>('/staff/website/products/${p.id}/edit');
                      if (saved == true) {
                        _changed = true;
                        await reload();
                      }
                    },
                  )
                : null,
            body: RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
                children: [
                  _ProductHeader(product: p),
                  const SizedBox(height: 12),
                  _ProductFigures(product: p),
                  if (p.description.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    PanelCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Description:',
                            style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: context.panel.textSecondary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            p.description,
                            style: AppFonts.panel(size: 13, height: 1.45, color: context.panel.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductHeader extends StatelessWidget {
  const _ProductHeader({required this.product});
  final WebsiteProduct product;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = product;
    final category = productCategoryOf(p);
    return PanelCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WebsiteThumb(url: p.image, icon: Icons.inventory_2_outlined, size: 88, radius: 10),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.textPrimary)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (category.isNotEmpty) Pill(category, color: _Tag.orange, dense: true),
                    if (p.brand.isNotEmpty) Pill(p.brand, color: _Tag.blue, dense: true),
                    if (p.grade.isNotEmpty) Pill(p.grade, color: _Tag.purple, dense: true),
                    if (p.productCode.isNotEmpty) Pill(p.productCode, color: c.textMuted, dense: true),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductFigures extends StatelessWidget {
  const _ProductFigures({required this.product});
  final WebsiteProduct product;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = product;
    Widget cell(String label, Widget value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
          const SizedBox(height: 3),
          value,
        ],
      ),
    );
    return PanelCard(
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cell(
                'Price (Tax Inc.):',
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: productPriceText(p.price),
                        style: AppFonts.panel(size: 16, weight: FontWeight.w800, color: _Tag.green),
                      ),
                      TextSpan(text: '  / ${p.unit}', style: AppFonts.panel(size: 11, color: c.textMuted)),
                    ],
                  ),
                ),
              ),
              cell(
                'MRP:',
                Text(
                  productPriceText(p.mrp),
                  style: AppFonts.panel(
                    size: 14,
                    weight: FontWeight.w600,
                    color: c.textMuted,
                  ).copyWith(decoration: p.mrp > p.price ? TextDecoration.lineThrough : TextDecoration.none),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cell(
                'Stock:',
                Text(
                  '${numText(p.stock)} ${p.unit}',
                  style: AppFonts.panel(
                    size: 13,
                    weight: FontWeight.w700,
                    color: p.stock > 0 ? c.textPrimary : _Tag.red,
                  ),
                ),
              ),
              cell(
                'GST:',
                Align(
                  alignment: Alignment.centerLeft,
                  child: Pill(productGstText(p), color: _Tag.green, dense: true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Options of a stored quote specification (`{options, value}` or a list / string).
List<String> quoteOptionsOf(dynamic spec) {
  if (spec is Map) {
    final m = asJson(spec);
    final opts = m['options'];
    if (opts is List && opts.isNotEmpty) return parseOptionsList(opts);
    return parseOptionsList(m['value']);
  }
  return parseOptionsList(spec);
}

/// Port of Createproduct.jsx `parseOptionsList`: splits on , newline | / and de-duplicates.
List<String> parseOptionsList(dynamic value) {
  if (value == null) return const [];
  if (value is List) {
    final out = <String>[];
    for (final v in value) {
      for (final s in parseOptionsList(v is Map ? (v['value'] ?? v['name'] ?? v['label']) : v)) {
        if (!out.contains(s)) out.add(s);
      }
    }
    return out;
  }
  if (value is Map) return quoteOptionsOf(value);
  final out = <String>[];
  for (final part in value.toString().split(RegExp(r'[,\n|/]+'))) {
    final t = part.trim();
    if (t.isNotEmpty && !out.contains(t)) out.add(t);
  }
  return out;
}

/// GST breakdown exactly as Createproduct.jsx `taxCalculation`.
class ProductTax {
  const ProductTax({
    required this.baseRate,
    required this.cgst,
    required this.sgst,
    required this.totalTax,
    required this.finalPrice,
  });

  final num baseRate;
  final num cgst;
  final num sgst;
  final num totalTax;
  final num finalPrice;

  static num _r2(num v) => (v * 100).round() / 100;

  static ProductTax compute({required num price, required num gst, required bool inclusive}) {
    if (price <= 0) return const ProductTax(baseRate: 0, cgst: 0, sgst: 0, totalTax: 0, finalPrice: 0);
    if (inclusive) {
      final base = _r2(price / (1 + gst / 100));
      final tax = _r2(price - base);
      final cgst = _r2(tax / 2);
      return ProductTax(baseRate: base, cgst: cgst, sgst: _r2(tax - cgst), totalTax: tax, finalPrice: price);
    }
    final tax = _r2(price * gst / 100);
    final cgst = _r2(tax / 2);
    return ProductTax(
      baseRate: price,
      cgst: cgst,
      sgst: _r2(tax - cgst),
      totalTax: tax,
      finalPrice: _r2(price + tax),
    );
  }
}

// ─── Reorder ─────────────────────────────────────────────────────────────────

class ReorderItem {
  const ReorderItem(this.id, this.title, this.imageUrl, {this.subtitle});
  final String id;
  final String title;
  final String imageUrl;
  final String? subtitle;
}

/// Drag-to-reorder list saved with one call (`orderedIds`). Pops `true` when saved.
class ReorderScreen extends StatefulWidget {
  const ReorderScreen({
    super.key,
    required this.title,
    required this.items,
    required this.onSave,
    required this.successMessage,
    this.hint,
  });

  final String title;
  final String? hint;
  final List<ReorderItem> items;
  final Future<void> Function(List<String> orderedIds) onSave;
  final String successMessage;

  @override
  State<ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends State<ReorderScreen> {
  late final List<ReorderItem> _items = [...widget.items];
  bool _saving = false;
  bool _dirty = false;

  void _move(int from, int to) {
    setState(() {
      final item = _items.removeAt(from);
      _items.insert(to, item);
      _dirty = true;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => widget.onSave(_items.map((i) => i.id).toList()),
      success: widget.successMessage,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(widget.title)), flexibleSpace: const AppBarSkyline()),
      bottomNavigationBar: SubmitBar(
        label: 'Save Order',
        icon: Icons.save_outlined,
        loading: _saving,
        onPressed: _dirty ? _save : null,
      ),
      body: Column(
        children: [
          if (widget.hint != null)
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: HintText(widget.hint!)),
          Expanded(
            child: _items.isEmpty
                ? const MessageView(icon: Icons.low_priority_rounded, title: 'Nothing to reorder')
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                    itemCount: _items.length,
                    onReorderItem: _move,
                    itemBuilder: (context, i) {
                      final item = _items[i];
                      return Padding(
                        key: ValueKey(item.id),
                        padding: const EdgeInsets.only(bottom: 8),
                        child: PanelCard(
                          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 26,
                                child: Text(
                                  '${i + 1}',
                                  style: AppFonts.panel(
                                    size: 13,
                                    weight: FontWeight.w700,
                                    color: c.textMuted,
                                  ),
                                ),
                              ),
                              WebsiteThumb(url: item.imageUrl, size: 42, radius: 9),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppFonts.panel(
                                        size: 14,
                                        weight: FontWeight.w600,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                    if (item.subtitle != null)
                                      Text(
                                        item.subtitle!,
                                        style: AppFonts.panel(size: 12, color: c.textMuted),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Move up',
                                visualDensity: VisualDensity.compact,
                                onPressed: i == 0 ? null : () => _move(i, i - 1),
                                icon: const Icon(Icons.keyboard_arrow_up_rounded),
                              ),
                              IconButton(
                                tooltip: 'Move down',
                                visualDensity: VisualDensity.compact,
                                onPressed: i == _items.length - 1 ? null : () => _move(i, i + 1),
                                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                              ),
                              ReorderableDragStartListener(
                                index: i,
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Icon(Icons.drag_indicator_rounded, color: c.textSubtle),
                                ),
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


// ─── Category form ───────────────────────────────────────────────────────────

/// The panel's Create Category / Edit Category dialog as a page: Product
/// Category Name, Category Image and ordered Sub Categories (each with an
/// optional image). Rows with an empty name are dropped on save.
class ProductCategoryFormScreen extends StatefulWidget {
  const ProductCategoryFormScreen({
    super.key,
    this.category,
    this.initialName = '',
    this.existingNames = const [],
    this.editingRow,
  });

  /// The saved category being edited (null to create; also null when editing
  /// a category that so far only exists on products — saving creates it).
  final ProductCategory? category;
  final String initialName;

  /// Kept for compatibility; the panel does not check for duplicate names.
  final List<String> existingNames;

  /// Opened from a row's Edit; defaults to whether [category] is set.
  final bool? editingRow;

  /// Edit mode (title "Edit Category", button "Save", "updated" message).
  bool get editing => editingRow ?? category != null;

  @override
  State<ProductCategoryFormScreen> createState() => _ProductCategoryFormScreenState();
}

class _ProductCategoryFormScreenState extends State<ProductCategoryFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name ?? widget.initialName);
  late final String _existingImage = widget.category == null ? '' : _categoryImage(widget.category!.raw);
  PickedUpload? _image;
  late final List<_SubRow> _subs = [
    for (final s in widget.category?.subcategories ?? const <ProductSubcategory>[])
      _SubRow(SubcategoryInput(name: s.name, existingImage: s.image)),
  ];
  bool _saving = false;

  /// Saved categories are updated; anything else (new, or only on products) is created.
  bool get _persisted {
    final id = widget.category?.id ?? '';
    return id.isNotEmpty && !id.startsWith('prod-cat-');
  }

  @override
  void dispose() {
    _name.dispose();
    for (final s in _subs) {
      s.controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    for (final s in _subs) {
      s.input.name = s.controller.text.trim();
    }
    setState(() => _saving = true);
    final name = _name.text.trim();
    final ok = await runAction(
      context,
      () => WebsiteRepository.of(context).saveProductCategory(
        id: _persisted ? widget.category!.id : null,
        name: name,
        image: _image,
        subcategories: _subs.map((s) => s.input).toList(),
      ),
      success: 'Product Category "$name" ${widget.editing ? 'updated' : 'created'} successfully!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return WebsiteFormPage(
      title: widget.editing ? 'Edit Category' : 'Create Category',
      formKey: _form,
      saving: _saving,
      submitLabel: widget.editing ? 'Save' : 'Create',
      onSubmit: _save,
      children: [
        FormSection(
          title: 'Category',
          icon: Icons.category_outlined,
          children: [
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Product Category Name *',
                hintText: 'e.g. Cement, Steel & TMT',
              ),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter product category name' : null,
            ),
            SingleImageField(
              label: 'Category Image',
              existingUrl: _existingImage,
              picked: _image,
              onPicked: (f) => setState(() => _image = f),
            ),
          ],
        ),
        FormSection(
          title: 'Sub Categories',
          icon: Icons.account_tree_outlined,
          trailing: TextButton.icon(
            onPressed: () => setState(() => _subs.add(_SubRow(SubcategoryInput()))),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add Sub Category'),
          ),
          children: [
            if (_subs.isEmpty) const HintText('No sub categories added yet. Click "+ Add Sub Category" to add one.'),
            for (var i = 0; i < _subs.length; i++)
              Container(
                key: ObjectKey(_subs[i]),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.bgMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          '#${i + 1}',
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textMuted),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Move up',
                          visualDensity: VisualDensity.compact,
                          onPressed: i == 0 ? null : () => setState(() => _subs.insert(i - 1, _subs.removeAt(i))),
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                        ),
                        IconButton(
                          tooltip: 'Move down',
                          visualDensity: VisualDensity.compact,
                          onPressed: i == _subs.length - 1
                              ? null
                              : () => setState(() => _subs.insert(i + 1, _subs.removeAt(i))),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _subs.removeAt(i).controller.dispose()),
                          icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                        ),
                      ],
                    ),
                    PanelTextField(
                      controller: _subs[i].controller,
                      label: 'Sub Category Name',
                      hint: 'Sub Category Name (e.g. Ambuja, Chettinad)',
                    ),
                    const SizedBox(height: 10),
                    SingleImageField(
                      label: 'Image',
                      existingUrl: _subs[i].input.existingImage,
                      picked: _subs[i].input.picked,
                      onPicked: (f) => setState(() => _subs[i].input.picked = f),
                      onRemoveExisting: () => setState(() => _subs[i].input.existingImage = ''),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SubRow {
  _SubRow(this.input) : controller = TextEditingController(text: input.name);
  final SubcategoryInput input;
  final TextEditingController controller;
}
