import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../vendors/module_kit.dart';
import '../widgets/staff_widgets.dart';
import 'website_common.dart';
import 'website_repository.dart';

// Deals of the Day: mirrors the live web page `_Oe` (/admin/deals). Products
// flagged `isDeal` fill the Home page carousel ribbon; add / remove with
// PUT /products/:id { isDeal }.

final _wholeInr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

/// The web's `RM`: `Intl.NumberFormat('en-IN', {currency: 'INR', maximumFractionDigits: 0})`.
String dealPriceText(num value) => _wholeInr.format(value);

num _jsNumber(dynamic v) {
  if (v == null || v == false) return 0;
  if (v == true) return 1;
  if (v is num) return v.isNaN ? 0 : v;
  final s = v.toString().trim();
  if (s.isEmpty) return 0;
  return num.tryParse(s) ?? 0;
}

bool _truthy(dynamic v) => v != null && v != false && v != 0 && v != '';

/// The web's `hOe`: first productImages / images entry, else image,
/// primaryImage, thumbnail or coverImage (string or `{url}`).
String dealImageOf(Json raw) {
  String fromList(dynamic list) {
    if (list is! List) return '';
    for (final t in list) {
      if (t is String && t.trim().isNotEmpty) return t.trim();
      if (t is Map && t['url'] is String && (t['url'] as String).trim().isNotEmpty) return (t['url'] as String).trim();
    }
    return '';
  }

  final a = fromList(raw['productImages']);
  if (a.isNotEmpty) return a;
  final b = fromList(raw['images']);
  if (b.isNotEmpty) return b;
  for (final k in const ['image', 'primaryImage', 'thumbnail', 'coverImage']) {
    final v = raw[k];
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is Map && v['url'] is String && (v['url'] as String).trim().isNotEmpty) return (v['url'] as String).trim();
  }
  return '';
}

/// One product as the deals page maps it (`p` in `_Oe`).
class DealProduct {
  DealProduct(this.product) : raw = product.raw {
    final r = raw;
    // Number(originalRate === undefined ? price || 0 : originalRate) || 0
    price = _jsNumber(r.containsKey('originalRate') ? r['originalRate'] : r['price']);
    // Number(mrpRate === undefined ? mrp || 0 : mrpRate) || price
    final m = _jsNumber(r.containsKey('mrpRate') ? r['mrpRate'] : r['mrp']);
    mrp = m == 0 ? price : m;
    discountPct = mrp > price ? ((mrp - price) / mrp * 100).round() : 0;
    final c = r['category'];
    final pc = r['productCategory'];
    if (c is Map || (c == null && r.containsKey('category'))) {
      // typeof category == 'object' (null included): Title || name || 'General'.
      category = c is Map ? str(asJson(c), const ['Title', 'name'], 'General') : 'General';
    } else if (pc is String && pc.trim().isNotEmpty) {
      category = pc.trim();
    } else {
      category = _truthy(c) ? c.toString() : 'General';
    }
    final n = r['productName'] ?? r['name'];
    name = _truthy(n) ? n.toString() : 'Product';
    brand = _truthy(r['brand']) ? r['brand'].toString() : '';
    grade = _truthy(r['grade']) ? r['grade'].toString() : '';
    final code = _truthy(r['productCode']) ? r['productCode'] : r['sku'];
    productCode = _truthy(code) ? code.toString() : '';
    unit = _truthy(r['unit']) ? r['unit'].toString() : 'unit';
    image = dealImageOf(r);
    isDeal = _truthy(r['isDeal']);
  }

  final WebsiteProduct product;
  final Json raw;
  late final num price;
  late final num mrp;
  late final int discountPct;
  late final String category;
  late final String name;
  late final String brand;
  late final String grade;
  late final String productCode;
  late final String unit;
  late final String image;
  late final bool isDeal;

  String get id => product.id;
}

/// Category select options: distinct categories, sorted.
List<String> dealCategories(List<DealProduct> all) =>
    ({for (final p in all) p.category}.where((c) => c.isNotEmpty).toList()..sort());

