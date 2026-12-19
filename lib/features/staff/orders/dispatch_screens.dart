import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_core_widgets.dart' show PagerBar;
import '../crm/crm_records_widgets.dart' show CrmKpi, showDeletedHistory;
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_form.dart';
import 'dispatch_logic.dart';
import 'dispatch_order_details.dart';
import 'order_actions.dart';
import 'order_models.dart';
import 'order_widgets.dart';
import 'orders_repository.dart';

/// Dispatch Manager (order-management / orders-dispatch) — live web page F1e:
/// orders moved to dispatch → dispatch (vendor, vehicle, delivery person) →
/// out for delivery → delivered with proof of delivery.
class DispatchManagerScreen extends StatefulWidget {
  const DispatchManagerScreen({super.key});

  @override
  State<DispatchManagerScreen> createState() => _DispatchManagerScreenState();
}

class _DispatchManagerScreenState extends State<DispatchManagerScreen> {
  /// Scoped orders (web `Ct`) and dispatch records (web `Tt`).
  List<Json>? _orders;
  List<Json> _records = const [];
  Object? _error;
  bool _loading = true;
  String _tab = 'pending';
  String _query = '';
  int _searchKey = 0;
  final Map<String, int> _pages = {};
  int _pageSize = 10;
  final Set<String> _selected = {};
  DispatchViewer? _viewer;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    // The web refreshes on the orderUpdated / dispatchUpdated socket events.
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  DispatchViewer _viewerOf(BuildContext context) {
    final user = context.read<AuthController>().user;
    return DispatchViewer(
      user: user?.raw ?? const <String, dynamic>{},
      isSuperAdmin: staffPermissions(context, listen: false).isSuperAdmin,
    );
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    final repo = OrdersRepository.of(context);
    final viewer = _viewerOf(context);
    try {
      final results = await Future.wait<Object>([
        repo.orders(),
        repo.dispatches(),
        repo.vendorsForSelection().catchError((_) => <VendorOption>[]),
      ]);
      if (!mounted) return;
      final vendors = (results[2] as List<VendorOption>).map((v) => v.raw).toList();
      final orders = [
        for (final o in results[0] as List<Order>)
          {...o.raw, '_id': o.id, 'id': o.id, 'orderNumber': orderNumberOf(o.raw)},
      ];
      final records = [
        for (final d in results[1] as List<DispatchRecord>) {...d.raw, '_id': d.id, 'id': d.id},
      ];
      setState(() {
        _viewer = viewer;
        _orders = scopeDispatchOrders(orders, viewer, vendors);
        _records = scopeDispatchRecords(records, viewer, vendors);
        _error = null;
        final pendingIds = _pending.map(_idOf).toSet();
        _selected.removeWhere((id) => !pendingIds.contains(id));
      });
    } catch (e) {
      if (!mounted) return;
      if (_orders != null) {
        if (!silent) showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  static String _idOf(Json j) => orStr(j, const ['_id', 'id']);

  List<Json> get _pending => (_orders ?? const <Json>[]).where(isPendingDispatch).toList();

  // ─── Navigation helpers ───────────────────────────────────────────────────

  void _details(Json row) => showOrderDetails(context, orderForDetails(row, _orders ?? const []));

  Future<void> _openMap(Json row) async {
    final at = _pinOf(row);
    if (at == null) return;
    final ok = await launchUrl(Uri.parse(at.osmUrl), mode: LaunchMode.externalApplication);
    if (!ok && mounted) showSnack(context, 'Could not open the map.');
  }

  // ─── Dispatch (create / edit) ─────────────────────────────────────────────

  Future<void> _dispatch(List<Json> rows, {bool records = false}) async {
    if (rows.isEmpty) {
      showSnack(context, 'Please select at least one order to dispatch.');
      return;
    }
    final repo = OrdersRepository.of(context);
    final first = rows.first;
    final title = rows.length > 1
        ? 'Bulk Dispatch (${rows.length} Orders)'
        : 'Dispatch Order: ${orStr(first, const ['orderNumber', 'soNumber'])}';
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DispatchFormScreen(
          title: title,
          orders: records ? const [] : rows.map(Order.new).toList(),
          record: records ? DispatchRecord(first) : null,
          strict: true,
          onOrderDetails: () => _details(first),
          onSubmit: (v) async {
            List<Json>? fresh;
            for (final n in rows) {
              final orderNo = orStr(n, const ['orderNumber', 'soNumber']);
              final orderId = records ? idOf(n['orderId']) : _idOf(n);
              final target = orderId.isNotEmpty ? orderId : orderNo;
              if (target.isNotEmpty) await repo.updateOrderStatus(target, v.managerStatusBody(orderNumber: orderNo));
              bool same(Json d) =>
                  (orderNo.isNotEmpty && jsString(d['orderNumber']) == orderNo) ||
                  (orderId.isNotEmpty && idOf(d['orderId']) == orderId) ||
                  (records && _idOf(d) == _idOf(n));
              var existing = _records.where(same).firstOrNull;
              if (existing == null) {
                // The status change syncs a dispatch record server-side;
                // update that one instead of creating a duplicate.
                fresh ??= (await repo.dispatches()).map((d) => d.raw).toList();
                existing = fresh.where(same).firstOrNull;
              }
              final body = v.dispatchRecordBody(
                orderNumber: orderNo,
                orderId: orderId,
                customer: orStr(n, const ['customer', 'customerName']),
                quantity: orStr(n, const ['quantity']),
                material: orStr(n, const ['product', 'material']),
                status: 'Dispatched',
                fallbackQuotes: asJsonList(n['vendorQuotations']),
              );
              if (existing != null && _idOf(existing).isNotEmpty) {
                await repo.updateDispatch(_idOf(existing), body);
              } else {
                await repo.createDispatch(body);
              }
            }
            return rows.length == 1
                ? 'Order ${orStr(first, const ['orderNumber', 'soNumber'])} dispatched successfully!'
                : '${rows.length} orders dispatched successfully!';
          },
        ),
      ),
    );
    if (done == true && mounted) {
      setState(() {
        _selected.clear();
        _tab = 'dispatched';
      });
      _load();
    }
  }

  // ─── Status changes (web Ut) ──────────────────────────────────────────────

  Future<void> _changeStatus(Json d, String target) async {
    switch (dispatchMoveFor(d, target)) {
      case DispatchMove.sealed:
        showSnack(context, 'Delivered dispatches are final and sealed under the No Return Policy.');
      case DispatchMove.notYetDispatched:
        showSnack(
          context,
          'Cannot move to "Out for Delivery" before "Dispatched". The order must be Dispatched first.',
        );
      case DispatchMove.openDispatchForm:
        await _dispatch([d], records: true);
      case DispatchMove.uploadProof:
        await _deliver(d, target);
      case DispatchMove.update:
        // Web F1e `Ut` PATCHes straight away (no confirm step).
        final changed = await runAction(
          context,
          () => OrdersRepository.of(context).updateDispatchStatus(_idOf(d), {'status': target}),
          success: 'Dispatch status updated to "$target"',
        );
        if (changed) _load();
    }
  }

  Future<void> _deliver(Json d, String target) async {
    final proof = await pickDeliveryProof(
      context,
      targetLabel: target,
      orderNumber: orStr(d, const ['orderNumber', 'soNumber']),
      customer: orStr(d, const ['customer', 'customerName']).ifEmpty('—'),
      vendor: orStr(d, const ['vendorName', 'deliveryVendor']).ifEmpty('—'),
      existing: orStr(d, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']),
    );
    if (proof == null || proof.isEmpty || !mounted) return;
    final changed = await runAction(
      context,
      () => OrdersRepository.of(context).updateDispatchStatus(_idOf(d), {'status': target, 'deliveryProofImage': proof}),
      success: 'Delivery proof uploaded and status updated to "$target"!',
    );
    if (!changed || !mounted) return;
    _load();
    final t = target.toLowerCase().trim();
    if (t == 'delivered' || t == 'delivery') {
      // Mandatory rating of the delivery vendor (skipped when already rated).
      final rated = Order({
        ...d,
        'status': target,
        'deliveryVendor': orStr(d, const ['deliveryVendor', 'vendorName']),
        'deliveryVendorId': orStr(d, const ['deliveryVendorId', 'vendorId']),
      });
      await rateOrderVendor(context, rated, mandatory: true);
      if (mounted) _load(silent: true);
    }
  }

  Future<void> _delete(Json d) async {
    final no = jsString(d['orderNumber']);
    final ok = await confirmAction(
      context,
      title: 'Delete Dispatch Record',
      message: 'Are you sure you want to delete dispatch record "$no" for ${jsString(d['customer'])}?',
      confirmLabel: 'Delete Dispatch',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final changed = await runAction(
      context,
      () => OrdersRepository.of(context).deleteDispatch(_idOf(d)),
      success: 'Dispatch record "$no" deleted successfully.',
    );
    if (changed) _load();
  }

  // ─── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final roles = OrderRoles.of(context);
    final viewer = _viewer ?? _viewerOf(context);
    final canCreate = viewer.isAdmin || roles.canCreateDispatch;
    final canUpdate = viewer.isAdmin || roles.canUpdateDispatch;
    final canDelete = viewer.isAdmin || roles.canDeleteDispatch;
    final pending = _pending;
    final counts = DispatchCounts(pending, _records);

    return RequireAccess(
      module: ModuleKeys.orders,
      submodule: 'orders-dispatch',
      title: 'Dispatch Manager',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Dispatch Manager')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            if (canDelete)
              IconButton(
                tooltip: 'Deleted Dispatch History',
                icon: const Icon(Icons.history_rounded),
                onPressed: () => showDeletedHistory(
                  context,
                  entityType: 'dispatch',
                  title: 'Deleted Dispatch History',
                  module: 'order-management',
                  onRestored: _load,
                ),
              ),
          ],
        ),
        body: _orders == null
            ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
                  children: [
                    if (viewer.isVendor) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Pill('Vendor Portal: Assigned Deliveries Only', color: c.action, dense: true),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      'Order Confirmed → Move to Dispatch → Select Products & Vehicle → Out for Delivery → Delivered.',
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                    const SizedBox(height: 10),
                    _kpis(c, counts),
                    const SizedBox(height: 10),
                    SegmentTabs(
                      options: {
                        'pending': 'Pending (${counts.pending})',
                        'dispatched': 'Dispatched (${counts.dispatched})',
                        'delivered': 'Delivered (${counts.delivered})',
                      },
                      selected: _tab,
                      onSelected: (v) => setState(() => _tab = v),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: PanelSearchField(
                            key: ValueKey('dispatch-search-$_searchKey'),
                            hint: switch (_tab) {
                              'pending' => 'Search pending orders by customer, material, order number...',
                              'dispatched' =>
                                'Search dispatched records by customer, material, order number, vehicle, vendor...',
                              _ => 'Search delivered records by customer, material, order number, vehicle, vendor...',
                            },
                            onChanged: (v) => setState(() {
                              _query = v;
                              _pages.clear();
                            }),
                          ),
                        ),
                        const SizedBox(width: 6),
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _query = '';
                              _searchKey++;
                              _pages.clear();
                            });
                            _load();
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Reset'),
                        ),
                      ],
                    ),
                    if (_loading) const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 8),
                    ..._tabContent(canCreate: canCreate, canUpdate: canUpdate, canDelete: canDelete),
                  ],
                ),
              ),
        bottomNavigationBar: _tab == 'pending' && _selected.isNotEmpty ? _selectionBar(c, canCreate) : null,
      ),
    );
  }

  Widget _selectionBar(PanelColors c, bool canCreate) {
    final n = _selected.length;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: c.actionLight,
          border: Border(top: BorderSide(color: c.actionBorder)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Pill('$n ${n == 1 ? 'order' : 'orders'} selected', color: c.action),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Configure dispatch to move all selected orders to Out for Delivery together:',
                    style: AppFonts.panel(size: 12, color: c.actionText),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (canCreate) ...[
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: c.action),
                      onPressed: () => _dispatch(_pending.where((o) => _selected.contains(_idOf(o))).toList()),
                      icon: const Icon(Icons.local_shipping_rounded, size: 18),
                      label: Text('Dispatch Selected Orders ($n)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                OutlinedButton(onPressed: () => setState(_selected.clear), child: const Text('Clear Selection')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpis(PanelColors c, DispatchCounts n) {
    Widget tile(String tab, String label, int value, String caption, IconData icon, Color color) => Expanded(
      child: CrmKpi(
        label: label,
        value: Fmt.number(value),
        caption: caption,
        icon: icon,
        color: color,
        onTap: tab.isEmpty ? null : () => setState(() => _tab = tab),
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            tile('pending', 'Pending Orders', n.pending, 'Awaiting dispatch', Icons.inbox_outlined, c.action),
            const SizedBox(width: 8),
            tile(
              'dispatched',
              'Dispatched Records',
              n.dispatched,
              'Currently dispatched',
              Icons.local_shipping_outlined,
              const Color(0xFF7C3AED),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            tile(
              'delivered',
              'Delivered Records',
              n.delivered,
              'Successfully delivered',
              Icons.task_alt_rounded,
              c.success,
            ),
            const SizedBox(width: 8),
            tile('', 'Total Dispatches', n.total, 'All dispatch records', Icons.description_outlined, c.textSecondary),
          ],
        ),
      ],
    );
  }

  List<Widget> _paged<T>(List<T> rows, Widget Function(T row) card, String empty, String emptyText, IconData icon) {
    if (rows.isEmpty) return [MessageView(icon: icon, title: empty, message: emptyText)];
    final page = _pages[_tab] ?? 1;
    return [
      for (final r in PagerBar.slice(rows, page, _pageSize))
        Padding(padding: const EdgeInsets.only(bottom: 8), child: card(r)),
      PagerBar(
        total: rows.length,
        page: page,
        pageSize: _pageSize,
        onPage: (p) => setState(() => _pages[_tab] = p),
        onPageSize: (s) => setState(() {
          _pageSize = s;
          _pages.clear();
        }),
      ),
    ];
  }

  List<Widget> _tabContent({required bool canCreate, required bool canUpdate, required bool canDelete}) {
    if (_tab == 'pending') {
      final rows = _pending.where((o) => pendingMatches(o, _query)).toList();
      return _paged<Json>(
        rows,
        (o) => _PendingCard(
          order: o,
          selected: _selected.contains(_idOf(o)),
          canDispatch: canCreate,
          onSelect: (v) => setState(() => v ? _selected.add(_idOf(o)) : _selected.remove(_idOf(o))),
          onDispatch: () => _dispatch([o]),
          onDetails: () => _details(o),
          onMap: _pinOf(o) == null ? null : () => _openMap(o),
        ),
        'No Pending Orders',
        'All orders moved from Order Management have been dispatched.',
        Icons.task_alt_rounded,
      );
    }
    final searched = _records.where((d) => recordMatches(d, _query));
    final delivered = _tab == 'delivered';
    final rows = searched.where((d) => isDeliveredRecord(d) == delivered).toList();
    return _paged<Json>(
      rows,
      (d) {
        final a = RecordActions(d, canUpdate: canUpdate, canDelete: canDelete);
        return DispatchCard(
          record: d,
          actions: a,
          onDetails: () => _details(d),
          onMap: _pinOf(d) == null ? null : () => _openMap(d),
          onStatus: (target) => _changeStatus(d, target),
          onEdit: a.edit ? () => _dispatch([d], records: true) : null,
          onDelete: a.delete ? () => _delete(d) : null,
        );
      },
      delivered ? 'No Delivered Records Found' : 'No Dispatched Records Found',
      delivered
          ? 'Orders that have been successfully delivered to the customer will appear here.'
          : 'Active dispatches in transit or out for delivery will appear here.',
      delivered ? Icons.task_alt_rounded : Icons.local_shipping_outlined,
    );
  }
}

