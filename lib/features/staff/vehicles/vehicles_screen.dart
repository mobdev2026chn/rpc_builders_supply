import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'vehicle_models.dart';
import 'vehicle_repository.dart';
import 'vehicle_widgets.dart';

/// /staff/vehicles?tab=directory|expenses|reminders (web: erp/vehicle-management/
/// vehicles/:tab — Vehicle Directory, Expense Tracker, Reminders & Alerts).
class VehiclesScreen extends StatefulWidget {
  const VehiclesScreen({super.key, this.initialTab});
  final String? initialTab;

  @override
  State<VehiclesScreen> createState() => _VehiclesScreenState();
}

class _VehiclesScreenState extends State<VehiclesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    final index = switch (widget.initialTab) {
      'expenses' => 1,
      'reminders' => 2,
      _ => 0,
    };
    _tabs = TabController(length: 3, vsync: this, initialIndex: index);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    // The web route only checks the module (no submodule).
    return RequireAccess(
      module: ModuleKeys.vehicles,
      title: 'Vehicle Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Vehicle Management')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(
              tooltip: 'Vehicle Management dashboard',
              onPressed: () => context.push('/staff/vehicles/dashboard'),
              icon: const Icon(Icons.dashboard_outlined),
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [
              Tab(text: 'Vehicle Directory'),
              Tab(text: 'Expense Tracker'),
              Tab(text: 'Reminders & Alerts'),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Unified fleet directory, expense tracking, and automated compliance & service alerts.',
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: const [VehicleDirectoryTab(), VehicleExpensesTab(), VehicleRemindersTab()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chip that opens a menu of options (the web's filter selects).
class _MenuChip<T> extends StatelessWidget {
  const _MenuChip({
    required this.label,
    required this.value,
    required this.options,
    required this.onSelected,
    this.icon,
  });

  /// Shown when [value] is null ("All Statuses").
  final String label;
  final T? value;
  final List<(T?, String)> options;
  final ValueChanged<T?> onSelected;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final current = options.where((o) => o.$1 == value).firstOrNull?.$2 ?? label;
    final on = value != null;
    return PopupMenuButton<int>(
      tooltip: label,
      onSelected: (i) => onSelected(options[i].$1),
      itemBuilder: (_) => [
        for (var i = 0; i < options.length; i++)
          CheckedPopupMenuItem(value: i, checked: options[i].$1 == value, child: Text(options[i].$2)),
      ],
      child: Chip(
        avatar: icon == null ? null : Icon(icon, size: 16, color: on ? c.action : c.textMuted),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              current,
              style: AppFonts.panel(
                size: 12.5,
                weight: on ? FontWeight.w700 : FontWeight.w500,
                color: on ? c.action : c.textSecondary,
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, size: 18, color: c.textMuted),
          ],
        ),
        backgroundColor: on ? c.actionSoft : null,
        side: BorderSide(color: on ? c.actionBorder : c.border),
      ),
    );
  }
}

Widget _chipRow(List<Widget> chips) => SizedBox(
  height: 48,
  child: ListView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    children: [
      for (final w in chips) Padding(padding: const EdgeInsets.only(right: 6), child: w),
    ],
  ),
);

/// The list body shared by the tabs: loading / error, then [builder].
Widget _loaded<T>(T? data, Object? error, Future<void> Function() retry, Widget Function(T data) builder) {
  if (data == null) return error != null ? MessageView.error(error, onRetry: retry) : const LoadingView();
  return builder(data);
}

// ═══════════════════════════════════════════════════════════════════════════
// Vehicle Directory (web R4e)
// ═══════════════════════════════════════════════════════════════════════════

class VehicleDirectoryTab extends StatefulWidget {
  const VehicleDirectoryTab({super.key});

  @override
  State<VehicleDirectoryTab> createState() => _VehicleDirectoryTabState();
}

