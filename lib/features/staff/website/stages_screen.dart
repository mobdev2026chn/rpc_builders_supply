import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/customer_detail_logic.dart' show tagBlue, tagGreen, tagOrange, tagPurple;
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'website_common.dart';
import 'website_repository.dart';

String _stageError(Object e, String fallback) =>
    e is ApiException && e.message.isNotEmpty ? e.message : fallback;

// Stage Management — mirrors Frontend/src/pages/panel/websitemanagement/AdminStageManagement.jsx
// (/admin/stages): Create Stage form with cascading multi-select dropdowns and
// Stages List table/cards with Edit & Delete actions.

String _capFirst(String raw) {
  final clean = raw.trim().toLowerCase();
  if (clean.isEmpty) return '';
  return '${clean[0].toUpperCase()}${clean.substring(1)}';
}

/// Distinct product types (`Primary`, `Secondary`, ...).
List<String> stageProductTypeOptions(List<WebsiteProduct> products) {
  final seen = <String>{'Primary', 'Secondary'};
  for (final p in products) {
    final pt = _capFirst(p.productType);
    if (pt.isNotEmpty) seen.add(pt);
  }
  return seen.toList();
}

/// Cascading category options filtered by [selectedProducts] (`Primary`/`Secondary`).
List<String> stageCategoryOptions(
  List<ProductCategory> categories,
  List<WebsiteProduct> products,
  List<String> selectedProducts,
) {
  final prodSet = selectedProducts.map((v) => v.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
  final hasProd = prodSet.isNotEmpty;
  final out = <String>{};

  if (!hasProd) {
    for (final c in categories) {
      final name = c.name.trim();
      if (name.isNotEmpty) out.add(name);
    }
  }
  for (final p in products) {
    if (hasProd && !prodSet.contains(p.productType)) continue;
    final cat = p.category.trim();
    if (cat.isNotEmpty) out.add(cat);
  }
  final list = out.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return list;
}

/// Cascading subcategory options filtered by [selectedCategories] and [selectedProducts].
List<String> stageSubcategoryOptions(
  List<ProductCategory> categories,
  List<WebsiteProduct> products,
  List<String> selectedCategories,
  List<String> selectedProducts,
) {
  final catSet = selectedCategories.map((v) => v.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
  final prodSet = selectedProducts.map((v) => v.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
  final hasCat = catSet.isNotEmpty;
  final hasProd = prodSet.isNotEmpty;
  final out = <String>{};

  if (!hasProd) {
    for (final c in categories) {
      final catName = c.name.trim();
      if (hasCat && !catSet.contains(catName.toLowerCase())) continue;
      for (final sub in c.subcategories) {
        final sName = sub.name.trim();
        if (sName.isNotEmpty) out.add(sName);
      }
    }
  }
  for (final p in products) {
    if (hasProd && !prodSet.contains(p.productType)) continue;
    final catName = p.category.trim();
    if (hasCat && !catSet.contains(catName.toLowerCase())) continue;
    final sName = p.subCategory.trim();
    if (sName.isNotEmpty) out.add(sName);
  }
  final list = out.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return list;
}

/// Cascading product name options filtered by category, type, and subcategory.
List<String> stageProductNameOptions(
  List<WebsiteProduct> products,
  List<String> selectedCategories,
  List<String> selectedProducts,
  List<String> selectedSubcategories,
) {
  final catSet = selectedCategories.map((v) => v.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
  final prodSet = selectedProducts.map((v) => v.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
  final subSet = selectedSubcategories.map((v) => v.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet();
  final out = <String>{};

  for (final p in products) {
    final pName = p.name.trim();
    if (pName.isEmpty) continue;
    if (catSet.isNotEmpty && !catSet.contains(p.category.trim().toLowerCase())) continue;
    if (prodSet.isNotEmpty && !prodSet.contains(p.productType)) continue;
    if (subSet.isNotEmpty && !subSet.contains(p.subCategory.trim().toLowerCase())) continue;
    out.add(pName);
  }
  final list = out.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return list;
}

class WebsiteStagesScreen extends StatefulWidget {
  const WebsiteStagesScreen({super.key});

  @override
  State<WebsiteStagesScreen> createState() => _WebsiteStagesScreenState();
}

class _WebsiteStagesScreenState extends State<WebsiteStagesScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();

  List<ProductCategory> _categories = const [];
  List<WebsiteProduct> _products = const [];
  List<StageRecord> _stages = const [];

  List<String> _selProducts = const [];
  List<String> _selCategories = const [];
  List<String> _selSubcategories = const [];
  List<String> _selProductNames = const [];

  bool _loading = true;
  bool _creating = false;
  bool _tableMode = true;
  Object? _error;
  String _search = '';
  int _page = 1;
  int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _stages.isEmpty && _categories.isEmpty && _products.isEmpty;
      _error = null;
    });
    final repo = WebsiteRepository.of(context);
    try {
      final results = await Future.wait([
        repo.stages(),
        repo.productCategories().catchError((_) => const <ProductCategory>[]),
        repo.products().catchError((_) => const <WebsiteProduct>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _stages = results[0] as List<StageRecord>;
        _categories = results[1] as List<ProductCategory>;
        _products = results[2] as List<WebsiteProduct>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _resetCreate() {
    _formKey.currentState?.reset();
    _nameCtrl.clear();
    setState(() {
      _selProducts = const [];
      _selCategories = const [];
      _selSubcategories = const [];
      _selProductNames = const [];
    });
  }

  Future<void> _createStage() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _creating = true);
    try {
      await WebsiteRepository.of(context).createStage({
        'stageName': _nameCtrl.text.trim(),
        'productCategories': _selCategories,
        'products': _selProducts,
        'subcategories': _selSubcategories,
        'productNames': _selProductNames,
      });
      if (!mounted) return;
      showSnack(context, 'Stage created successfully');
      _resetCreate();
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, _stageError(e, 'Failed to create stage'));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _openEdit(StageRecord stage) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.panel.bgCard,
      builder: (_) => _EditStageSheet(
        stage: stage,
        categories: _categories,
        products: _products,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _deleteStage(StageRecord stage) async {
    final ok = await confirmAction(
      context,
      title: 'Delete Stage',
      message: 'Are you sure you want to delete "${stage.stageName}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await WebsiteRepository.of(context).deleteStage(stage.id);
      if (!mounted) return;
      showSnack(context, 'Stage deleted successfully');
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, _stageError(e, 'Failed to delete stage'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = WebsitePerms.of(context, WebsiteSub.stages);
    final prodTypeOpts = stageProductTypeOptions(_products);
    final catOpts = stageCategoryOptions(_categories, _products, _selProducts);
    final subOpts = stageSubcategoryOptions(_categories, _products, _selCategories, _selProducts);
    final prodNameOpts = stageProductNameOptions(_products, _selCategories, _selProducts, _selSubcategories);

    final filtered = _stages.where((s) => s.matches(_search)).toList();
    final total = filtered.length;
    final totalPages = total == 0 ? 1 : (total / _pageSize).ceil();
    final safePage = _page.clamp(1, totalPages);
    final paged = filtered.skip((safePage - 1) * _pageSize).take(_pageSize).toList();

    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.stages,
      title: 'Stage Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Stage Management')),
          flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _loading
            ? const LoadingView()
            : _error != null && _stages.isEmpty
                ? MessageView.error(_error!, onRetry: _load)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
                      children: [
                        // Text(
                        //   'Create and manage construction stages mapped to product categories, products, subcategories, and product names.',
                        //   style: AppFonts.panel(size: 12.5, color: c.textMuted),
                        // ),
                        const SizedBox(height: 12),
                        if (perms.canCreate) ...[
                          _buildCreateCard(c, prodTypeOpts, catOpts, subOpts, prodNameOpts),
                          const SizedBox(height: 14),
                        ],
                        _buildListCard(c, perms, paged, total, safePage, totalPages),
                      ],
                    ),
                  ),
      ),
    );
  }

  Widget _buildCreateCard(
    PanelColors c,
    List<String> prodTypeOpts,
    List<String> catOpts,
    List<String> subOpts,
    List<String> prodNameOpts,
  ) {
    return PanelCard(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.account_tree_outlined, size: 18, color: c.action),
                const SizedBox(width: 8),
                Text(
                  'Create Stage',
                  style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameCtrl,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter a stage name' : null,
              decoration: const InputDecoration(
                labelText: 'Stage Name *',
                hintText: 'e.g. Foundation, Framing, Finishing',
                prefixIcon: Icon(Icons.account_tree_outlined, size: 18),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Product',
              hint: 'Select products (Primary / Secondary)',
              icon: Icons.shopping_bag_outlined,
              options: prodTypeOpts,
              selected: _selProducts,
              tagColor: tagBlue,
              onChanged: (v) => setState(() => _selProducts = v),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Product Category',
              hint: 'Select product categories',
              icon: Icons.grid_view_outlined,
              options: catOpts,
              selected: _selCategories,
              tagColor: tagOrange,
              onChanged: (v) => setState(() => _selCategories = v),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Subcategory',
              hint: 'Select subcategories',
              icon: Icons.local_offer_outlined,
              options: subOpts,
              selected: _selSubcategories,
              tagColor: tagPurple,
              onChanged: (v) => setState(() => _selSubcategories = v),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Product Name',
              hint: 'Select product names',
              icon: Icons.inventory_2_outlined,
              options: prodNameOpts,
              selected: _selProductNames,
              tagColor: tagGreen,
              onChanged: (v) => setState(() => _selProductNames = v),
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _creating ? null : _resetCreate,
                  icon: const Icon(Icons.cleaning_services_outlined, size: 16),
                  label: const Text('Reset'),
                ),
                FilledButton.icon(
                  onPressed: _creating ? null : _createStage,
                  style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                  icon: _creating
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Create Stage'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListCard(
    PanelColors c,
    WebsitePerms perms,
    List<StageRecord> paged,
    int total,
    int safePage,
    int totalPages,
  ) {
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Stages List',
                    style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: tagOrange.withValues(alpha: c.isDark ? 0.18 : 0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: tagOrange.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      '$total',
                      style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: tagOrange),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: _tableMode ? 'Card view' : 'Table view',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _tableMode = !_tableMode),
                    icon: Icon(
                      _tableMode ? Icons.view_agenda_outlined : Icons.table_chart_outlined,
                      size: 19,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() {
              _search = v;
              _page = 1;
            }),
            decoration: InputDecoration(
              hintText: 'Search stages...',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
              suffixIcon: _search.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {
                          _search = '';
                          _page = 1;
                        });
                      },
                      icon: const Icon(Icons.close_rounded, size: 17),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          if (paged.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined, size: 38, color: c.textSubtle),
                  const SizedBox(height: 8),
                  Text(
                    'No stages created yet',
                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textMuted),
                  ),
                ],
              ),
            )
          else if (_tableMode)
            _buildTable(c, perms, paged)
          else
            Column(
              children: [
                for (final s in paged) _StageMobileCard(stage: s, perms: perms, onEdit: () => _openEdit(s), onDelete: () => _deleteStage(s)),
              ],
            ),
          if (total > 0) ...[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Text(
                  'Total $total stages',
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: safePage <= 1 ? null : () => setState(() => _page = safePage - 1),
                  icon: const Icon(Icons.chevron_left_rounded, size: 18),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: c.action, borderRadius: BorderRadius.circular(6)),
                  child: Text('$safePage', style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: Colors.white)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: safePage >= totalPages ? null : () => setState(() => _page = safePage + 1),
                  icon: const Icon(Icons.chevron_right_rounded, size: 18),
                ),
                PopupMenuButton<int>(
                  tooltip: 'Stages per page',
                  initialValue: _pageSize,
                  onSelected: (v) => setState(() {
                    _pageSize = v;
                    _page = 1;
                  }),
                  itemBuilder: (_) => [
                    for (final opt in const [10, 20, 50, 100]) PopupMenuItem(value: opt, child: Text('$opt / page')),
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

  Widget _buildTable(PanelColors c, WebsitePerms perms, List<StageRecord> rows) {
    final headStyle = AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textSecondary, letterSpacing: 0.3);
    const wStage = 160.0;
    const wCats = 175.0;
    const wProds = 155.0;
    const wSubs = 185.0;
    const wNames = 230.0;
    const wAct = 104.0;
    return Container(
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: c.bgMuted,
              child: Row(
                children: [
                  _head('STAGE NAME', wStage, headStyle),
                  _head('PRODUCT CATEGORY', wCats, headStyle),
                  _head('PRODUCT', wProds, headStyle),
                  _head('SUBCATEGORY', wSubs, headStyle),
                  _head('PRODUCT NAME', wNames, headStyle),
                  _head('ACTIONS', wAct, headStyle, center: true),
                ],
              ),
            ),
            for (final s in rows)
              Container(
                decoration: BoxDecoration(border: Border(top: BorderSide(color: c.borderSubtle))),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: wStage,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        child: Row(
                          children: [
                            Icon(Icons.account_tree_outlined, size: 15, color: c.action),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                s.stageName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: wCats,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: _TagGroup(s.productCategories, tagOrange),
                      ),
                    ),
                    SizedBox(
                      width: wProds,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: _TagGroup(s.products, tagBlue),
                      ),
                    ),
                    SizedBox(
                      width: wSubs,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: _TagGroup(s.subcategories, tagPurple),
                      ),
                    ),
                    SizedBox(
                      width: wNames,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: _TagGroup(s.productNames, tagGreen),
                      ),
                    ),
                    SizedBox(
                      width: wAct,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (perms.canUpdate)
                            IconButton(
                              tooltip: 'Edit Stage',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _openEdit(s),
                              icon: Icon(Icons.edit_outlined, size: 18, color: c.info),
                            ),
                          if (perms.canDelete)
                            IconButton(
                              tooltip: 'Delete Stage',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _deleteStage(s),
                              icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
                            ),
                        ],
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

  Widget _head(String label, double width, TextStyle style, {bool center = false}) => SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Text(label, textAlign: center ? TextAlign.center : TextAlign.start, style: style),
    ),
  );
}

