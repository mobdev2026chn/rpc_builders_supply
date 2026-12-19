import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../reports/table_kit.dart';
import '../staff_nav.dart';
import '../vendors/module_kit.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'inventory_models.dart';
import 'inventory_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Inventory Management — the live web's items page (bundle v2e): an
// "Inventory" tab (KPIs, search + filters, items 10 a page, export, create)
// and a "Stocks" tab, the stock movement log (g2e). Both tabs show for every
// user who can open the page, like the web.
// ═══════════════════════════════════════════════════════════════════════════

/// A quantity the way the web prints one (`toLocaleString('en-IN')`).
String fmtQty(num v) => Fmt.number(v);

/// "Track real-time inventory levels…" — the web page header's description.
const _pageDescription =
    'Track real-time inventory levels, inward receipts, outward dispatches, stock points, and catalog reorder thresholds.';

String _today() => DateFormat('yyyy-MM-dd').format(DateTime.now());

Future<T> _safe<T>(Future<T> f, T fallback) async {
  try {
    return await f;
  } catch (_) {
    return fallback;
  }
}

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key, this.initialTab = 0});

  /// 0 = Inventory, 1 = Stocks (`/staff/inventory?tab=stocks`).
  final int initialTab;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this, initialIndex: widget.initialTab.clamp(0, 1))
    ..addListener(() {
      if (mounted) setState(() {});
    });
  final _itemsKey = GlobalKey<_ItemsTabState>();
  final _movesKey = GlobalKey<_MovementsTabState>();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  bool get _onStocks => _tabs.index == 1;

  Future<void> _create() async {
    if (_onStocks) {
      final saved = await context.push<bool>('/staff/inventory/movements/new');
      if (saved == true) {
        _movesKey.currentState?.reload();
        _itemsKey.currentState?.reload();
      }
    } else {
      final saved = await context.push<bool>('/staff/inventory/new');
      if (saved == true) _itemsKey.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = InventoryAccess(staffPermissions(context));
    final c = context.panel;
    // Inventory tab: "Create Inventory" needs the create rule; the Stocks
    // tab's "Record Stock Movement" has no permission check on the web.
    final canFab = _onStocks || access.canCreate;
    return RequireAccess(
      module: ModuleKeys.inventory,
      title: 'Inventory Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Inventory Management')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            ExportMenuButton(
              onExport: (kind) =>
                  _onStocks ? _movesKey.currentState?.export(kind) : _itemsKey.currentState?.export(kind),
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            labelColor: c.action,
            indicatorColor: c.action,
            unselectedLabelColor: c.textMuted,
            tabs: const [
              Tab(icon: Icon(Icons.inbox_outlined, size: 18), iconMargin: EdgeInsets.zero, text: 'Inventory'),
              Tab(icon: Icon(Icons.swap_vert_rounded, size: 18), iconMargin: EdgeInsets.zero, text: 'Stocks'),
            ],
          ),
        ),
        floatingActionButton: canFab
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: _create,
                icon: const Icon(Icons.add_rounded),
                label: Text(_onStocks ? 'Record Stock Movement' : 'Create Inventory'),
              )
            : null,
        body: TabBarView(
          controller: _tabs,
          children: [
            _ItemsTab(key: _itemsKey, access: access, onMovement: () => _movesKey.currentState?.reload()),
            _MovementsTab(key: _movesKey, access: access),
          ],
        ),
      ),
    );
  }
}

// ─── Inventory tab ───────────────────────────────────────────────────────────

class _ItemsTab extends StatefulWidget {
  const _ItemsTab({super.key, required this.access, this.onMovement});
  final InventoryAccess access;
  final VoidCallback? onMovement;

  @override
  State<_ItemsTab> createState() => _ItemsTabState();
}

class _ItemsTabState extends State<_ItemsTab> with AutomaticKeepAliveClientMixin {
  late final InventoryRepository _repo = InventoryRepository.of(context);
  List<StockItem>? _items;
  InventoryStats? _serverStats;
  List<String> _categories = const [];
  List<String> _stockPoints = const [];
  Object? _error;
  bool _loading = true;

  InventoryItemFilter _filter = const InventoryItemFilter();