/// Pinned site of a row (`coordinates || dispatchDetails.coordinates`, lat & lon set).
LatLon? _pinOf(Json row) {
  final j = asJson(firstTruthy(row, const ['coordinates', 'dispatchDetails.coordinates']));
  if (!jsTruthy(j['lat']) || !jsTruthy(j['lon'])) return null;
  return LatLon(jsNumber(j['lat']), jsNumber(j['lon']));
}

bool _hasPinObject(Json row) => firstTruthy(row, const ['coordinates', 'dispatchDetails.coordinates']) != null;

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Tappable "lat, lon" tag (3 decimals) that opens OpenStreetMap.
class _PinTag extends StatelessWidget {
  const _PinTag(this.at, this.onTap);
  final LatLon at;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Pill(
          '${at.lat.toStringAsFixed(3)}, ${at.lon.toStringAsFixed(3)}',
          color: const Color(0xFFD4380D),
          dense: true,
        ),
      ),
    );
  }
}

class _SiteLine extends StatelessWidget {
  const _SiteLine(this.row, this.site);
  final Json row;
  final String site;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Icon(Icons.place_outlined, size: 14, color: _hasPinObject(row) ? c.action : c.textSubtle),
        const SizedBox(width: 3),
        Expanded(
          child: Text(
            site.isEmpty ? '—' : site,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
        ),
      ],
    );
  }
}

