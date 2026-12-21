import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../reports/table_kit.dart';
import '../staff_nav.dart';
import '../vendors/module_kit.dart';
import '../widgets/chart_kit.dart' as kit;
import '../widgets/date_preset_filter.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'inventory_models.dart';
import 'inventory_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Inventory & Asset Intelligence — the live web's inventory dashboard (bundle
// k8), section for section: date filter (default Today), four KPIs, capital
// by category, fleet & operational health, deployment by location, top
// capital assets, the recorded assets catalogue (6 rows), the latest four
// movements and the two quick links. Data: GET /inventory and
// GET /inventory/movements/all, filtered by the web's date rules.
// ═══════════════════════════════════════════════════════════════════════════

/// Category colours, in order (D8).
const dashboardPalette = <Color>[
  Color(0xFFEA580C),
  Color(0xFF2563EB),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFF0284C7),
  Color(0xFF8B5CF6),
  Color(0xFFEC4899),
  Color(0xFF64748B),
];

/// One category of "Asset Capital Allocation by Category".
class CategoryShare {
  CategoryShare(this.name);
  final String name;
  int count = 0;
  num quantity = 0;
  num valuation = 0;
  final items = <StockItem>[];
  Color color = dashboardPalette.first;

  /// Share of the total valuation, rounded (0 when nothing is valued).
  int percentage = 0;
}

/// One location of "Deployment by Location / Plant".
class LocationShare {
  LocationShare(this.name);
  final String name;

  /// Units stationed: each item's quantity, or 1 when it has none.
  num count = 0;
  num valuation = 0;
  final items = <StockItem>[];
}

/// The dashboard figures for one date range — the web's useMemo chain.
class InventoryDashboardStats {
  InventoryDashboardStats({
    required List<StockItem> items,
    required List<StockMovement> movements,
    required DatePresetValue range,
  }) {
    this.items = items.where((i) => range.contains(i.createdAt ?? i.updatedAt)).toList();
    this.movements = movements.where((m) => range.contains(m.dateOrCreated)).toList();
    final p = this.items;
    totalUnits = p.fold<num>(0, (s, i) => s + i.quantity);
    totalValue = p.fold<num>(0, (s, i) => s + i.valuation);
    inUse = p.where((i) => i.rawStatus == 'In Use').length;
    available = p.where((i) => i.rawStatus == 'Available').length;
    maintenance = p
        .where(
          (i) => i.rawStatus == 'Under Maintenance' || i.condition == 'Needs Repair' || i.condition == 'Under Maintenance',
        )
        .length;
    lowStock = p.where((i) => i.rawStatus == 'Low Stock' || (i.reorderLevel > 0 && i.quantity <= i.reorderLevel)).length;

    final cats = <String, CategoryShare>{};
    final locs = <String, LocationShare>{};
    for (final i in p) {
      final catName = i.category.isEmpty ? 'General Supplies' : i.category;
      final c = cats.putIfAbsent(catName, () => CategoryShare(catName));
      c.count += 1;
      c.quantity += i.quantity;
      c.valuation += i.valuation;
      c.items.add(i);
      final locName = i.location.isEmpty ? 'Central Yard / Unassigned' : i.location;
      final l = locs.putIfAbsent(locName, () => LocationShare(locName));
      l.count += i.quantity != 0 ? i.quantity : 1;
      l.valuation += i.valuation;
      l.items.add(i);
    }
    categories = cats.values.toList()..sort((a, b) => b.valuation.compareTo(a.valuation));
    for (final (n, c) in categories.indexed) {
      c.color = dashboardPalette[n % dashboardPalette.length];
      c.percentage = totalValue > 0 ? (c.valuation / totalValue * 100).round() : 0;
    }
    locations = locs.values.toList()..sort((a, b) => b.valuation.compareTo(a.valuation));
    topAssets = ([...p]..sort((a, b) => b.valuation.compareTo(a.valuation))).take(5).toList();
  }