  /// Bumped by "Clear" so the search box starts empty again.
  int _searchGen = 0;
  int _page = 1;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait<Object?>([
        _repo.items(),
        _safe(_repo.categories(), const <InventoryCategory>[]),
        _safe(_repo.stockPoints(), const <String>[]),
        if (widget.access.canReadStats) _repo.stats().then<InventoryStats?>((v) => v, onError: (_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<StockItem>;
        _categories = [
          for (final c in results[1] as List<InventoryCategory>)
            if (c.name.isNotEmpty) c.name,
        ];
        _stockPoints = results[2] as List<String>;
        _serverStats = results.length > 3 ? results[3] as InventoryStats? : null;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<StockItem> get _rows => _filter.apply(_items ?? const []);

  void _setFilter(InventoryItemFilter f) => setState(() {
    _filter = f;
    _page = 1;
  });

  /// The web's Export: every listed (filtered) item, 18 columns.
  Future<void> export(String kind) async {
    final rows = _rows;
    if (rows.isEmpty) {
      showSnack(context, 'No inventory records to export');
      return;
    }
    final file = 'RPC_Inventory_${_today()}';
    final data = [for (final i in rows) inventoryExportRow(i)];
    try {
      final saved = kind == 'csv'
          ? await saveCsvExport('$file.csv', inventoryExportHeaders, data)
          : await saveXlsxExport('$file.xlsx', inventoryExportHeaders, data);
      if (saved && mounted) {
        showSnack(context, kind == 'csv' ? 'Inventory exported as CSV' : 'Inventory exported as Excel');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _openFilters() async {
    var draft = _filter;
    await showPanelSheet<void>(
      context,
      title: 'Filter items',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void update(InventoryItemFilter f) {
            draft = f;
            setSheet(() {});
            _setFilter(f);
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PickerField(
                label: 'Category',
                value: draft.category ?? 'All Categories',
                icon: Icons.category_outlined,
                onTap: () async {
                  final r = await pickOne<String>(
                    ctx,
                    title: 'Category',
                    options: _categories,
                    label: (s) => s,
                    selected: draft.category,
                    clearLabel: 'All Categories',
                  );
                  if (r == null) return;
                  update(
                    InventoryItemFilter(
                      search: draft.search,
                      type: draft.type,
                      category: r.value,
                      stockPoint: draft.stockPoint,
                      status: draft.status,
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              PickerField(
                label: 'Stock Point',
                value: draft.stockPoint ?? 'All Stock Points',
                icon: Icons.warehouse_outlined,
                onTap: () async {
                  final r = await pickOne<String>(
                    ctx,
                    title: 'Stock Point',
                    options: _stockPoints,
                    label: (s) => s,
                    selected: draft.stockPoint,
                    clearLabel: 'All Stock Points',
                  );
                  if (r == null) return;
                  update(
                    InventoryItemFilter(
                      search: draft.search,
                      type: draft.type,
                      category: draft.category,
                      stockPoint: r.value,
                      status: draft.status,
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              Text(
                'Status',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: ctx.panel.textSecondary),
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'all', label: Text('All Statuses')),
                  ButtonSegment(value: 'Active', label: Text('Active')),
                  ButtonSegment(value: 'Inactive', label: Text('Inactive')),
                ],
                selected: {draft.status ?? 'all'},
                onSelectionChanged: (s) => update(
                  InventoryItemFilter(
                    search: draft.search,
                    type: draft.type,
                    category: draft.category,
                    stockPoint: draft.stockPoint,
                    status: s.first == 'all' ? null : s.first,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => update(InventoryItemFilter(search: draft.search, type: draft.type)),
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Show items')),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _open(StockItem i) async {
    final changed = await context.push<bool>('/staff/inventory/${i.id}');
    if (changed == true) reload();
  }

  Future<void> _action(String action, StockItem i) async {
    switch (action) {
      case 'view':
        await _open(i);
      case 'edit':
        final saved = await context.push<bool>('/staff/inventory/${i.id}/edit');
        if (saved == true) reload();
      case 'delete':
        if (await deleteItemFlow(context, i)) {
          reload();
          widget.onMovement?.call();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = _items;
    if (items == null) {
      return _loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: reload);
    }
    final c = context.panel;
    final access = widget.access;
    final rows = _rows;
    // GET /inventory/stats covers every item; without the dashboard right the
    // call fails and the web counts the listed (filtered) items instead.
    final stats = access.canReadStats ? (_serverStats ?? InventoryStats.of(items)) : InventoryStats.of(rows);
    final pages = PagerBar.pagesFor(rows.length, _pageSize);
    final page = _page.clamp(1, pages);
    final shown = rows.skip((page - 1) * _pageSize).take(_pageSize).toList();

    return RefreshIndicator(
      onRefresh: reload,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            sliver: SliverList.list(
              children: [
                Text(_pageDescription, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                const SizedBox(height: 10),
                TwoColumnGrid(
                  children: [
                    CrmKpi(
                      label: 'Total Items',
                      value: '${stats.totalItems}',
                      caption: 'Catalog Items',
                      icon: Icons.inventory_2_outlined,
                      color: const Color(0xFFEA580C),
                    ),
                    CrmKpi(
                      label: 'Inward Items',
                      value: '${stats.inwardItems}',
                      caption: 'Receipts',
                      icon: Icons.south_west_rounded,
                      color: const Color(0xFF2563EB),
                    ),
                    CrmKpi(
                      label: 'Outward Items',
                      value: '${stats.outwardItems}',
                      caption: 'Dispatches',
                      icon: Icons.north_east_rounded,
                      color: const Color(0xFF16A34A),
                    ),
                    CrmKpi(
                      label: 'Low Stock / Reorder',
                      value: '${stats.attention}',
                      caption: 'Attention Needed',
                      icon: Icons.warning_amber_rounded,
                      color: const Color(0xFFDC2626),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: PanelSearchField(
                        key: ValueKey('inv-search-$_searchGen'),
                        hint: 'Search SKU, name, category, warehouse, brand...',
                        onChanged: (v) => _setFilter(_filter.copyWith(search: v)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Badge(
                      isLabelVisible: _filter.sheetCount > 0,
                      label: Text('${_filter.sheetCount}'),
                      child: IconButton.filledTonal(
                        tooltip: 'Filters',
                        onPressed: _openFilters,
                        icon: const Icon(Icons.tune_rounded),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: ChipFilterBar(
                    options: const ['all', 'Inward', 'Outward'],
                    selected: _filter.type ?? 'all',
                    labelOf: (s) => s == 'all' ? 'All Types' : s,
                    onSelected: (s) => _setFilter(
                      InventoryItemFilter(
                        search: _filter.search,
                        category: _filter.category,
                        type: s == 'all' ? null : s,
                        stockPoint: _filter.stockPoint,
                        status: _filter.status,
                      ),
                    ),
                  ),
                ),
                if (_filter.isActive)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _filter = const InventoryItemFilter();
                        _searchGen++;
                        _page = 1;
                      }),
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      label: const Text('Clear'),
                    ),
                  ),
              ],
            ),
          ),
          if (shown.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: InlineEmpty('No data', icon: Icons.inventory_2_outlined),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
              sliver: SliverList.separated(
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => StockItemCard(
                  item: shown[i],
                  onTap: () => _open(shown[i]),
                  actions: [
                    const PopupMenuItem(value: 'view', child: Text('View Details')),
                    if (access.canUpdate) const PopupMenuItem(value: 'edit', child: Text('Edit Item')),
                    if (access.canDelete)
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete Item', style: TextStyle(color: c.danger)),
                      ),
                  ],
                  onAction: (a) => _action(a, shown[i]),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 96),
              sliver: SliverToBoxAdapter(
                child: PagerBar(
                  page: page,
                  pageSize: _pageSize,
                  total: rows.length,
                  noun: ' inventory items',
                  onPage: (p) => setState(() => _page = p),
                  onPageSize: (s) => setState(() {
                    _pageSize = s;
                    _page = 1;
                  }),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The Inventory export's columns (the web's `de`).
const inventoryExportHeaders = [
  'Item Code / SKU',
  'Item Name',
  'Inventory Type',
  'Category',
  'Subcategory',
  'Description',
  'Brand',
  'Specification',
  'Unit',
  'Stock Point',
  'Opening Stock',
  'Current Stock',
  'Min Stock Level',
  'Reorder Level',
  'Max Stock Level',
  'GST / Tax',
  'Remarks',
  'Status',
];

/// One item as an export row, each value as the web's exportValue gives it.
List<Object?> inventoryExportRow(StockItem i) {
  final r = i.raw;
  Object or(Object? v, Object fallback) => v == null || v == '' || v == 0 ? fallback : v;
  final gstLabel = r['gstLabel'];
  return [
    i.sku,
    or(r['name'], ''),
    or(r['inventoryType'], 'Inward'),
    or(r['category'], ''),
    or(r['subcategory'], ''),
    or(r['description'], ''),
    or(r['brand'], ''),
    or(r['specification'], ''),
    or(r['unit'], 'Nos'),
    or(r['stockPoint'], or(r['location'], '')),
    r['openingStock'] ?? or(r['quantity'], 0),
    or(r['quantity'], 0),
    or(r['minStockLevel'], 0),
    or(r['reorderLevel'], 0),
    or(r['maxStockLevel'], 0),
    gstLabel != null && gstLabel != '' ? gstLabel : '${jsString(or(r['gstRate'], 0))}%',
    or(r['remarks'], or(r['notes'], '')),
    or(r['status'], 'Active'),
  ];
}

Future<bool> deleteItemFlow(BuildContext context, StockItem i) async {
  final ok = await confirmAction(
    context,
    title: 'Delete Inventory Item',
    message:
        'Are you sure you want to permanently delete "${i.name}" [SKU: ${i.sku.isEmpty ? 'Item' : i.sku}]? '
        'This action cannot be undone.',
    confirmLabel: 'Delete Item',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return runAction(
    context,
    () => InventoryRepository.of(context).deleteItem(i.id),
    success: 'Inventory item "${i.name}" has been deleted.',
  );
}

/// One row of the web's inventory table: Item & SKU (image, company tag),
/// Type, Category, Brand, Stock Point, Opening Stock, Current Balance (with
/// the Low / Reorder tag), Status and the actions menu.
class StockItemCard extends StatelessWidget {
  const StockItemCard({super.key, required this.item, this.onTap, this.actions = const [], this.onAction});
  final StockItem item;
  final VoidCallback? onTap;
  final List<PopupMenuEntry<String>> actions;
  final ValueChanged<String>? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final i = item;
    const orange = Color(0xFFEA580C);
    final inward = i.inventoryType == 'Inward';
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: orange.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: orange.withValues(alpha: 0.22)),
                ),
                child: i.image.isNotEmpty
                    ? AppNetworkImage(i.image)
                    : const Icon(Icons.inventory_2_outlined, color: orange, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      i.sku.isEmpty ? 'SKU' : i.sku,
                      style: AppFonts.mono(size: 11.5, weight: FontWeight.w600, color: orange),
                    ),
                    if (i.companyName.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Pill('🏢 ${i.companyName}', color: const Color(0xFF0891B2), dense: true),
                    ],
                  ],
                ),
              ),
              if (actions.isNotEmpty)
                PopupMenuButton<String>(onSelected: onAction, itemBuilder: (_) => actions)
              else
                const SizedBox(width: 10),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(
                      inward ? 'Inward' : 'Outward',
                      color: inward ? const Color(0xFF2563EB) : const Color(0xFF7C3AED),
                      dense: true,
                    ),
                    Pill(i.isActive ? 'Active' : 'Inactive', color: i.isActive ? c.success : c.textMuted, dense: true),
                  ],
                ),
                const SizedBox(height: 6),
                MetaLine(
                  Icons.category_outlined,
                  [i.category.isEmpty ? 'General' : i.category, if (i.subcategory.isNotEmpty) i.subcategory].join(' • '),
                ),
                MetaLine(Icons.verified_outlined, i.brand.isEmpty ? '-' : i.brand),
                MetaLine(Icons.place_outlined, i.stockPoint),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _Figure(
                        label: 'Opening Stock',
                        value: fmtQty(i.openingDisplay),
                        unit: i.unit,
                        color: c.textSecondary,
                      ),
                    ),
                    Expanded(
                      child: _Figure(
                        label: 'Current Balance',
                        value: fmtQty(i.balance),
                        unit: i.unit,
                        color: i.balanceColor,
                        strong: true,
                        tag: i.stockLevel,
                      ),
                    ),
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

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
    this.strong = false,
    this.tag = '',
  });
  final String label;
  final String value;
  final String unit;
  final Color color;
  final bool strong;
  final String tag;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: AppFonts.panel(size: 14, weight: strong ? FontWeight.w800 : FontWeight.w600, color: color),
                  ),
                  TextSpan(text: ' $unit', style: AppFonts.panel(size: 11, color: c.textMuted)),
                ],
              ),
            ),
            if (tag.isNotEmpty) Pill(tag, color: tag == 'Low' ? c.danger : c.warning, dense: true),
          ],
        ),
      ],
    );
  }
}

// ─── Stocks tab (the movement log, g2e) ──────────────────────────────────────

class _MovementsTab extends StatefulWidget {
  const _MovementsTab({super.key, required this.access});
  final InventoryAccess access;

  @override
  State<_MovementsTab> createState() => _MovementsTabState();
}

class _MovementsTabState extends State<_MovementsTab> with AutomaticKeepAliveClientMixin {
  late final InventoryRepository _repo = InventoryRepository.of(context);
  List<StockMovement>? _all;
  Object? _error;
  bool _loading = true;
  String _type = 'all';
  int _page = 1;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() => _loading = true);
    try {
      // Newest first, as GET /inventory/movements/all sorts them (date, then createdAt).
      final rows = await _repo.movements();
      if (!mounted) return;
      setState(() {
        _all = rows;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_all == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The movement type filter (the web passes it to the server as `movementType`).
  List<StockMovement> get _rows => _type == 'all' ? (_all ?? const []) : _all!.where((m) => m.type == _type).toList();

  Future<void> export(String kind) async {
    final rows = _rows;
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    final file = 'RPC_Stock_Movement_History_${_today()}';
    final data = [for (final m in rows) movementExportRow(m)];
    try {
      final saved = kind == 'csv'
          ? await saveCsvExport('$file.csv', movementExportHeaders, data)
          : await saveXlsxExport('$file.xlsx', movementExportHeaders, data);
      if (saved && mounted) {
        showSnack(context, kind == 'csv' ? 'Stock movements exported as CSV' : 'Stock movements exported as Excel');
      }
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_all == null) {
      return _loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: reload);
    }
    final c = context.panel;
    final rows = _rows;
    final stats = MovementStats.of(rows);
    final pages = PagerBar.pagesFor(rows.length, _pageSize);
    final page = _page.clamp(1, pages);
    final shown = rows.skip((page - 1) * _pageSize).take(_pageSize).toList();

    return RefreshIndicator(
      onRefresh: reload,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            sliver: SliverList.list(
              children: [
                Text(_pageDescription, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                const SizedBox(height: 10),
                TwoColumnGrid(
                  children: [
                    CrmKpi(
                      label: 'Total Movement Logs',
                      value: '${stats.total}',
                      caption: 'Records',
                      icon: Icons.swap_vert_rounded,
                      color: const Color(0xFFEA580C),
                    ),
                    CrmKpi(
                      label: 'Inward & Returns',
                      value: '${stats.inward}',
                      caption: 'Received',
                      icon: Icons.south_west_rounded,
                      color: const Color(0xFF16A34A),
                    ),
                    CrmKpi(
                      label: 'Site Issues & Dispatches',
                      value: '${stats.dispatches}',
                      caption: 'Issued',
                      icon: Icons.north_east_rounded,
                      color: const Color(0xFF2563EB),
                    ),
                    CrmKpi(
                      label: 'Maintenance & Disposals',
                      value: '${stats.maintenance}',
                      caption: 'Outflow',
                      icon: Icons.build_outlined,
                      color: const Color(0xFFDC2626),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: ChipFilterBar(
              options: const ['all', ...movementTypes],
              selected: _type,
              labelOf: (s) => s == 'all' ? 'All Movement Types' : s,
              onSelected: (s) => setState(() {
                _type = s;
                _page = 1;
              }),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            sliver: SliverToBoxAdapter(
              child: Text('Showing ${rows.length} movements', style: AppFonts.panel(size: 12, color: c.textMuted)),
            ),
          ),
          if (shown.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: MessageView(
                icon: Icons.swap_vert_rounded,
                title: 'No stock or asset movement records found',
                message: 'Click "Log Stock Movement" to record an activity.',
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
              sliver: SliverList.separated(
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => MovementCard(
                  movement: shown[i],
                  onTap: () => showMovementDetails(context, shown[i]),
                  onDelete: widget.access.canDeleteMovement
                      ? () async {
                          if (await deleteMovementFlow(context, shown[i])) reload();
                        }
                      : null,
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 96),
              sliver: SliverToBoxAdapter(
                child: PagerBar(
                  page: page,
                  pageSize: _pageSize,
                  total: rows.length,
                  onPage: (p) => setState(() => _page = p),
                  onPageSize: (s) => setState(() {
                    _pageSize = s;
                    _page = 1;
                  }),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The movement export's columns (the web's `A`).
const movementExportHeaders = [
  'Date',
  'Material',
  'Asset ID',
  'Movement Type',
  'Quantity',
  'Unit',
  'Reference',
  'Allocated To',
  'Location',
  'Notes',
];

List<Object?> movementExportRow(StockMovement m) {
  final r = m.raw;
  Object or(Object? v, Object fallback) => v == null || v == '' || v == 0 ? fallback : v;
  return [
    m.date == null ? '' : Fmt.date(m.date),
    or(r['material'], ''),
    or(r['itemId'], ''),
    or(r['movementType'], ''),
    or(r['quantity'], 0),
    or(r['unit'], ''),
    or(r['reference'], ''),
    or(r['allocatedTo'], ''),
    or(r['location'], ''),
    or(r['notes'], ''),
  ];
}

Future<bool> deleteMovementFlow(BuildContext context, StockMovement m) async {
  final ok = await confirmAction(
    context,
    title: 'Delete Movement Log',
    message:
        'Are you sure you want to delete the movement entry for "${m.material}" '
        '(${m.reference.isNotEmpty ? m.reference : m.type})?',
    confirmLabel: 'Delete Record',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return runAction(
    context,
    () => InventoryRepository.of(context).deleteMovement(m.id),
    success: 'Movement log for "${m.material}" deleted.',
  );
}

/// The web's "Stock & Asset Movement Log Details" modal.
void showMovementDetails(BuildContext context, StockMovement m) {
  showPanelSheet<void>(
    context,
    title: 'Stock & Asset Movement Log Details',
    builder: (ctx) {
      final c = ctx.panel;
      String dash(String v) => v.isEmpty ? '—' : v;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow('Material / Asset', m.material),
          InfoRow('Asset Tag', dash(m.itemId)),
          _TagRow('Movement Type', Pill(m.type, color: m.color, dense: true)),
          _TagRow(
            'Quantity Moved',
            Pill('${m.sign}${jsString(m.raw['quantity'])} ${m.unit}'.trim(), color: m.qtyColor, dense: true),
          ),
          InfoRow('Transaction Date', m.date == null ? '—' : Fmt.date(m.date)),
          InfoRow('Reference Document', dash(m.reference)),
          InfoRow('Allocated To', dash(m.allocatedTo)),
          InfoRow('Site / Location', dash(m.location)),
          InfoRow('Purpose / Notes', m.notes.isEmpty ? 'No remarks provided.' : m.notes),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.action),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close Details'),
          ),
        ],
      );
    },
  );
}

/// A label / tag line laid out like [InfoRow].
class _TagRow extends StatelessWidget {
  const _TagRow(this.label, this.tag);
  final String label;
  final Widget tag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 112,
            child: Text(label, style: AppFonts.panel(size: 12.5, color: context.panel.textMuted)),
          ),
          Flexible(child: tag),
        ],
      ),
    );
  }
}

/// One row of the web's movement table: Date, Material / Asset (asset tag),
/// Movement Type, Quantity Moved, Doc Ref / PO and Allocated To / Location.
class MovementCard extends StatelessWidget {
  const MovementCard({super.key, required this.movement, this.onTap, this.onDelete});
  final StockMovement movement;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final m = movement;
    const orange = Color(0xFFEA580C);
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: orange.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: orange.withValues(alpha: 0.22)),
            ),
            child: const Icon(Icons.build_outlined, color: orange, size: 15),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.material,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          if (m.itemId.isNotEmpty)
                            Text(m.itemId, style: AppFonts.mono(size: 11, color: c.textMuted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${m.sign}${fmtQty(m.quantity)} ',
                      style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: m.qtyColor),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        m.unit.isEmpty ? 'Nos' : m.unit,
                        style: AppFonts.panel(size: 11, color: c.textMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (m.type.isNotEmpty) Pill(m.type, color: m.color, dense: true),
                    Text(
                      m.date == null ? '—' : Fmt.date(m.date),
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                MetaLine(Icons.description_outlined, m.reference.isEmpty ? '—' : m.reference),
                if (m.allocatedTo.isNotEmpty) MetaLine(Icons.person_outline_rounded, m.allocatedTo),
                if (m.location.isNotEmpty) MetaLine(Icons.place_outlined, m.location),
                if (m.allocatedTo.isEmpty && m.location.isEmpty) MetaLine(Icons.person_outline_rounded, '—'),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (a) => a == 'delete' ? onDelete?.call() : onTap?.call(),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'view', child: Text('View Details')),
              if (onDelete != null)
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete Log', style: TextStyle(color: c.danger)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
