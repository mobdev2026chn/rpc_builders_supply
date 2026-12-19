import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/motion.dart';
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/chart_kit.dart' show chartAxisMoney;
import '../widgets/date_preset_filter.dart';
import '../widgets/staff_widgets.dart';
import 'vehicle_models.dart';
import 'vehicle_repository.dart';
import 'vehicle_widgets.dart';

/// The web's chart money: `₹${v.toLocaleString()}`.
String _rupees(num v) => '₹${Fmt.number(v)}';

/// The web's "Expense Category Split" slice colours, in order.
const _expensePalette = [
  Color(0xFFEA580C),
  Color(0xFF3B82F6),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFF8B5CF6),
  Color(0xFFEC4899),
];

class _DashboardData {
  _DashboardData(this.stats, this.vehicles, this.activity, this.analytics);
  final FleetStats? stats;
  final List<Vehicle> vehicles;
  final List<VehicleTimelineEntry> activity;
  final ExpenseAnalytics? analytics;
}

/// /staff/vehicles/dashboard (web: erp/vehicle-management/dashboard, d7).
///
/// Like the web, the fleet KPIs, the directory preview and the activity flow
/// follow the date preset (default Today); the alert counts come from
/// /vehicles/stats and the charts from /vehicles/expenses/analytics.
class VehicleDashboardScreen extends StatefulWidget {
  const VehicleDashboardScreen({super.key});

  @override
  State<VehicleDashboardScreen> createState() => _VehicleDashboardScreenState();
}

class _VehicleDashboardScreenState extends State<VehicleDashboardScreen> {
  final _key = GlobalKey<AsyncBuilderState<_DashboardData>>();
  DatePresetValue _range = DatePresetValue.today;
  bool _syncing = false;

  Future<_DashboardData> _load() async {
    final repo = VehiclesRepository.of(context);
    // Each web query fails on its own; only the vehicle list is essential.
    Future<T?> soft<T>(Future<T> f) => f.then<T?>((v) => v, onError: (_) => null);
    final r = await Future.wait([
      soft(repo.stats()),
      repo.vehicles(),
      soft(repo.recentTimeline(limit: 100)),
      soft(repo.expenseAnalytics()),
    ]);
    return _DashboardData(
      r[0] as FleetStats?,
      r[1] as List<Vehicle>,
      (r[2] as List<VehicleTimelineEntry>?) ?? const [],
      r[3] as ExpenseAnalytics?,
    );
  }

  Future<void> _reload() async => _key.currentState?.reload();

  Future<void> _go(String route) async {
    if (await context.push<bool>(route) == true) _reload();
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    final ok = await syncVehicleExpiries(context, success: 'All vehicle reminders and expiry dates synchronized!');
    if (!mounted) return;
    setState(() => _syncing = false);
    if (ok) _reload();
  }