  /// Items created (else updated) in the range.
  late final List<StockItem> items;

  /// Movements dated (else created) in the range, newest first.
  late final List<StockMovement> movements;
  late final num totalUnits;
  late final num totalValue;
  late final int inUse;
  late final int available;
  late final int maintenance;
  late final int lowStock;
  late final List<CategoryShare> categories;
  late final List<LocationShare> locations;
  late final List<StockItem> topAssets;

  int get count => items.length;

  /// In use as a share of the items, rounded.
  int get utilization => count > 0 ? (inUse / count * 100).round() : 0;
  int get alerts => maintenance + lowStock;

  /// "Fleet & Operational Health" slices with a value.
  List<ChartSlice> get healthSlices => [
    ChartSlice('Available (Yard)', available, const Color(0xFF10B981)),
    ChartSlice('In Use (On Site)', inUse, const Color(0xFF2563EB)),
    ChartSlice('Under Maintenance', maintenance, const Color(0xFFEF4444)),
    ChartSlice('Low Stock Alert', lowStock, const Color(0xFFF59E0B)),
  ].where((s) => s.value > 0).toList();

  /// The catalogue for a category chip ('all' or a category name).
  List<StockItem> catalog(String category) =>
      category == 'all' ? items : items.where((i) => i.category == category).toList();
}

class InventoryDashboardScreen extends StatefulWidget {
  const InventoryDashboardScreen({super.key});

  @override
  State<InventoryDashboardScreen> createState() => _InventoryDashboardScreenState();
}

