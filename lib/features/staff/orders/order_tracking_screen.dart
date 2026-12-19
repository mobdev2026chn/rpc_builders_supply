import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_core_widgets.dart' show PagerBar;
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_order_details.dart';
import 'order_export.dart';
import 'order_widgets.dart';
import 'orders_repository.dart';
import 'tracking_logic.dart';

/// Order Tracking (order-management / orders-tracking) — live web page G1e:
/// every order with its six-stage route progress, carrier and payment state.
class OrderTrackingScreen extends StatefulWidget {
  const OrderTrackingScreen({super.key});

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  List<TrackingRow>? _rows;
  Object? _error;
  bool _loading = true;
  String _query = '';
  String? _stage;
  DateTimeRange? _range;
  int _page = 1;
  int _pageSize = 10;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // The web page refreshes on the orderUpdated / dispatchUpdated socket events.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final list = await OrdersRepository.of(context).orders();
      if (!mounted) return;
      final now = DateTime.now();
      setState(() {
        _rows = [for (final o in list) TrackingRow(o.raw, now: now)];
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rows == null) {
        setState(() => _error = e);
      } else if (!silent) {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<TrackingRow> get _filtered =>
      filterTracking(_rows ?? const [], query: _query, stage: _stage, range: _range);

  Future<void> _export(String kind) async {
    final rows = _filtered;
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    const headers = ['Order Number', 'Customer', 'Status', 'GPS Progress', 'Last Updated'];
    final data = [
      for (final r in rows)
        () {
          final s = TrackingStage.of(r.stage);
          return [r.orderNumber, r.customer, r.stage, '${s.percent}% (${s.label})', Fmt.date(r.lastUpdated)];
        }(),
    ];
    try {
      final saved = kind == 'csv'
          ? await saveCsvFile(fileName: 'Order_Tracking.csv', headers: headers, rows: data)
          : await exportXlsx(fileBase: 'Order_Tracking', headers: headers, rows: data, sheetName: 'Order Tracking');
      if (saved && mounted) showSnack(context, 'Export as ${kind.toUpperCase()} - ${rows.length} records ready');
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to export data');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final perms = staffPermissions(context);
    final canExport =
        perms.isSuperAdmin || perms.hasPermission(ModuleKeys.orders, submodule: 'orders-tracking', action: 'export');
    final rows = _filtered;
    final page = PagerBar.slice(rows, _page, _pageSize);

    return RequireAccess(
      module: ModuleKeys.orders,
      submodule: 'orders-tracking',
      title: 'Order Tracking',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Order Tracking')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
            if (canExport)
              PopupMenuButton<String>(
                tooltip: 'Export',
                icon: const Icon(Icons.download_rounded),
                onSelected: _export,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'excel', child: Text('Export as Excel (.xlsx)')),
                  PopupMenuItem(value: 'csv', child: Text('Export as CSV (.csv)')),
                ],
              ),
          ],
        ),
        body: _rows == null
            ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
                  children: [
                    Row(
                      children: [
                        Pill('Live Tracking & Updates', color: c.success, dense: true),
                        const Spacer(),
                        if (_loading)
                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Track live progress across the 6 order stages from Pending to Delivered. Click any order '
                      'number to view the full order & payment details.',
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                    const SizedBox(height: 10),
                    PanelSearchField(
                      hint: 'Search orders...',
                      onChanged: (v) => setState(() {
                        _query = v;
                        _page = 1;
                      }),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          DateRangeChip(
                            range: _range,
                            onChanged: (r) => setState(() {
                              _range = r;
                              _page = 1;
                            }),
                          ),
                          const SizedBox(width: 6),
                          _StatusFilter(
                            value: _stage,
                            onChanged: (v) => setState(() {
                              _stage = v;
                              _page = 1;
                            }),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (rows.isEmpty)
                      const MessageView(icon: Icons.explore_outlined, title: 'No data')
                    else ...[
                      for (final r in page)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _TrackingCard(row: r, onTap: () => showOrderDetails(context, r.detailsJson)),
                        ),
                      PagerBar(
                        total: rows.length,
                        page: _page,
                        pageSize: _pageSize,
                        noun: 'orders',
                        onPage: (p) => setState(() => _page = p),
                        onPageSize: (s) => setState(() {
                          _pageSize = s;
                          _page = 1;
                        }),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

/// "Filter by Status" select (clearable).
class _StatusFilter extends StatelessWidget {
  const _StatusFilter({required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final v = value;
    return PopupMenuButton<String>(
      tooltip: 'Filter by Status',
      onSelected: (s) => onChanged(s.isEmpty ? null : s),
      itemBuilder: (_) => [
        for (final s in trackingStatuses)
          PopupMenuItem(
            value: s,
            child: Row(
              children: [
                Icon(TrackingStage.of(s).icon, size: 16, color: TrackingStage.of(s).color),
                const SizedBox(width: 8),
                Text(s),
              ],
            ),
          ),
      ],
      child: InputChip(
        showCheckmark: false,
        avatar: Icon(
          v == null ? Icons.filter_list_rounded : TrackingStage.of(v).icon,
          size: 18,
          color: v == null ? null : TrackingStage.of(v).color,
        ),
        label: Text(v ?? 'Filter by Status'),
        selected: v != null,
        onDeleted: v == null ? null : () => onChanged(null),
      ),
    );
  }
}

class _TrackingCard extends StatelessWidget {
  const _TrackingCard({required this.row, required this.onTap});
  final TrackingRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = row;
    final stage = TrackingStage.of(r.stage);
    final payColor = switch (r.paymentStatus) {
      'Paid' => c.isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
      'Partial' => c.isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      'Waiting' => c.isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
      _ => c.isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
    };
    return PanelCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  r.orderNumber,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: c.action),
                ),
              ),
              const Spacer(),
              Icon(stage.icon, size: 15, color: stage.color),
              const SizedBox(width: 4),
              Text(r.stage, style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: stage.color)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            r.customer,
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          if (r.phone.isNotEmpty) Align(alignment: Alignment.centerLeft, child: PhoneLink(r.phone)),
          if (r.site.isNotEmpty && r.site != '—')
            Row(
              children: [
                Icon(Icons.place_outlined, size: 13, color: c.action),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    r.site,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 11.5, color: c.textMuted),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                r.product,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
              ),
              Pill(r.quantity, color: c.action, dense: true),
            ],
          ),
          const SizedBox(height: 10),
          RouteProgress(status: r.stage),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.storefront_outlined, size: 14, color: r.carrier.isEmpty ? c.textSubtle : c.info),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  [r.carrier.isEmpty ? 'Pending Carrier' : r.carrier, if (r.vehicle.isNotEmpty) r.vehicle].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(
                    size: 12,
                    weight: r.carrier.isEmpty ? FontWeight.w400 : FontWeight.w600,
                    color: r.carrier.isEmpty ? c.textSubtle : c.info,
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        r.paymentStatus == 'Paid' ? Icons.check_circle_rounded : Icons.schedule_rounded,
                        size: 14,
                        color: payColor,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        r.paymentStatus,
                        style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: payColor),
                      ),
                    ],
                  ),
                  Text(
                    '₹${Fmt.number(r.paid)} / ₹${Fmt.number(r.total)}',
                    style: AppFonts.panel(size: 10.5, color: c.textMuted),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