  Future<void> _expense([Vehicle? v]) async {
    if (await logVehicleExpense(context, vehicleId: v?.id)) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return RequireAccess(
      module: ModuleKeys.vehicles,
      title: 'Vehicle Management',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context)
            ? null
            : AppBar(title: const LiveTitle(Text('Vehicle Management')), flexibleSpace: const AppBarSkyline()),
        body: AsyncBuilder<_DashboardData>(
          key: _key,
          load: _load,
          builder: (context, d, reload) {
            final s = FleetDashboardStats(vehicles: d.vehicles, activity: d.activity, range: _range);
            final alerts = d.stats;
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
                children: [
                  Text(
                    'Real-time fleet tracking, timeline audit flow, compliance expiries, and operational expense '
                    'analytics',
                    style: AppFonts.panel(size: 13, color: c.textMuted),
                  ),
                  const SizedBox(height: 12),
                  if (alerts != null && alerts.totalCriticalAlerts > 0) _AlertBanner(stats: alerts),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: DatePresetButton(value: _range, onChanged: (v) => setState(() => _range = v)),
                  ),
                  const SizedBox(height: 12),
                  _KpiCards(stats: s, alerts: alerts, onTap: _go),
                  const SizedBox(height: 12),
                  _TrendCard(points: fleetTrend(d.analytics, s), onLedger: () => _go('/staff/vehicles?tab=expenses')),
                  _CategoryCard(points: fleetCategorySplit(d.analytics, s)),
                  TitledSection(
                    title: 'Registered Vehicles Directory',
                    subtitle: 'Real-time status, mileage & FASTag tracking',
                    trailing: TextButton(
                      onPressed: () => _go('/staff/vehicles?tab=directory'),
                      child: Text('View All (${s.vehicles.length})'),
                    ),
                    child: s.vehicles.isEmpty
                        ? _empty(context, 'No data')
                        : Column(
                            children: [
                              for (final (i, v) in s.vehicles.take(5).indexed) ...[
                                if (i > 0) Divider(height: 16, color: c.borderSubtle),
                                _DirectoryRow(
                                  vehicle: v,
                                  onInspect: () => _go('/staff/vehicles/${v.id}'),
                                  onExpense: () => _expense(v),
                                ),
                              ],
                            ],
                          ),
                  ),
                  TitledSection(
                    title: 'Live Fleet Activity Flow',
                    subtitle: 'Audited vehicle timeline events',
                    child: s.activity.isEmpty
                        ? _empty(context, 'No fleet activities logged yet')
                        : Column(
                            children: [for (final e in s.activity.take(6)) _ActivityItem(entry: e)],
                          ),
                  ),
                  _QuickAction(
                    icon: Icons.sync_rounded,
                    iconColor: const Color(0xFF163B8A),
                    title: 'Sync Expiries',
                    subtitle: 'Refresh insurance, FC, and compliance alerts',
                    busy: _syncing,
                    onTap: _syncing ? null : _sync,
                  ),
                  _QuickAction(
                    icon: Icons.account_balance_wallet_outlined,
                    iconColor: const Color(0xFF16A34A),
                    title: 'Log Expense',
                    subtitle: 'Record fuel, service, toll, or maintenance spend',
                    onTap: _expense,
                  ),
                  _QuickAction(
                    icon: Icons.add_rounded,
                    iconColor: const Color(0xFFEA580C),
                    title: 'Register Vehicle',
                    subtitle: 'Add a new transport truck or fleet vehicle',
                    onTap: () => _go('/staff/vehicles/new'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _empty(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: AppFonts.panel(size: 13, color: context.panel.textMuted),
    ),
  );
}

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.stats});
  final FleetStats stats;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = stats;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.warning.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: c.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Attention Required:', style: TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(
                        text:
                            ' ${s.totalCriticalAlerts} compliance and fleet alerts detected (Insurance Expiries: '
                            '${s.insuranceExpired + s.insuranceExpiring}, FC Expiries: ${s.fcExpired + s.fcExpiring}, '
                            'Low FASTag Balance: ${s.lowTollVehicles}).',
                      ),
                    ],
                  ),
                  style: AppFonts.panel(size: 12.5, color: c.textPrimary, height: 1.4),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.danger, visualDensity: VisualDensity.compact),
              onPressed: () => context.push('/staff/vehicles?tab=reminders'),
              child: const Text('View All Alerts'),
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiCards extends StatelessWidget {
  const _KpiCards({required this.stats, required this.alerts, required this.onTap});
  final FleetDashboardStats stats;
  final FleetStats? alerts;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = stats;
    final critical = alerts?.totalCriticalAlerts ?? 0;
    final insurance = (alerts?.insuranceExpired ?? 0) + (alerts?.insuranceExpiring ?? 0);
    final fc = (alerts?.fcExpired ?? 0) + (alerts?.fcExpiring ?? 0);
    final lowToll = alerts?.lowTollVehicles ?? 0;
    String inr(num v) => '₹${Fmt.number(v)}';
    final cards = [
      _StatCard(
        title: 'Total Fleet Size',
        value: '${s.total}',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFFEA580C),
        subtext: 'Registered transport trucks & machinery',
        breakdown: [
          ('Active', '${s.active}', c.success),
          ('Service', '${s.underMaintenance}', antTagColor(c, 'orange')),
          ('Idle', '${s.idle}', c.textMuted),
        ],
        onTap: () => onTap('/staff/vehicles?tab=directory'),
      ),
      _StatCard(
        title: 'Fleet Operating Spend',
        value: inr(s.totalSpent),
        icon: Icons.account_balance_wallet_outlined,
        color: const Color(0xFFD97706),
        subtext: 'Cumulative fuel, service & toll ledger',
        breakdown: [
          ('Fuel', inr(s.fuelSpent), antTagColor(c, 'blue')),
          ('Service', inr(s.serviceSpent), antTagColor(c, 'purple')),
        ],
        onTap: () => onTap('/staff/vehicles?tab=expenses'),
      ),
      _StatCard(
        title: 'Compliance & Expiries',
        value: '$critical',
        icon: Icons.warning_amber_rounded,
        color: critical > 0 ? c.danger : c.success,
        trend: critical > 0 ? ('$critical Alerts', c.danger, false) : ('Nominal', c.success, true),
        subtext: 'Insurance, Fitness & FASTag monitoring',
        breakdown: [
          ('Insurance', '$insurance', antTagColor(c, 'volcano')),
          ('FC Expiry', '$fc', c.danger),
          ('Low Fastag', '$lowToll', antTagColor(c, 'orange')),
        ],
        onTap: () => onTap('/staff/vehicles?tab=reminders'),
      ),
      _StatCard(
        title: 'Fleet Availability Ratio',
        value: '${s.availability}%',
        icon: Icons.check_circle_outline_rounded,
        color: c.success,
        trend: (s.total > 0 ? '${s.active}/${s.total} Active' : '0/0', c.success, true),
        subtext: 'Units on live road & site dispatch',
        breakdown: [
          ('Available', '${s.active}', c.success),
          ('In Repair', '${s.underMaintenance}', c.warning),
        ],
        onTap: () => onTap('/staff/vehicles?tab=directory'),
      ),
    ];
    // Two cards a row, both as tall as the taller one.
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: Reveal(index: i, child: cards[i])),
                const SizedBox(width: 10),
                Expanded(child: i + 1 < cards.length ? Reveal(index: i + 1, child: cards[i + 1]) : const SizedBox()),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A fleet KPI: tinted icon and title, the figure with its trend, a caption