/// Products that can still be added: not deals, in [category] ('ALL' = any)
/// and matching [query] on name, category, brand, grade or productCode.
List<DealProduct> availableDealProducts(List<DealProduct> all, {String query = '', String category = 'ALL'}) {
  final q = query.trim().toLowerCase();
  return all.where((p) {
    if (p.isDeal) return false;
    if (category != 'ALL' && p.category != category) return false;
    if (q.isEmpty) return true;
    return [p.name, p.category, p.brand, p.grade, p.productCode].any((s) => s.toLowerCase().contains(q));
  }).toList();
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

class WebsiteDealsScreen extends StatefulWidget {
  const WebsiteDealsScreen({super.key});

  @override
  State<WebsiteDealsScreen> createState() => _WebsiteDealsScreenState();
}

class _WebsiteDealsScreenState extends State<WebsiteDealsScreen> {
  final _key = GlobalKey<AsyncBuilderState<List<WebsiteProduct>>>();
  String _query = '';
  String _category = 'ALL';
  String? _busyId;
  String _error = '';

  Future<void> _toggle(DealProduct p, bool deal) async {
    setState(() {
      _error = '';
      _busyId = p.id;
    });
    try {
      await WebsiteRepository.of(context).setProductDeal(p.id, deal);
      if (!mounted) return;
      showSnack(
        context,
        deal ? '"${p.name}" added to Deals of the Day!' : '"${p.name}" removed from Deals of the Day.',
      );
      await _key.currentState?.reload();
    } catch (e) {
      if (!mounted) return;
      final message = e is ApiException
          ? e.message
          : (deal ? 'Could not add to deals.' : 'Could not remove from deals.');
      setState(() => _error = message);
      showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deals = WebsitePerms.of(context, WebsiteSub.deals);
    final products = WebsitePerms.of(context, WebsiteSub.products);
    // The web page shows the buttons to everyone; PUT /products/:id needs an update right.
    final canToggle = deals.canUpdate || products.canUpdate;
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.deals,
      title: 'Deals of the Day',
      child: Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Deals of the Day')), flexibleSpace: const AppBarSkyline()),
        body: AsyncBuilder<List<WebsiteProduct>>(
          key: _key,
          load: () => WebsiteRepository.of(context).products(),
          builder: (context, all, reload) => _body(context, all.map(DealProduct.new).toList(), reload, canToggle),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<DealProduct> all, Future<void> Function() reload, bool canToggle) {
    final c = context.panel;
    final live = all.where((p) => p.isDeal).toList();
    final categories = dealCategories(all);
    if (_category != 'ALL' && !categories.contains(_category)) _category = 'ALL';
    final available = availableDealProducts(all, query: _query, category: _category);

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          // Text(
          //   '${_plural(live.length, 'product')} featured — shown on the Home page carousel ribbon.',
          //   style: AppFonts.panel(size: 13, color: c.textMuted),
          // ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ErrorBanner(message: _error, onClose: () => setState(() => _error = '')),
          ],
          const SizedBox(height: 12),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.category_outlined, size: 16, color: c.action),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Active Deals',
                        style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    Pill('${_plural(live.length, 'deal')} live', color: c.action, dense: true),
                  ],
                ),
                const SizedBox(height: 12),
                if (live.isEmpty)
                  const InlineEmpty('No deals yet')
                else
                  LayoutBuilder(
                    builder: (context, box) {
                      final w = (box.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (var i = 0; i < live.length; i++)
                            SizedBox(
                              width: w,
                              child: _SlotTile(
                                product: live[i],
                                slot: i + 1,
                                busy: _busyId == live[i].id,
                                onRemove: canToggle ? () => _toggle(live[i], false) : null,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PanelSearchField(hint: 'Search products...', onChanged: (v) => setState(() => _query = v)),
          const SizedBox(height: 4),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: categories.length + 1,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final value = i == 0 ? 'ALL' : categories[i - 1];
                return ChoiceChip(
                  label: Text(i == 0 ? 'All Categories' : value),
                  selected: _category == value,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _category = value),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Showing ${_plural(available.length, 'available product')}',
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          if (available.isEmpty)
            PanelCard(
              child: InlineEmpty(
                all.length == live.length
                    ? 'All products are currently featured in Deals of the Day.'
                    : 'No matching products found. Try adjusting your search or category filter.',
              ),
            )
          else
            for (final p in available) ...[
              _AvailableCard(
                product: p,
                busy: _busyId == p.id,
                onAdd: canToggle ? () => _toggle(p, true) : null,
              ),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text("Need a product that isn't in the catalog yet? ", style: AppFonts.panel(size: 13, color: c.textMuted)),
              InkWell(
                onTap: () async {
                  final created = await context.push<bool>('/staff/website/products/new');
                  if (created == true) await reload();
                },
                child: Text(
                  'Add it first',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.action),
                ),
              ),
              Text(', then come back here to feature it.', style: AppFonts.panel(size: 13, color: c.textMuted)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The web's closable error Alert above the deals.
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onClose});
  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: c.isDark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppFonts.panel(size: 13, color: c.textPrimary)),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, size: 18, color: c.textMuted),
          ),
        ],
      ),
    );
  }
}