class _InventoryDashboardScreenState extends State<InventoryDashboardScreen> {
  late final InventoryRepository _repo = InventoryRepository.of(context);
  List<StockItem>? _items;
  List<StockMovement> _moves = const [];
  Object? _error;
  bool _loading = true;
  DatePresetValue _range = DatePresetValue.today;
  String _category = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait<Object>([
        _repo.items(),
        // Like the web, a movement log the user may not read just shows nothing.
        _repo.movements().catchError((_) => <StockMovement>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<StockItem>;
        _moves = results[1] as List<StockMovement>;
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

  void _openItems() => context.push('/staff/inventory');

  // The web links "View Complete Log History" and "Log Site Movement" to
  // /admin/erp/inventory/stock-reports, which the live site no longer routes;
  // the movement log now lives on the items page's Stocks tab.
  void _openStocks() => context.push('/staff/inventory/movements');

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.inventory,
      title: 'Inventory & Asset Intelligence',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context) ? null : AppBar(
          title: const LiveTitle(Text('Inventory & Asset Intelligence')),
          flexibleSpace: const AppBarSkyline(),
        ),
        body: _items == null
            ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
            : RefreshIndicator(onRefresh: _load, child: _content()),
      ),
    );
  }

  Widget _content() {
    final s = InventoryDashboardStats(items: _items!, movements: _moves, range: _range);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: DatePresetButton(
            value: _range,
            onChanged: (v) => setState(() {
              _range = v;
              _category = 'all';
            }),
          ),
        ),
        const SizedBox(height: 12),
        _kpis(s),
        const SizedBox(height: 12),
        _categorySection(s),
        _healthSection(s),
        _locationSection(s),
        _topAssetsSection(s),
        _catalogSection(s),
        _movementsSection(s),
        _quickLink(
          icon: Icons.add_rounded,
          color: const Color(0xFFEA580C),
          title: 'Record Purchased Asset',
          subtitle: 'Add new equipment, machinery, or stock items',
          onTap: _openItems,
        ),
        const SizedBox(height: 8),
        _quickLink(
          icon: Icons.swap_vert_rounded,
          color: const Color(0xFF163B8A),
          title: 'Log Site Movement',
          subtitle: 'Track material inward, outward, and site transfers',
          onTap: _openStocks,
        ),
      ],
    );
  }

  Widget _kpis(InventoryDashboardStats s) {
    final c = context.panel;
    return TwoColumnGrid(
      children: [
        CrmKpi(
          label: 'Total Asset Valuation',
          value: '₹${Fmt.number(s.totalValue)}',
          caption: 'Cumulative capital value across ${s.count} items',
          icon: Icons.account_balance_wallet_outlined,
          color: c.success,
          onTap: _openItems,
        ),
        CrmKpi(
          label: 'Tracked Equipment & Assets',
          value: '${s.count} (${jsString(s.totalUnits)} units)',
          caption: 'Distributed across ${s.categories.length} categories',
          icon: Icons.inventory_2_outlined,
          color: const Color(0xFFEA580C),
          onTap: _openItems,
        ),
        CrmKpi(
          label: 'Active Fleet & In-Service',
          value: '${s.inUse} (${s.available} in yard) · ${s.utilization}%',
          caption: '${s.utilization}% deployed across live sites',
          icon: Icons.construction_rounded,
          color: const Color(0xFF2563EB),
          onTap: _openItems,
        ),
        CrmKpi(
          label: 'Maintenance & Stock Alerts',
          value: '${s.alerts} · ${s.alerts > 0 ? 'Alert' : 'Nominal'}',
          caption: '${s.maintenance} maintenance • ${s.lowStock} low stock',
          icon: s.alerts > 0 ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
          color: s.alerts > 0 ? c.danger : c.success,
          onTap: _openItems,
        ),
      ],
    );
  }

  Widget _subtitle(String text) =>
      Text(text, style: AppFonts.panel(size: 12, color: context.panel.textMuted));

  Widget _categorySection(InventoryDashboardStats s) {
    return FormSection(
      title: 'Asset Capital Allocation by Category',
      icon: Icons.pie_chart_outline_rounded,
      trailing: Pill('${s.categories.length} Categories', color: const Color(0xFF163B8A), dense: true),
      spacing: 8,
      children: [
        // _subtitle('Capital valuation and unit volume across business categories'),
        if (s.categories.isEmpty) const InlineEmpty('No asset categories recorded yet.'),
        for (final e in s.categories)
          kit.ChartTip(
            title: e.name,
            rows: [
              kit.ChartTipRow('₹${Fmt.number(e.valuation)}', name: 'Valuation', color: e.color),
              kit.ChartTipRow('${e.percentage}%', name: 'of total'),
              kit.ChartTipRow('${e.count} items (${jsString(e.quantity)} units)'),
            ],
            child: BarRow(
              label: e.name,
              value: '₹${Fmt.number(e.valuation)} (${e.percentage}%)',
              caption: '${e.count} items (${jsString(e.quantity)} units)',
              fraction: (e.percentage != 0 ? e.percentage : (s.count > 0 ? (e.count / s.count * 100).round() : 0)) / 100,
              color: e.color,
            ),
          ),
      ],
    );
  }

  Widget _healthSection(InventoryDashboardStats s) {
    final slices = s.healthSlices;
    return FormSection(
      title: 'Fleet & Operational Health',
      icon: Icons.donut_large_rounded,
      trailing: Pill('${s.count} Assets', color: const Color(0xFFEA580C), dense: true),
      children: [
        _subtitle('Real-time status of all assets'),
        if (slices.isEmpty)
          const InlineEmpty('No status data available.')
        else
          _HealthDonut(slices: slices),
      ],
    );
  }

  Widget _locationSection(InventoryDashboardStats s) {
    final c = context.panel;
    return FormSection(
      title: 'Deployment by Location / Plant',
      icon: Icons.location_on_outlined,
      trailing: Pill('${s.locations.length} Locations', color: c.info, dense: true),
      spacing: 8,
      children: [
        _subtitle('Equipment and inventory stationed across plants and project sites'),
        if (s.locations.isEmpty) const InlineEmpty('No location assignments found.'),
        for (final e in s.locations.take(4))
          _tile(
            child: Row(
              children: [
                const Icon(Icons.storefront_outlined, size: 16, color: Color(0xFFEA580C)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      Text(
                        '${jsString(e.count)} units stationed • '
                        '${e.items.map((i) => i.name).take(2).join(', ')}${e.items.length > 2 ? '...' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 11, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Pill('₹${Fmt.number(e.valuation)}', color: c.success, dense: true),
              ],
            ),
          ),
      ],
    );
  }

  Widget _topAssetsSection(InventoryDashboardStats s) {
    final c = context.panel;
    return FormSection(
      title: 'Top Capital Assets & Machinery',
      icon: Icons.verified_outlined,
      trailing: TextButton(onPressed: _openItems, child: const Text('View All')),
      spacing: 8,
      children: [
        _subtitle('Highest valuation capital investments'),
        if (s.topAssets.isEmpty) const InlineEmpty('No assets recorded yet.'),
        for (final (n, i) in s.topAssets.indexed)
          _tile(
            onTap: () => context.push('/staff/inventory/${i.id}'),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: n == 0 ? const Color(0xFFFEF3C7) : c.bgMuted,
                  child: Text(
                    '#${n + 1}',
                    style: AppFonts.panel(
                      size: 11,
                      weight: FontWeight.w700,
                      color: n == 0 ? const Color(0xFFB45309) : c.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${i.category} ${i.brand.isNotEmpty ? '• ${i.brand}' : ''}'.trim(),
                            style: AppFonts.panel(size: 11, color: c.textMuted),
                          ),
                          _conditionTag(i.condition),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '₹${Fmt.number(i.valuation)}',
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: const Color(0xFF16A34A)),
                    ),
                    Text(
                      '${jsString(i.raw['quantity'])} ${jsString(i.raw['unit'])}',
                      style: AppFonts.panel(size: 10.5, color: c.textMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _catalogSection(InventoryDashboardStats s) {
    final c = context.panel;
    final rows = s.catalog(_category).take(6).toList();
    return FormSection(
      title: 'Recorded Equipment & Inventory Assets',
      icon: Icons.inbox_outlined,
      spacing: 8,
      children: [
        _subtitle('Live catalog of purchased machinery, tools, fleet components, and supplies'),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
              minimumSize: const Size.fromHeight(40),
            ),
            onPressed: _openItems,
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            label: Text('Manage All Assets (${s.count})'),
          ),
        ),
        ChipFilterBar(
          options: ['all', for (final e in s.categories) e.name],
          selected: _category,
          padding: EdgeInsets.zero,
          labelOf: (k) => k == 'all'
              ? 'All Assets (${s.count})'
              : '$k (${s.categories.firstWhere((e) => e.name == k).count})',
          onSelected: (k) => setState(() => _category = k),
        ),
        if (rows.isEmpty) const InlineEmpty('No assets recorded in this category.'),
        for (final i in rows) _catalogRow(c, i),
      ],
    );
  }

  /// One row of the web's catalogue table: Asset Tag, name (type, brand),
  /// Category, Stock Qty, Asset Value, Location, Condition and Status.
  Widget _catalogRow(PanelColors c, StockItem i) {
    final status = i.rawStatus.isEmpty ? 'Available' : i.rawStatus;
    return _tile(
      onTap: () => context.push('/staff/inventory/${i.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFFED7AA)),
                ),
                child: Text(
                  i.itemId.isEmpty ? 'INV' : i.itemId,
                  style: AppFonts.mono(size: 11.5, weight: FontWeight.w700, color: const Color(0xFFEA580C)),
                ),
              ),
              const Spacer(),
              Pill(status, color: assetStatusColor(status), dense: true),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            i.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 3),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Pill(i.itemType.isEmpty ? 'Asset' : i.itemType, color: const Color(0xFFEA580C), dense: true),
              if (i.brand.isNotEmpty) Text('• ${i.brand}', style: AppFonts.panel(size: 11, color: c.textMuted)),
              if (i.category.isNotEmpty) Pill(i.category, color: c.textSecondary, dense: true),
              _conditionTag(i.condition),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: MetaLine(Icons.place_outlined, i.location.isEmpty ? 'Central Yard' : i.location),
              ),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: Fmt.number(i.quantity),
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    TextSpan(text: ' ${i.unit}  ', style: AppFonts.panel(size: 11, color: c.textMuted)),
                    TextSpan(
                      text: '₹${Fmt.number(i.valuation)}',
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: const Color(0xFF16A34A)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _conditionTag(String condition) {
    final label = condition.isEmpty ? 'Good' : condition;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: conditionColor(label), borderRadius: BorderRadius.circular(8)),
      child: Text(label, style: AppFonts.panel(size: 9.5, weight: FontWeight.w600, color: Colors.white)),
    );
  }

  Widget _movementsSection(InventoryDashboardStats s) {
    final c = context.panel;
    final rows = s.movements.take(4).toList();
    return FormSection(
      title: 'Live Stock & Asset Movement Logs',
      icon: Icons.swap_vert_rounded,
      spacing: 8,
      children: [
        _subtitle('Purchases received, project site issues, returns, and maintenance dispatches'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: _openStocks,
            child: const Text('View Complete Log History'),
          ),
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              'No stock or asset movements recorded yet.',
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
          ),
        for (final m in rows)
          _tile(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.material,
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      Text(m.type, style: AppFonts.panel(size: 11, color: c.textMuted)),
                      if (m.allocatedTo.isNotEmpty)
                        Text('To: ${m.allocatedTo}', style: AppFonts.panel(size: 10.5, color: c.textSubtle)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Pill(
                  '${m.isInward ? '+' : '-'}${jsString(m.raw['quantity'])} ${m.unit.isEmpty ? 'Nos' : m.unit}',
                  color: m.isInward ? c.success : const Color(0xFFEA580C),
                  dense: true,
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _tile({required Widget child, VoidCallback? onTap}) {
    final c = context.panel;
    return Material(
      color: c.bgMuted.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderSubtle),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _quickLink({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.18 : 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                const SizedBox(height: 2),
                Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
          ),
          Icon(Icons.arrow_forward_rounded, size: 16, color: c.textSubtle),
        ],
      ),
    );
  }
}

/// "Fleet & Operational Health": the donut beside its legend (count and
/// share per status). Tapping or hovering a slice, or tapping a legend row,
/// lifts the slice and shows its count, name and share in the centre.
class _HealthDonut extends StatefulWidget {
  const _HealthDonut({required this.slices});
  final List<ChartSlice> slices;

  @override
  State<_HealthDonut> createState() => _HealthDonutState();
}

class _HealthDonutState extends State<_HealthDonut> {
  int? _selected;

  /// The selection when a legend row went down: the tap outside the donut
  /// clears it first, and a second tap on the chosen row should still clear.
  int? _downSelected;

  @override
  void didUpdateWidget(_HealthDonut old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= widget.slices.length) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final slices = widget.slices;
    final total = slices.fold<num>(0, (s, e) => s + e.value);
    return Row(
      children: [
        kit.InteractiveDonut(
          size: 132,
          thickness: 20,
          track: c.bgMuted,
          slices: [for (final s in slices) kit.ChartSlice(s.label, s.value, s.color)],
          selected: _selected,
          onSelected: (i) => setState(() => _selected = i),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, s) in slices.indexed)
                Listener(
                  onPointerDown: (_) => _downSelected = _selected,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selected = _downSelected == i ? null : i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                      decoration: BoxDecoration(
                        color: _selected == i ? c.bgMuted : null,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              s.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                            ),
                          ),
                          Text(
                            total > 0 ? '${s.value} · ${(s.value / total * 100).round()}%' : '${s.value}',
                            style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