/// and the web card's tags as a label / value breakdown.
class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.subtext,
    required this.breakdown,
    required this.onTap,
    this.trend,
  });
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String subtext;
  final List<(String, String, Color)> breakdown;

  /// Text, colour and direction (up / down).
  final (String, Color, bool)? trend;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary, height: 1.25),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppFonts.panel(size: 22, weight: FontWeight.w800, color: c.textPrimary)),
          ),
          if (trend case (final text, final tone, final up)) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 12, color: tone),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: tone),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Text(
            subtext,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 10.5, color: c.textMuted, height: 1.3),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 6),
          for (final (label, count, tone) in breakdown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 11.5, color: c.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(count, style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: tone)),
                ],
              ),
            ),
          // Cards in a row share a height; the spare room goes below.
          const Spacer(),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.points, required this.onLedger});
  final List<FleetTrendPoint> points;
  final VoidCallback onLedger;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return TitledSection(
      title: 'Fleet Expense Breakdown & Trend',
      subtitle: 'Monthly expenditure across fuel, toll and regular maintenance',
      trailing: TextButton(onPressed: onLedger, child: const Text('Expense Ledger')),
      child: points.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'No data',
                textAlign: TextAlign.center,
                style: AppFonts.panel(size: 13, color: c.textMuted),
              ),
            )
          : TrendChart(
              labels: [for (final p in points) p.name],
              // The web plots Total and Fuel (Service is in the data but not drawn).
              series: [
                ChartSeries('Total', const Color(0xFFEA580C), [for (final p in points) p.total]),
                ChartSeries('Fuel', const Color(0xFF3B82F6), [for (final p in points) p.fuel]),
              ],
              height: 220,
              valueFormat: _rupees,
              axisFormat: chartAxisMoney,
            ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.points});
  final List<ChartPoint> points;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return TitledSection(
      title: 'Expense Category Split',
      subtitle: 'Cost allocation by category',
      child: points.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'No expense records yet',
                textAlign: TextAlign.center,
                style: AppFonts.panel(size: 13, color: c.textMuted),
              ),
            )
          : DonutChart(points: points, valueLabel: _rupees, palette: _expensePalette),
    );
  }
}

/// One row of the dashboard's directory table: vehicle details, odometer,
/// FASTag balance (with "• Low"), status, and the Inspect / Expense actions.
class _DirectoryRow extends StatelessWidget {
  const _DirectoryRow({required this.vehicle, required this.onInspect, required this.onExpense});
  final Vehicle vehicle;
  final VoidCallback onInspect;
  final VoidCallback onExpense;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vehicle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                v.vehicleName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            const SizedBox(width: 6),
            Pill(v.vehicleNo, color: antTagColor(c, 'blue'), dense: true),
          ],
        ),
        Text(
          '${v.vehicleType} • ${v.fuelType} • ${v.location.isEmpty ? 'Central Yard' : v.location}',
          style: AppFonts.panel(size: 11.5, color: c.textMuted),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${Fmt.number(v.mileageKm)} KM',
              style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
            ),
            FastagTag(balance: v.tollBalance, low: v.lowToll, showLow: true),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 8, color: vehicleStatusColor(c, v.status)),
                const SizedBox(width: 4),
                Text(v.status, style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary)),
              ],
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: onInspect, child: const Text('Inspect')),
            const SizedBox(width: 4),
            OutlinedButton.icon(
              onPressed: onExpense,
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
              label: const Text('Expense'),
            ),
          ],
        ),
      ],
    );
  }
}

class _ActivityItem extends StatelessWidget {
  const _ActivityItem({required this.entry});
  final VehicleTimelineEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = entry;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(10),
        border: const Border(left: BorderSide(color: Color(0xFFEA580C), width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e.title,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              if (e.vehicleNo.isNotEmpty) Pill(e.vehicleNo, color: antTagColor(c, 'blue'), dense: true),
            ],
          ),
          if (e.description.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(e.description, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          ],
          const SizedBox(height: 5),
          Text(
            '${Fmt.time(e.timestamp)} • by ${e.performedBy.isEmpty ? 'Admin' : e.performedBy}',
            style: AppFonts.panel(size: 10.5, color: c.textSubtle),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.busy = false,
  });
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PanelCard(
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: busy
                  ? Padding(
                      padding: const EdgeInsets.all(10),
                      child: CircularProgressIndicator(strokeWidth: 2, color: iconColor),
                    )
                  : Icon(icon, size: 20, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                  Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textSubtle),
          ],
        ),
      ),
    );
  }
}