class _StageMobileCard extends StatelessWidget {
  const _StageMobileCard({
    required this.stage,
    required this.perms,
    required this.onEdit,
    required this.onDelete,
  });
  final StageRecord stage;
  final WebsitePerms perms;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_tree_outlined, size: 16, color: c.action),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  stage.stageName,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              if (perms.canUpdate)
                IconButton(
                  tooltip: 'Edit Stage',
                  visualDensity: VisualDensity.compact,
                  onPressed: onEdit,
                  icon: Icon(Icons.edit_outlined, size: 18, color: c.info),
                ),
              if (perms.canDelete)
                IconButton(
                  tooltip: 'Delete Stage',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
                ),
            ],
          ),
          if (stage.productCategories.isNotEmpty) ...[
            const SizedBox(height: 6),
            _labeledGroup(c, 'Product Category', stage.productCategories, tagOrange),
          ],
          if (stage.products.isNotEmpty) ...[
            const SizedBox(height: 6),
            _labeledGroup(c, 'Product', stage.products, tagBlue),
          ],
          if (stage.subcategories.isNotEmpty) ...[
            const SizedBox(height: 6),
            _labeledGroup(c, 'Subcategory', stage.subcategories, tagPurple),
          ],
          if (stage.productNames.isNotEmpty) ...[
            const SizedBox(height: 6),
            _labeledGroup(c, 'Product Name', stage.productNames, tagGreen),
          ],
        ],
      ),
    );
  }

  Widget _labeledGroup(PanelColors c, String label, List<String> items, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
      const SizedBox(height: 3),
      _TagGroup(items, color),
    ],
  );
}