Widget _productDetailsButton(BuildContext context, VoidCallback onTap) => ProductDetailsButton(onTap: onTap);

class _PendingCard extends StatelessWidget {
  const _PendingCard({
    required this.order,
    required this.selected,
    required this.canDispatch,
    required this.onSelect,
    required this.onDispatch,
    required this.onDetails,
    this.onMap,
  });
  final Json order;
  final bool selected;
  final bool canDispatch;
  final ValueChanged<bool> onSelect;
  final VoidCallback onDispatch;
  final VoidCallback onDetails;

  /// "View on OpenStreetMap" when the site has pinned coordinates.
  final VoidCallback? onMap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order;
    final pin = _pinOf(o);
    final quantity = orStr(o, const ['quantity']);
    final status = jsString(o['status']);
    return PanelCard(
      onTap: onDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 28,
                height: 24,
                child: Checkbox(value: selected, onChanged: (v) => onSelect(v ?? false)),
              ),
              Expanded(
                child: Text(
                  orStr(o, const ['orderNumber', 'soNumber']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.mono(size: 13, weight: FontWeight.w600, color: c.action),
                ),
              ),
              const SizedBox(width: 6),
              StatusBadge(label: status, tone: Tone.blue, dense: true, icon: Icons.sync_rounded),
              SizedBox(
                width: 32,
                height: 28,
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  onSelected: (v) => switch (v) {
                    'map' => onMap?.call(),
                    'dispatch' => onDispatch(),
                    _ => onDetails(),
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'view', child: Text('View Order Details')),
                    if (onMap != null) const PopupMenuItem(value: 'map', child: Text('View on OpenStreetMap')),
                    if (canDispatch) ...[
                      const PopupMenuDivider(),
                      const PopupMenuItem(value: 'dispatch', child: Text('Dispatch Order')),
                    ] else
                      const PopupMenuItem(enabled: false, value: 'none', child: Text('View Only')),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            orStr(o, const ['customer', 'customerName']),
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          _SiteLine(o, orStr(o, const ['deliveryLocation', 'location'])),
          if (pin != null) _PinTag(pin, onMap),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _productDetailsButton(context, onDetails),
              if (quantity.isNotEmpty) Pill(quantity, color: const Color(0xFF7C3AED), dense: true),
              Text(
                Fmt.inr(cleanNum(jsNumber(o['totalAmount']).isNaN ? 0 : jsNumber(o['totalAmount']))),
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.success),
              ),
            ],
          ),
          if (canDispatch) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: c.action, visualDensity: VisualDensity.compact),
                onPressed: onDispatch,
                icon: const Icon(Icons.local_shipping_rounded, size: 18),
                label: const Text('Dispatch'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dispatch record card (dispatched & delivered tabs, web columns `Zt`).
class DispatchCard extends StatelessWidget {
  const DispatchCard({
    super.key,
    required this.record,
    required this.actions,
    required this.onDetails,
    required this.onStatus,
    this.onEdit,
    this.onDelete,
    this.onMap,
  });
  final Json record;
  final RecordActions actions;
  final VoidCallback onDetails;

  /// Move to the given status ("Dispatched", "Out for Delivery", "Delivered").
  final ValueChanged<String> onStatus;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// "View on OpenStreetMap" when the record has pinned coordinates.
  final VoidCallback? onMap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final d = record;
    final a = actions;
    final status = jsTruthy(d['status']) ? jsString(d['status']) : 'Dispatched';
    final pin = _pinOf(d);
    final vendor = orStr(d, const ['vendorName', 'deliveryVendor']);
    final vehicle = orStr(d, const ['vehicleNumber', 'vehicle']);
    final person = orStr(d, const ['deliveryPersonName', 'deliveryBoy', 'collectedBy']);
    final personPhone = orStr(d, const ['deliveryPersonPhone', 'deliveryBoyPhone']);
    final proof = orStr(d, const ['deliveryProofImage', 'dispatchDetails.deliveryProofImage']);
    final mobile = orStr(d, const ['mobileNumber']);
    final km = orStr(d, const ['km']);
    final s = status.toLowerCase().trim();
    // Records still in the queue: the web select offers "Dispatched", which opens the dispatch form.
    final queued = !a.delivered && s != 'dispatched' && s != 'in transit' && s != 'out for delivery';

    Widget labeled(String label, Widget child) => SizedBox(
      width: (MediaQuery.sizeOf(context).width - 60) / 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
          const SizedBox(height: 2),
          child,
        ],
      ),
    );
    final dash = Text('—', style: AppFonts.panel(size: 12, color: c.textSubtle));

    return PanelCard(
      onTap: onDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  jsString(d['orderNumber']),
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.mono(size: 13, weight: FontWeight.w600, color: c.action),
                ),
              ),
              const SizedBox(width: 6),
              a.delivered
                  ? const StatusBadge(label: 'Delivered', tone: Tone.emerald, dense: true)
                  : StatusBadge(label: DispatchRecord.label(status), tone: DispatchRecord.tone(status), dense: true),
              const Spacer(),
              SizedBox(
                width: 32,
                height: 28,
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  onSelected: (v) => switch (v) {
                    'map' => onMap?.call(),
                    'out-for-delivery' => onStatus('Out for Delivery'),
                    'delivered' => onStatus('Delivered'),
                    'edit' => onEdit?.call(),
                    'delete' => onDelete?.call(),
                    _ => onDetails(),
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'view', child: Text('View Order Details')),
                    if (onMap != null) const PopupMenuItem(value: 'map', child: Text('View on OpenStreetMap')),
                    if (a.outForDelivery)
                      const PopupMenuItem(value: 'out-for-delivery', child: Text('Move to Out for Delivery')),
                    if (a.markDelivered) const PopupMenuItem(value: 'delivered', child: Text('Mark as Delivered')),
                    if (onEdit != null) const PopupMenuItem(value: 'edit', child: Text('Edit Dispatch Details')),
                    if (onDelete != null) ...[
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete Dispatch', style: TextStyle(color: c.danger)),
                      ),
                    ],
                    if (a.viewOnly) const PopupMenuItem(enabled: false, value: 'none', child: Text('View Only')),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            jsString(d['customer']),
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          _SiteLine(d, orStr(d, const ['location', 'customerLocation'])),
          if (pin != null) _PinTag(pin, onMap),
          const SizedBox(height: 8),
          _productDetailsButton(context, onDetails),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              labeled(
                'Vendor',
                vendor.isEmpty
                    ? dash
                    : Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          Pill(vendor, color: c.action, dense: true),
                          if (jsTruthy(d['vendorType'])) Pill(jsString(d['vendorType']), color: c.textMuted, dense: true),
                        ],
                      ),
              ),
              labeled(
                'Vehicle & KM',
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      vehicle.isEmpty ? '—' : vehicle,
                      style: AppFonts.mono(size: 12, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    if (km.isNotEmpty) Pill(km, color: const Color(0xFF08979C), dense: true),
                  ],
                ),
              ),
              labeled(
                'Charges & Phone',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Fmt.inr(cleanNum(jsNumber(d['charges']).isNaN ? 0 : jsNumber(d['charges']))),
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.success),
                    ),
                    if (mobile.isNotEmpty) Text(mobile, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  ],
                ),
              ),
              labeled(
                'Delivery Person',
                person.isEmpty
                    ? dash
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            person,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          if (personPhone.isNotEmpty) PhoneLink(personPhone),
                        ],
                      ),
              ),
              labeled(
                'Dispatch Date',
                Text(
                  _dispatchDate(d['dispatchDate']),
                  style: AppFonts.panel(size: 12, color: c.textSecondary),
                ),
              ),
              labeled(
                'Delivery Proof',
                proof.isNotEmpty
                    ? Align(alignment: Alignment.centerLeft, child: ProofThumb(url: proof, size: 40))
                    : const Align(
                        alignment: Alignment.centerLeft,
                        child: StatusBadge(label: 'Pending', tone: Tone.slate, dense: true),
                      ),
              ),
            ],
          ),
          if (a.outForDelivery || a.markDelivered || (queued && a.canUpdate)) ...[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (queued && a.canUpdate)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: c.action, visualDensity: VisualDensity.compact),
                    onPressed: () => onStatus('Dispatched'),
                    icon: const Icon(Icons.local_shipping_rounded, size: 18),
                    label: const Text('Dispatch'),
                  ),
                if (a.outForDelivery)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF7C3AED),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => onStatus('Out for Delivery'),
                    icon: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: const Text('Out for Delivery'),
                  ),
                if (a.markDelivered)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: c.success, visualDensity: VisualDensity.compact),
                    onPressed: () => onStatus('Delivered'),
                    icon: const Icon(Icons.task_alt_rounded, size: 18),
                    label: const Text('Mark as Delivered'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Dispatch date as the web shows it (DD MMM YYYY; raw text when unparsable).
  static String _dispatchDate(dynamic v) {
    if (!jsTruthy(v)) return '—';
    final d = DateTime.tryParse(jsString(v));
    return d == null ? jsString(v) : Fmt.date(d.toLocal());
  }
}