/// An active deal: square tile with "Slot n", remove button, image, "% OFF",
/// name and price (when above zero).
class _SlotTile extends StatelessWidget {
  const _SlotTile({required this.product, required this.slot, required this.busy, this.onRemove});
  final DealProduct product;
  final int slot;
  final bool busy;
  final VoidCallback? onRemove;

  static const _orange = Color(0xFFEA580C);
  static const _green = Color(0xFF16A34A);

  @override
  Widget build(BuildContext context) {
    final p = product;
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFFED7AA), width: 1.5),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            p.image.isEmpty
                ? Container(
                    color: const Color(0xFFFFF7ED),
                    child: const Icon(Icons.inventory_2_outlined, color: _orange, size: 36),
                  )
                : AppNetworkImage(p.image, fit: BoxFit.cover, placeholderIcon: Icons.inventory_2_outlined),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 14, 6, 4),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xEB0F172A), Color(0xB30F172A), Color(0x000F172A)],
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: const Color(0xFFF8FAFC)),
                    ),
                    if (p.price > 0)
                      Text(
                        dealPriceText(p.price),
                        style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: const Color(0xFFFED7AA)),
                      ),
                  ],
                ),
              ),
            ),
            if (p.discountPct > 0)
              Positioned(
                left: 6,
                bottom: 42,
                child: _Badge('${p.discountPct}% OFF', color: _green),
              ),
            Positioned(
              top: 6,
              left: 6,
              child: _Badge('Slot $slot', color: _orange.withValues(alpha: 0.92)),
            ),
            if (onRemove != null || busy)
              Positioned(
                top: 4,
                right: 4,
                child: Tooltip(
                  message: 'Remove from deals',
                  child: Material(
                    color: const Color(0xBF0F172A),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: busy ? null : onRemove,
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: busy
                            ? const Padding(
                                padding: EdgeInsets.all(6),
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)),
      child: Text(text, style: AppFonts.panel(size: 10, weight: FontWeight.w700, color: Colors.white)),
    );
  }
}

/// A product that can be added: image, name, category / brand / grade tags,
/// price, struck MRP, "% OFF", "/ unit" and the round add button.
class _AvailableCard extends StatelessWidget {
  const _AvailableCard({required this.product, required this.busy, this.onAdd});
  final DealProduct product;
  final bool busy;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = product;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          WebsiteThumb(url: p.image, icon: Icons.inventory_2_outlined, size: 64, radius: 10),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    Pill(p.category, color: const Color(0xFFEA580C), dense: true),
                    if (p.brand.isNotEmpty) Pill(p.brand, color: const Color(0xFF2563EB), dense: true),
                    if (p.grade.isNotEmpty) Pill(p.grade, color: const Color(0xFF8B5CF6), dense: true),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Text(
                      dealPriceText(p.price),
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (p.mrp > p.price)
                      Text(
                        dealPriceText(p.mrp),
                        style: AppFonts.panel(
                          size: 11,
                          color: c.textSubtle,
                        ).copyWith(decoration: TextDecoration.lineThrough),
                      ),
                    if (p.discountPct > 0)
                      Text(
                        '${p.discountPct}% OFF',
                        style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: const Color(0xFF16A34A)),
                      ),
                    if (p.unit.isNotEmpty) Text('/ ${p.unit}', style: AppFonts.panel(size: 11, color: c.textMuted)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(10),
              child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (onAdd != null)
            IconButton.filled(
              tooltip: 'Add to Deals of the Day',
              style: IconButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
    );
  }
}