class _VehicleDirectoryTabState extends State<VehicleDirectoryTab> with AutomaticKeepAliveClientMixin {
  List<Vehicle>? _items;
  Object? _error;
  bool _loading = false;
  String _search = '';
  String? _type;
  String? _status;
  String? _compliance;
  bool _cards = false;
  int _page = 0;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final list = await VehiclesRepository.of(
        context,
      ).vehicles(search: _search, vehicleType: _type, status: _status, expiryStatus: _compliance);
      if (!mounted) return;
      setState(() {
        _items = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _set(VoidCallback change) {
    setState(() {
      change();
      _page = 0;
    });
    _reload();
  }

  Future<void> _open(Vehicle v) async {
    if (await context.push<bool>('/staff/vehicles/${v.id}') == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'vehicle-fab',
        backgroundColor: c.action,
        foregroundColor: Colors.white,
        onPressed: () async {
          if (await context.push<bool>('/staff/vehicles/new') == true) _reload();
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Register Vehicle'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Row(
              children: [
                Expanded(
                  child: PanelSearchField(
                    hint: 'Search by Vehicle No, Brand, Model, Driver, Location...',
                    onChanged: (v) => _set(() => _search = v),
                  ),
                ),
                const SizedBox(width: 6),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.table_rows_outlined, size: 18), tooltip: 'Table'),
                    ButtonSegment(value: true, icon: Icon(Icons.grid_view_rounded, size: 18), tooltip: 'Cards'),
                  ],
                  selected: {_cards},
                  onSelectionChanged: (s) => setState(() => _cards = s.first),
                ),
              ],
            ),
          ),
          _chipRow([
            _MenuChip<String>(
              label: 'All Vehicle Types',
              value: _type,
              icon: Icons.local_shipping_outlined,
              options: [(null, 'All Vehicle Types'), for (final t in directoryTypeFilters) (t, t)],
              onSelected: (v) => _set(() => _type = v),
            ),
            _MenuChip<String>(
              label: 'All Statuses',
              value: _status,
              options: [(null, 'All Statuses'), for (final s in directoryStatusFilters) (s, s)],
              onSelected: (v) => _set(() => _status = v),
            ),
            _MenuChip<String>(
              label: 'All Compliance Statuses',
              value: _compliance,
              icon: Icons.verified_user_outlined,
              options: [(null, 'All Compliance Statuses'), ...complianceFilters],
              onSelected: (v) => _set(() => _compliance = v),
            ),
          ]),
          if (_loading && _items != null) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _loaded<List<Vehicle>>(_items, _error, _reload, (items) {
              if (items.isEmpty) {
                return RefreshableMessage(
                  onRefresh: _reload,
                  child: const MessageView(icon: Icons.local_shipping_outlined, title: 'No data'),
                );
              }
              // Cards view lists everything; Table view pages by 10.
              final shown = _cards ? items : ListPager.slice(items, _page, _pageSize);
              return RefreshIndicator(
                onRefresh: _reload,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
                  children: [
                    for (final v in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _cards
                            ? VehicleGridCard(vehicle: v, onChanged: _reload, onTap: () => _open(v))
                            : VehicleCard(vehicle: v, onChanged: _reload, onTap: () => _open(v)),
                      ),
                    if (!_cards)
                      ListPager(
                        total: items.length,
                        page: _page,
                        pageSize: _pageSize,
                        onPage: (p) => setState(() => _page = p),
                        onPageSize: (s) => setState(() {
                          _pageSize = s;
                          _page = 0;
                        }),
                      ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Expense Tracker (web H4e)
// ═══════════════════════════════════════════════════════════════════════════

class VehicleExpensesTab extends StatefulWidget {
  const VehicleExpensesTab({super.key});

  @override
  State<VehicleExpensesTab> createState() => _VehicleExpensesTabState();
}

class _VehicleExpensesTabState extends State<VehicleExpensesTab> with AutomaticKeepAliveClientMixin {
  List<VehicleExpense>? _items;
  ExpenseAnalytics? _analytics;
  List<Vehicle> _vehicles = const [];
  Object? _error;
  bool _loading = false;
  String _search = '';
  String? _type;
  String? _vehicleId;
  DateTimeRange? _range;
  int _page = 0;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
    _loadVehicles();
  }

  Future<void> _loadVehicles() async {
    try {
      final list = await VehiclesRepository.of(context).vehicles();
      if (mounted) setState(() => _vehicles = list);
    } catch (_) {
      // The vehicle filter just stays empty; the list itself reports errors.
    }
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final repo = VehiclesRepository.of(context);
    final r = _range;
    try {
      // The analytics total follows only the vehicle filter, like the web.
      final results = await Future.wait([
        repo.expenses(
          search: _search,
          vehicleId: _vehicleId,
          expenseType: _type,
          startDate: r?.start,
          endDate: r == null ? null : DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59, 999),
        ),
        repo.expenseAnalytics(vehicleId: _vehicleId).then<ExpenseAnalytics?>((a) => a, onError: (_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<VehicleExpense>;
        _analytics = results[1] as ExpenseAnalytics?;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _set(VoidCallback change) {
    setState(() {
      change();
      _page = 0;
    });
    _reload();
  }

  Future<void> _pickVehicle() async {
    final res = await showSearchPicker<Vehicle>(
      context,
      title: 'Filter by vehicle',
      items: _vehicles,
      labelOf: (v) => '${v.vehicleNo} (${v.vehicleName})',
      idOf: (v) => v.id,
      selectedId: _vehicleId,
    );
    if (res != null) _set(() => _vehicleId = res.item?.id);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 5),
      initialDateRange: _range,
    );
    if (picked != null) _set(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final vehicle = _vehicles.where((v) => v.id == _vehicleId).firstOrNull;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'expense-fab',
        backgroundColor: c.action,
        foregroundColor: Colors.white,
        onPressed: () async {
          if (await logVehicleExpense(context)) _reload();
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Record Expense'),
      ),
      body: _loaded<List<VehicleExpense>>(_items, _error, _reload, (items) {
        final t = ExpenseTotals(_analytics, items);
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 96),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: KpiGrid(
                  tiles: [
                    StatTile(title: 'TOTAL EXPENDITURE', value: Fmt.inr(t.total), color: c.action),
                    StatTile(title: 'EXPENSE RECORDS', value: Fmt.number(t.records), color: c.textPrimary),
                    StatTile(
                      title: 'ACTIVE VEHICLES RECORDED',
                      value: Fmt.number(t.vehiclesRecorded),
                      color: c.success,
                    ),
                    StatTile(title: 'AVG EXPENSE / RECORD', value: Fmt.inr(t.average), color: antTagColor(c, 'blue')),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _chipRow([
                for (final tab in expenseTabs)
                  ChoiceChip(
                    label: Text(tab.$2),
                    selected: _type == tab.$1,
                    onSelected: (_) => _set(() => _type = tab.$1),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
                child: PanelSearchField(
                  hint: 'Search expenses by Title, Station, Workshop, Invoice No...',
                  onChanged: (v) => _set(() => _search = v),
                ),
              ),
              _chipRow([
                InputChip(
                  showCheckmark: false,
                  avatar: Icon(Icons.local_shipping_outlined, size: 16, color: _vehicleId != null ? context.panel.action : null),
                  label: Text(vehicle == null ? 'All Vehicles' : '${vehicle.vehicleNo} (${vehicle.vehicleName})'),
                  selected: _vehicleId != null,
                  onPressed: _pickVehicle,
                  onDeleted: _vehicleId == null ? null : () => _set(() => _vehicleId = null),
                ),
                InputChip(
                  showCheckmark: false,
                  avatar: Icon(Icons.date_range_outlined, size: 16, color: _range != null ? context.panel.action : null),
                  label: Text(
                    _range == null
                        ? 'Start date → End date'
                        : '${Fmt.date(_range!.start)} → ${Fmt.date(_range!.end)}',
                  ),
                  selected: _range != null,
                  onPressed: _pickRange,
                  onDeleted: _range == null ? null : () => _set(() => _range = null),
                ),
              ]),
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Column(
                  children: [
                    if (items.isEmpty)
                      const MessageView(icon: Icons.receipt_long_outlined, title: 'No data')
                    else ...[
                      for (final e in ListPager.slice(items, _page, _pageSize))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ExpenseCard(
                            expense: e,
                            onChanged: _reload,
                            onTap: () async {
                              if (await showExpenseDetail(context, e)) _reload();
                            },
                          ),
                        ),
                      ListPager(
                        total: items.length,
                        page: _page,
                        pageSize: _pageSize,
                        onPage: (p) => setState(() => _page = p),
                        onPageSize: (s) => setState(() {
                          _pageSize = s;
                          _page = 0;
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Reminders & Alerts (web W4e)
// ═══════════════════════════════════════════════════════════════════════════

class VehicleRemindersTab extends StatefulWidget {
  const VehicleRemindersTab({super.key});

  @override
  State<VehicleRemindersTab> createState() => _VehicleRemindersTabState();
}

class _VehicleRemindersTabState extends State<VehicleRemindersTab> with AutomaticKeepAliveClientMixin {
  List<VehicleReminder>? _items;
  Object? _error;
  bool _loading = false;
  bool _syncing = false;
  String _search = '';
  String? _type;
  String? _severity;
  String? _status;
  int _page = 0;
  int _pageSize = 10;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final list = await VehiclesRepository.of(context).reminders();
      if (!mounted) return;
      setState(() {
        _items = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_items != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _set(VoidCallback change) => setState(() {
    change();
    _page = 0;
  });

  Future<void> _sync() async {
    setState(() => _syncing = true);
    final ok = await syncVehicleExpiries(context, success: 'Vehicles evaluated & reminders synced successfully!');
    if (!mounted) return;
    setState(() => _syncing = false);
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'reminder-sync-fab',
        backgroundColor: c.action,
        foregroundColor: Colors.white,
        onPressed: _syncing ? null : _sync,
        icon: _syncing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : const Icon(Icons.sync_rounded),
        label: const Text('Check & Sync Expiries'),
      ),
      body: _loaded<List<VehicleReminder>>(_items, _error, _reload, (all) {
        final board = ReminderBoard(all);
        final visible = board.filter(type: _type, severity: _severity, status: _status, search: _search);
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 96),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: KpiGrid(
                  columns: 3,
                  tiles: [
                    StatTile(
                      title: 'CRITICAL ALERTS',
                      value: '${board.critical}',
                      color: c.danger,
                      icon: Icons.warning_amber_rounded,
                    ),
                    StatTile(
                      title: 'HIGH PRIORITY ALERTS',
                      value: '${board.high}',
                      color: const Color(0xFFF97316),
                      icon: Icons.warning_amber_rounded,
                    ),
                    StatTile(title: 'TOTAL PENDING ALERTS', value: '${board.pending}', color: c.textPrimary),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _chipRow([
                for (final t in reminderTabs)
                  ChoiceChip(
                    label: Text('${t.$2} (${board.tabCount(t.$1)})'),
                    selected: _type == t.$1,
                    onSelected: (_) => _set(() => _type = t.$1),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
                child: PanelSearchField(
                  hint: 'Search by Vehicle No, Alert title, or Description...',
                  onChanged: (v) => _set(() => _search = v),
                ),
              ),
              _chipRow([
                _MenuChip<String>(
                  label: 'All Severities',
                  value: _severity,
                  options: [(null, 'All Severities'), for (final s in reminderSeverities) (s, s)],
                  onSelected: (v) => _set(() => _severity = v),
                ),
                _MenuChip<String>(
                  label: 'All Statuses',
                  value: _status,
                  options: [(null, 'All Statuses'), for (final s in reminderStatusFilters) (s, s)],
                  onSelected: (v) => _set(() => _status = v),
                ),
              ]),
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Column(
                  children: [
                    if (visible.isEmpty)
                      const MessageView(icon: Icons.notifications_none_rounded, title: 'No data')
                    else ...[
                      for (final r in ListPager.slice(visible, _page, _pageSize))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ReminderCard(reminder: r, onChanged: _reload),
                        ),
                      ListPager(
                        total: visible.length,
                        page: _page,
                        pageSize: _pageSize,
                        onPage: (p) => setState(() => _page = p),
                        onPageSize: (s) => setState(() {
                          _pageSize = s;
                          _page = 0;
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