class _TagGroup extends StatelessWidget {
  const _TagGroup(this.items, this.color);
  final List<String> items;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (items.isEmpty) return Text('—', style: AppFonts.panel(size: 12, color: c.textMuted));
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final item in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Text(item, style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: color)),
          ),
      ],
    );
  }
}

class _MultiSelectField extends StatelessWidget {
  const _MultiSelectField({
    required this.label,
    required this.hint,
    required this.icon,
    required this.options,
    required this.selected,
    required this.tagColor,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final IconData icon;
  final List<String> options;
  final List<String> selected;
  final Color tagColor;
  final ValueChanged<List<String>> onChanged;

  Future<void> _pick(BuildContext context) async {
    final merged = <String>{...options, ...selected}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final result = await showDialog<List<String>>(
      context: context,
      builder: (_) => _MultiSelectDialog(title: label, options: merged, initial: selected),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
        const SizedBox(height: 5),
        InkWell(
          onTap: () => _pick(context),
          borderRadius: BorderRadius.circular(10),
          child: InputDecorator(
            decoration: InputDecoration(
              prefixIcon: Icon(icon, size: 18),
              suffixIcon: selected.isEmpty
                  ? const Icon(Icons.keyboard_arrow_down_rounded, size: 18)
                  : IconButton(
                      tooltip: 'Clear $label',
                      onPressed: () => onChanged(const []),
                      icon: const Icon(Icons.close_rounded, size: 16),
                    ),
              isDense: true,
            ),
            child: selected.isEmpty
                ? Text(hint, style: AppFonts.panel(size: 13, color: c.textMuted))
                : Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final s in selected)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: tagColor.withValues(alpha: c.isDark ? 0.18 : 0.1),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: tagColor.withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  s,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: tagColor),
                                ),
                              ),
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () => onChanged([for (final x in selected) if (x != s) x]),
                                child: Icon(Icons.close_rounded, size: 13, color: tagColor),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _MultiSelectDialog extends StatefulWidget {
  const _MultiSelectDialog({required this.title, required this.options, required this.initial});
  final String title;
  final List<String> options;
  final List<String> initial;

  @override
  State<_MultiSelectDialog> createState() => _MultiSelectDialogState();
}

class _MultiSelectDialogState extends State<_MultiSelectDialog> {
  late final Set<String> _picked = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.options
        : widget.options.where((o) => o.toLowerCase().contains(q)).toList();

    return AlertDialog(
      title: Text('Select ${widget.title}'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search options...',
                prefixIcon: Icon(Icons.search_rounded, size: 18),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text('No options found', style: AppFonts.panel(size: 13, color: c.textMuted)),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final opt = filtered[i];
                        final on = _picked.contains(opt);
                        return CheckboxListTile(
                          dense: true,
                          value: on,
                          title: Text(opt, style: AppFonts.panel(size: 13, color: c.textPrimary)),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _picked.add(opt);
                            } else {
                              _picked.remove(opt);
                            }
                          }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => setState(() => _picked.clear()), child: const Text('Clear')),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_picked.toList()),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _EditStageSheet extends StatefulWidget {
  const _EditStageSheet({
    required this.stage,
    required this.categories,
    required this.products,
  });
  final StageRecord stage;
  final List<ProductCategory> categories;
  final List<WebsiteProduct> products;

  @override
  State<_EditStageSheet> createState() => _EditStageSheetState();
}

class _EditStageSheetState extends State<_EditStageSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl = TextEditingController(text: widget.stage.stageName);
  late List<String> _cats = [...widget.stage.productCategories];
  late List<String> _prods = [...widget.stage.products];
  late List<String> _subs = [...widget.stage.subcategories];
  late List<String> _names = [...widget.stage.productNames];
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      await WebsiteRepository.of(context).updateStage(widget.stage.id, {
        'stageName': _nameCtrl.text.trim(),
        'productCategories': _cats,
        'products': _prods,
        'subcategories': _subs,
        'productNames': _names,
      });
      if (!mounted) return;
      showSnack(context, 'Stage updated successfully');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, _stageError(e, 'Failed to update stage'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final prodTypeOpts = stageProductTypeOptions(widget.products);
    final catOpts = stageCategoryOptions(widget.categories, widget.products, _prods);
    final subOpts = stageSubcategoryOptions(widget.categories, widget.products, _cats, _prods);
    final prodNameOpts = stageProductNameOptions(widget.products, _cats, _prods, _subs);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Edit Stage', style: AppFonts.panel(size: 16.5, weight: FontWeight.w700, color: c.textPrimary)),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameCtrl,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter a stage name' : null,
              decoration: const InputDecoration(labelText: 'Stage Name *', hintText: 'Stage name', isDense: true),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Product Category',
              hint: 'Select product categories',
              icon: Icons.grid_view_outlined,
              options: catOpts,
              selected: _cats,
              tagColor: tagOrange,
              onChanged: (v) => setState(() => _cats = v),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Product',
              hint: 'Select products',
              icon: Icons.shopping_bag_outlined,
              options: prodTypeOpts,
              selected: _prods,
              tagColor: tagBlue,
              onChanged: (v) => setState(() => _prods = v),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Subcategory',
              hint: 'Select subcategories',
              icon: Icons.local_offer_outlined,
              options: subOpts,
              selected: _subs,
              tagColor: tagPurple,
              onChanged: (v) => setState(() => _subs = v),
            ),
            const SizedBox(height: 12),
            _MultiSelectField(
              label: 'Product Name',
              hint: 'Select product names',
              icon: Icons.inventory_2_outlined,
              options: prodNameOpts,
              selected: _names,
              tagColor: tagGreen,
              onChanged: (v) => setState(() => _names = v),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Save Changes'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
