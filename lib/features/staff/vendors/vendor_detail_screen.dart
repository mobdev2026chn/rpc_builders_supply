import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'module_kit.dart';
import 'vendor_actions.dart';
import 'vendor_models.dart';
import 'vendor_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Vendor detail — web c4e: Overview · Current Orders · Completed Orders ·
// Rate Negotiations · Ratings & Reviews. Header actions: Accept / Decline
// (pending), Edit, Record Review, Block / Unblock.
// ═══════════════════════════════════════════════════════════════════════════

const _blue = Color(0xFF2563EB);
const _green = Color(0xFF16A34A);
const _orange = Color(0xFFEA580C);
const _purple = Color(0xFF7C3AED);
const _cyan = Color(0xFF0891B2);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFD97706);

/// The web's date cell (F5): "05 Dec 2026", the raw text when it does not
/// parse, '—' when empty.
String vendorDate(dynamic value) {
  final s = value == null ? '' : '$value'.trim();
  if (s.isEmpty) return '—';
  final d = DateTime.tryParse(s);
  return d == null ? s : Fmt.date(d.toLocal());
}

/// ₹ with en-IN grouping, like `Number(x || 0).toLocaleString('en-IN')`.
String _rupees(Json j, List<String> keys) => '₹${Fmt.number(numOr(j, keys))}';

/// c4e's normalised vendor record.
Json normalizeVendorDetail(Json e) => {
  ...e,
  'companyName': str(e, const ['companyName', 'vendorName']),
  'vendorName': str(e, const ['vendorName', 'contactPerson', 'companyName']),
  'contactPerson': str(e, const ['contactPerson', 'vendorName']),
  'phone': str(e, const ['phone', 'mobileNumber1', 'mobileNumber']),
  'alternatePhone': str(e, const ['alternatePhone', 'mobileNumber2']),
  'pincode': str(e, const ['pincode', 'postalCode']),
  'district': str(e, const ['district', 'city'], 'Tamil Nadu'),
  'vendorCategory': str(e, const ['vendorCategory', 'primaryCategory']),
  'vendorType': str(e, const ['vendorType']),
  'image': str(e, const ['image', 'vendorImage', 'logo']),
};

List<String> _strings(dynamic v) => v is List ? [for (final x in v) '$x'.trim()].where((s) => s.isNotEmpty).toList() : [];

/// "Supply Details & Customer Matching" rows (c4e `_e`).
List<Json> vendorSupplyRows(Json v) {
  final details = asJsonList(v['supplyDetails']);
  if (details.isNotEmpty) {
    return [
      for (final e in details.where((d) => str(d, const ['category']).isNotEmpty))
        {
          ...e,
          'productNames': e['productNames'] is List
              ? _strings(e['productNames'])
              : (str(e, const ['productName']).isEmpty ? <String>[] : [str(e, const ['productName'])]),
          'supplyType': str(e, const ['supplyType', 'productType'], 'wholesale'),
        },
    ];
  }
  final mappings = asJsonList(v['productMappings']);
  if (mappings.isNotEmpty) {
    final groups = <String, Json>{};
    for (final t in mappings) {
      final cat = str(t, const ['category']);
      if (cat.isEmpty) continue;
      final type = str(t, const ['supplyType', 'productType'], 'wholesale');
      final g = groups.putIfAbsent(
        '${cat}__$type',
        () => {'category': cat, 'supplyType': type, 'subcategories': <String>[], 'productNames': <String>[]},
      );
      final sub = str(t, const ['subCategory']);
      final prod = str(t, const ['productName']);
      if (sub.isNotEmpty && !(g['subcategories'] as List).contains(sub)) (g['subcategories'] as List).add(sub);
      if (prod.isNotEmpty && !(g['productNames'] as List).contains(prod)) (g['productNames'] as List).add(prod);
    }
    return groups.values.toList();
  }
  final cat = str(v, const ['productCategory']);
  if (cat.isEmpty) return const [];
  final subs = _strings(v['productSubCategories']).isNotEmpty
      ? _strings(v['productSubCategories'])
      : str(v, const ['productSubCategory']).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  final names = _strings(v['productNames']).isNotEmpty
      ? _strings(v['productNames'])
      : (str(v, const ['productName']).isEmpty ? <String>[] : [str(v, const ['productName'])]);
  return [
    {
      'category': cat,
      'subcategories': subs,
      'productNames': names,
      'supplyType': str(v, const ['supplyType'], 'wholesale'),
    },
  ];
}

/// "Stock Points & Loading Yards": the saved list, else the primary stock
/// point built from the vendor's stockPoint* fields.
List<Json> vendorStockPoints(Json v) {
  final list = asJsonList(v['stockPoints']);
  if (list.isNotEmpty) return list;
  return [
    {
      'location': str(v, const ['stockPointLocation'], 'Primary Stock Point'),
      'address': str(v, const ['stockPointAddress', 'address']),
      'pincode': str(v, const ['stockPointPincode', 'pincode']),
      'taluk': str(v, const ['stockPointTaluk', 'taluk']),
      'district': str(v, const ['stockPointDistrict', 'district']),
      'state': str(v, const ['stockPointState', 'state'], 'Tamil Nadu'),
      'contactPerson': str(v, const ['contactPerson', 'vendorName']),
      'contactPhone': str(v, const ['phone']),
      'isPrimary': true,
    },
  ];
}

/// "Vehicle Details": the vehicles list, else the single legacy vehicle.
List<Json> vendorVehicles(Json v) {
  final list = asJsonList(v['vehicles']);
  if (list.isNotEmpty) return list;
  if (str(v, const ['vehicleNumber']).isEmpty) return const [];
  return [
    {
      for (final k in const [
        'vehicleImages',
        'vehicleNumber',
        'vehicleType',
        'vehicleBrand',
        'vehicleModel',
        'vehicleLength',
        'vehicleDepth',
        'vehicleWidth',
        'vehicleCapacity',
      ])
        k: v[k],
    },
  ];
}

/// "Branch Addresses": branchAddresses, else addresses, with some content.
List<Json> vendorBranchAddresses(Json v) {
  bool filled(Json e) => str(e, const ['address', 'city', 'district', 'title']).isNotEmpty;
  final branches = asJsonList(v['branchAddresses']);
  if (branches.isNotEmpty) return branches.where(filled).toList();
  return asJsonList(v['addresses']).where(filled).toList();
}

class VendorDetailScreen extends StatefulWidget {
  const VendorDetailScreen({super.key, required this.vendorId, this.initialTab});
  final String vendorId;

  /// 'overview' | 'currentOrders' | 'completedOrders' | 'rateNegotiations' | 'reviews'
  final String? initialTab;

  @override
  State<VendorDetailScreen> createState() => _VendorDetailScreenState();
}

class _VendorDetailScreenState extends State<VendorDetailScreen> {
  VendorRecord? _vendor;
  Json? _orders;
  bool _ordersLoading = true;
  Object? _error;
  bool _loading = true;
  bool _changed = false;
  late Future<Json> _negotiations;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = VendorRepository.of(context);
    setState(() {
      _loading = true;
      _negotiations = repo.rateNegotiations(widget.vendorId);
    });
    _loadOrders(repo);
    try {
      final v = await repo.vendor(widget.vendorId);
      if (!mounted) return;
      setState(() {
        _vendor = v;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_vendor != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadOrders(VendorRepository repo) async {
    setState(() => _ordersLoading = true);
    try {
      final o = await repo.vendorOrders(widget.vendorId);
      if (mounted) setState(() => _orders = o);
    } catch (_) {
      // The tabs fall back to the orders on the vendor record.
    } finally {
      if (mounted) setState(() => _ordersLoading = false);
    }
  }

  Future<void> _after(Future<bool> action) async {
    if (await action) {
      _changed = true;
      await _load();
    }
  }

  Future<void> _edit(VendorRecord v) async {
    final saved = await context.push<bool>('/staff/vendors/${v.id}/edit');
    if (saved == true) {
      _changed = true;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = VendorAccess.of(staffPermissions(context), context.watch<AuthController>().user);
    final record = _vendor;
    return RequireAccess(
      module: ModuleKeys.vendors,
      submodule: 'vendors-list',
      title: 'Vendor',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: record == null ? _missing() : _page(access, record),
      ),
    );
  }

  Widget _missing() {
    final err = _error;
    return Scaffold(
      appBar: AppBar(title: const LiveTitle(Text('Vendor Details')), flexibleSpace: const AppBarSkyline()),
      body: _loading
          ? const LoadingView()
          : err is ApiException && err.isNetwork
          ? MessageView.error(err, onRetry: _load)
          : MessageView(
              icon: Icons.storefront_outlined,
              title: 'Vendor record not found or access denied.',
              actionLabel: 'Back to Vendors Directory',
              onAction: () => Navigator.of(context).pop(_changed),
            ),
    );
  }

  Widget _page(VendorAccess access, VendorRecord record) {
    final c = context.panel;
    final v = normalizeVendorDetail(record.raw);
    final status = str(record.raw, const ['status']);
    final canEdit = access.canUpdate || record.raw['canManage'] == true;
    final o = _orders;
    final current = o != null && o['assignedOrders'] is List
        ? asJsonList(o['assignedOrders'])
        : asJsonList(v['assignedOrders']);
    final completed = o != null && o['completedOrders'] is List
        ? asJsonList(o['completedOrders'])
        : asJsonList(v['completedOrders']);
    final totalAssigned =
        numOrNull(o ?? const {}, const ['totalAssigned']) ??
        numOrNull(v, const ['assignedOrdersCount']) ??
        current.length;
    final totalCompleted =
        numOrNull(o ?? const {}, const ['totalCompleted']) ??
        numOrNull(v, const ['completedOrdersCount']) ??
        completed.length;
    final reviews = asJsonList(v['reviews']);
    final tabs = [
      'overview',
      'currentOrders',
      'completedOrders',
      if (access.canViewNegotiations) 'rateNegotiations',
      'reviews',
    ];
    final menu = <(String, String)>[
      if (status == 'pending') ...[('accept', 'Accept Application'), ('decline', 'Decline Application')],
      if (access.canRate) ('rate', 'Record Review'),
      if (!access.isVendorUser && canEdit)
        if (status == 'blocked') ('unblock', 'Unblock Vendor') else if (status != 'pending') ('block', 'Block Vendor'),
    ];
    final initial = tabs.indexOf(widget.initialTab ?? 'overview');
    return DefaultTabController(
      length: tabs.length,
      initialIndex: initial < 0 ? 0 : initial,
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(str(v, const ['vendorCode', 'companyName']), overflow: TextOverflow.ellipsis)),
flexibleSpace: const AppBarSkyline(),
          actions: [
            if (canEdit)
              IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(record)),
            if (menu.isNotEmpty)
              PopupMenuButton<String>(
                onSelected: (a) => _after(switch (a) {
                  'accept' => acceptApplication(context, record, fromDetail: true),
                  'decline' => declineApplication(context, record, fromDetail: true),
                  'rate' => rateVendorFlow(context, vendor: record),
                  'unblock' => unblockVendorFlow(context, record, fromDetail: true),
                  _ => blockVendorFlow(context, record, fromDetail: true),
                }),
                itemBuilder: (_) => [
                  for (final (key, label) in menu)
                    PopupMenuItem(
                      value: key,
                      child: Text(
                        label,
                        style: TextStyle(color: key == 'block' || key == 'decline' ? c.danger : null),
                      ),
                    ),
                ],
              ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: c.action,
            indicatorColor: c.action,
            unselectedLabelColor: c.textMuted,
            tabs: [
              for (final t in tabs)
                switch (t) {
                  'overview' => const Tab(text: 'Overview'),
                  'currentOrders' => _badgeTab('Current Orders', current.length, _blue),
                  'completedOrders' => _badgeTab('Completed Orders', completed.length, _green),
                  'rateNegotiations' => Tab(
                    child: FutureBuilder<Json>(
                      future: _negotiations,
                      builder: (_, snap) => _badgeLabel(
                        'Rate Negotiations',
                        numOr(asJson(snap.data?['counts']), const ['total']).toInt(),
                        c.action,
                      ),
                    ),
                  ),
                  _ => _badgeTab('Ratings & Reviews', reviews.length, c.action),
                },
            ],
          ),
        ),
        body: TabBarView(
          children: [
            for (final t in tabs)
              switch (t) {
                'overview' => _Overview(
                  vendor: v,
                  status: status,
                  totalAssigned: totalAssigned,
                  totalCompleted: totalCompleted,
                  onRefresh: _load,
                  onAccept: () => _after(acceptApplication(context, record, fromDetail: true)),
                  onDecline: () => _after(declineApplication(context, record, fromDetail: true)),
                ),
                'currentOrders' => _OrdersTab(
                  orders: current,
                  loading: _ordersLoading && o == null,
                  description:
                      'Active orders currently assigned to ${str(v, const ['companyName'])} for procurement, '
                      'packing, or dispatch fulfilment.',
                  empty: 'No active / assigned orders for this vendor right now.',
                  onRefresh: _load,
                ),
                'completedOrders' => _OrdersTab(
                  orders: completed,
                  loading: _ordersLoading && o == null,
                  description:
                      'History of successfully fulfilled and delivered orders handled by '
                      '${str(v, const ['companyName'])}.',
                  empty: 'No completed orders recorded for this vendor yet.',
                  onRefresh: _load,
                ),
                'rateNegotiations' => _NegotiationsTab(future: _negotiations, onRefresh: _load),
                _ => _ReviewsTab(
                  vendor: v,
                  canRate: access.canRate,
                  onRefresh: _load,
                  onRate: () => _after(rateVendorFlow(context, vendor: record)),
                ),
              },
          ],
        ),
      ),
    );
  }

  Widget _badgeTab(String text, int count, Color color) => Tab(child: _badgeLabel(text, count, color));

  Widget _badgeLabel(String text, int count, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(text),
      if (count > 0) ...[const SizedBox(width: 6), Badge(backgroundColor: color, label: Text('$count'))],
    ],
  );
}

/// c4e status tag (je).
Widget vendorDetailStatusTag(String status) => switch (status) {
  'active' || 'accepted' => const Pill('Active', color: _green),
  'blocked' => const Pill('Blocked', color: _red),
  'warning' => const Pill('Warning', color: _amber),
  'pending' => const Pill('Pending', color: _blue),
  _ => Pill(status.isEmpty ? 'Inactive' : status, color: const Color(0xFF64748B)),
};

// ─── Overview ────────────────────────────────────────────────────────────────

class _Overview extends StatelessWidget {
  const _Overview({
    required this.vendor,
    required this.status,
    required this.totalAssigned,
    required this.totalCompleted,
    required this.onRefresh,
    required this.onAccept,
    required this.onDecline,
  });
  final Json vendor;
  final String status;
  final num totalAssigned;
  final num totalCompleted;
  final Future<void> Function() onRefresh;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vendor;
    final block = asJson(v['blockDetails']);
    final branches = vendorBranchAddresses(v);
    void goTo(int i) => DefaultTabController.of(context).animateTo(i);
    final gst = str(v, const ['gstin', 'gstNumber']).toUpperCase();
    final address = str(v, const ['address']);
    final reference = str(v, const ['reference']);
    final login = v['hasLoginAccess'] == true;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          if (status == 'pending') ...[
            NoticeBanner(
              icon: Icons.warning_amber_rounded,
              color: _orange,
              title: 'Online Vendor Application — Pending Approval',
              message:
                  'This vendor registered online via the website portal. Please review their company profile, '
                  'attached documents, and vehicle fleet.',
              actions: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _green),
                  onPressed: onAccept,
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                  label: const Text('Accept & Activate'),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                  onPressed: onDecline,
                  child: const Text('Decline Application'),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (status == 'blocked') ...[
            NoticeBanner(
              icon: Icons.block_rounded,
              color: c.danger,
              title: 'This Vendor is Blocked',
              message: str(block, const ['reason']).isNotEmpty
                  ? 'Reason: ${str(block, const ['reason'])}. Remarks: ${str(block, const ['remarks'], 'None')}'
                  : 'Vendor is restricted from dispatches and purchase allocations.',
            ),
            const SizedBox(height: 12),
          ],
          _Header(vendor: v, status: status),
          const SizedBox(height: 12),
          _Grid(
            children: [
              CrmKpi(
                label: 'Assigned Orders',
                value: Fmt.number(totalAssigned),
                caption: 'Active dispatch orders',
                icon: Icons.local_shipping_outlined,
                color: _blue,
                onTap: () => goTo(1),
              ),
              CrmKpi(
                label: 'Completed Orders',
                value: Fmt.number(totalCompleted),
                caption: 'Successfully delivered',
                icon: Icons.check_circle_outline_rounded,
                color: _green,
                onTap: () => goTo(2),
              ),
              CrmKpi(
                label: 'Credit Limit',
                value: _rupees(v, const ['creditLimit']),
                caption:
                    '${Fmt.number(numOr(v, const ['creditDays']))} days | '
                    'Comm: ${Fmt.number(numOr(v, const ['commission']))}%',
                icon: Icons.account_balance_wallet_outlined,
                color: _purple,
              ),
              CrmKpi(
                label: 'Internal Staff Rating',
                value: '${numOr(v, const ['rpcEmployeeRating']).toStringAsFixed(1)} ★',
                caption: 'Customer: ${numOr(v, const ['customerRating']).toStringAsFixed(1)} ★',
                icon: Icons.star_outline_rounded,
                color: _orange,
              ),
            ],
          ),
          const SizedBox(height: 12),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Field('Vendor ID', text: str(v, const ['vendorCode'], '—')),
                _Field('Company Name', text: str(v, const ['companyName'], '—')),
                _Field('Vendor Name', text: str(v, const ['vendorName', 'contactPerson'], '—')),
                _Field(
                  'Vendor Category',
                  child: Pill(str(v, const ['vendorCategory', 'primaryCategory'], 'General'), color: _blue, dense: true),
                ),
                _Field('Vendor Type', child: Pill(str(v, const ['vendorType'], 'Distributor'), color: _orange, dense: true)),
                _Field(
                  'GST',
                  child: gst.isEmpty
                      ? const Pill('No', color: Color(0xFF64748B), dense: true)
                      : Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Pill('Yes', color: _green, dense: true),
                            Text(gst, style: AppFonts.mono(size: 12.5, color: c.textPrimary)),
                          ],
                        ),
                ),
                _Field('Status', child: vendorDetailStatusTag(status)),
                _Field(
                  'Credit Terms',
                  text: '${_rupees(v, const ['creditLimit'])} (${Fmt.number(numOr(v, const ['creditDays']))} Days)',
                ),
                _Field('Commission', text: '${Fmt.number(numOr(v, const ['commission']))}%'),
                _Field(
                  'Mobile Number 1',
                  text: str(v, const ['phone', 'mobileNumber'], '—'),
                  onTap: str(v, const ['phone']).isEmpty ? null : () => _launch('tel:${str(v, const ['phone'])}'),
                ),
                _Field(
                  'Mobile Number 2',
                  text: str(v, const ['alternatePhone'], '—'),
                  onTap: str(v, const ['alternatePhone']).isEmpty
                      ? null
                      : () => _launch('tel:${str(v, const ['alternatePhone'])}'),
                ),
                _Field(
                  'Email ID',
                  text: str(v, const ['email'], '—'),
                  onTap: str(v, const ['email']).isEmpty ? null : () => _launch('mailto:${str(v, const ['email'])}'),
                ),
                _Field('District', text: str(v, const ['district'], '—')),
                _Field('Taluk', text: str(v, const ['taluk'], '—')),
                _Field('Postal Code', child: Pill(str(v, const ['pincode', 'postalCode'], '—'), color: _cyan, dense: true)),
                _Field(
                  'Full Address',
                  text: address.isEmpty ? '—' : '$address, ${str(v, const ['state'], 'Tamil Nadu')}',
                ),
                _Field('Reference', child: reference.isEmpty ? null : Pill(reference, color: _green, dense: true)),
                _Field(
                  'Portal Login',
                  last: true,
                  child: login
                      ? const Pill('Enabled', color: _cyan, dense: true)
                      : const Pill('Disabled', color: Color(0xFF64748B), dense: true),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (branches.isNotEmpty)
            FormSection(
              title: 'Branch Addresses (${branches.length})',
              icon: Icons.location_on_outlined,
              children: [for (final (i, b) in branches.indexed) _BranchCard(index: i, branch: b)],
            ),
          _VehiclesSection(vehicles: vendorVehicles(v)),
          _SupplySection(rows: vendorSupplyRows(v)),
          _DocumentsSection(documents: asJsonList(v['documents'])),
          _StockPointsSection(points: vendorStockPoints(v)),
        ],
      ),
    );
  }
}

Future<void> _launch(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Two KPI cards per row.
class _Grid extends StatelessWidget {
  const _Grid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < children.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: children[i]),
            const SizedBox(width: 8),
            Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox.shrink()),
          ],
        ),
      ],
    ],
  );
}

/// One label / value line of the overview grid ('—' when there is no value).
class _Field extends StatelessWidget {
  const _Field(this.label, {this.text, this.child, this.onTap, this.last = false});
  final String label;
  final String? text;
  final Widget? child;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final value =
        child ??
        Text(
          text ?? '—',
          style: AppFonts.panel(
            size: 13,
            weight: FontWeight.w600,
            color: onTap != null ? c.action : c.textPrimary,
          ),
        );
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: c.borderSubtle)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 128,
              child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ),
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: value),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.vendor, required this.status});
  final Json vendor;
  final String status;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vendor;
    final name = str(v, const ['companyName']);
    final image = str(v, const ['image']);
    final rating = numOr(v, const ['rating']);
    final reviews = numOrNull(v, const ['totalRatings']) ?? 0;
    final reviewCount = reviews > 0 ? reviews : asJsonList(v['reviews']).length;
    final category = str(v, const ['vendorCategory']);
    final reference = str(v, const ['reference']);
    return PanelCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: _orange.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: image.isNotEmpty
                    ? AppNetworkImage(image, placeholderIcon: Icons.storefront_outlined)
                    : Center(
                        child: Text(
                          name.isEmpty ? 'V' : name[0].toUpperCase(),
                          style: AppFonts.panel(size: 22, weight: FontWeight.w800, color: _orange),
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.textPrimary)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        vendorDetailStatusTag(status),
                        if (v['hasLoginAccess'] == true)
                          const Pill('Panel Login Enabled', color: _cyan)
                        else
                          const Pill('Portal Login Disabled', color: Color(0xFF64748B)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (str(v, const ['vendorName']).isNotEmpty)
                MetaLine(Icons.person_outline_rounded, str(v, const ['vendorName'])),
              Pill(str(v, const ['vendorType'], 'General'), color: _orange, dense: true),
              if (category.isNotEmpty) Pill(category, color: _blue, dense: true),
              MetaLine(Icons.location_on_outlined, str(v, const ['district', 'city'], 'Tamil Nadu')),
              if (reference.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Ref: ', style: AppFonts.panel(size: 12, color: c.textMuted)),
                    Pill(reference, color: _green, dense: true),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _orange.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _orange.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text('Weighted Rating', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                ),
                Text(
                  rating.toStringAsFixed(1),
                  style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: c.textPrimary),
                ),
                const SizedBox(width: 6),
                StarRating(rating),
                const SizedBox(width: 6),
                Text('($reviewCount reviews)', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bordered card holding a title row and label / value lines.
class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.rows, this.highlight = false, this.extra});
  final Widget title;
  final List<(String, String)> rows;
  final bool highlight;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlight ? _orange.withValues(alpha: 0.05) : c.bgMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: highlight ? _orange.withValues(alpha: 0.35) : c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: 6),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 104,
                    child: Text(label, style: AppFonts.panel(size: 12, color: c.textMuted)),
                  ),
                  Expanded(
                    child: Text(value, style: AppFonts.panel(size: 12.5, color: c.textPrimary)),
                  ),
                ],
              ),
            ),
          ?extra,
        ],
      ),
    );
  }
}

Widget _titleRow(BuildContext context, String text, {Widget? tag}) {
  final c = context.panel;
  return Row(
    children: [
      Expanded(
        child: Text(text, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
      ),
      ?tag,
    ],
  );
}

class _BranchCard extends StatelessWidget {
  const _BranchCard({required this.index, required this.branch});
  final int index;
  final Json branch;

  @override
  Widget build(BuildContext context) {
    final e = branch;
    final pin = str(e, const ['pincode']);
    final place = [str(e, const ['taluk']), str(e, const ['district']), str(e, const ['state'])]
        .where((s) => s.isNotEmpty)
        .join(', ');
    final person = str(e, const ['contactPerson']);
    final phone = str(e, const ['contactPhone']);
    return _InfoCard(
      title: _titleRow(
        context,
        str(e, const ['title'], 'Branch #${index + 1}'),
        tag: const Pill('Branch Address', color: _orange, dense: true),
      ),
      rows: [
        ('Address', str(e, const ['address'], '—')),
        ('Location', '${place.isEmpty ? '—' : place} ${pin.isEmpty ? '' : '- $pin'}'.trim()),
        if (person.isNotEmpty || phone.isNotEmpty)
          ('Branch Contact', '${person.isEmpty ? '—' : person} ${phone.isEmpty ? '' : '($phone)'}'.trim()),
      ],
    );
  }
}

class _VehiclesSection extends StatelessWidget {
  const _VehiclesSection({required this.vehicles});
  final List<Json> vehicles;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FormSection(
      title: 'Vehicle Details (${vehicles.length})',
      icon: Icons.local_shipping_outlined,
      children: [
        if (vehicles.isEmpty)
          const InlineEmpty('No vehicle details recorded for this vendor.', icon: Icons.local_shipping_outlined),
        for (final (i, e) in vehicles.indexed)
          _InfoCard(
            title: Row(
              children: [
                Pill('Vehicle #${i + 1}', color: _orange, dense: true),
                const SizedBox(width: 8),
                if (str(e, const ['vehicleNumber']).isNotEmpty)
                  Expanded(
                    child: Text(
                      str(e, const ['vehicleNumber']),
                      style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  )
                else
                  const Spacer(),
                Text(str(e, const ['vehicleType'], 'Lorry'), style: AppFonts.panel(size: 12, color: c.textMuted)),
              ],
            ),
            rows: [
              ('Brand', str(e, const ['vehicleBrand'], '—')),
              ('Model', str(e, const ['vehicleModel'], '—')),
              ('Capacity', str(e, const ['vehicleCapacity'], '—')),
              (
                'Dimensions (L×D×W)',
                '${str(e, const ['vehicleLength'], '—')} × ${str(e, const ['vehicleDepth'], '—')} × '
                    '${str(e, const ['vehicleWidth'], '—')}',
              ),
            ],
            extra: _strings(e['vehicleImages']).isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final url in _strings(e['vehicleImages']))
                          InkWell(
                            onTap: url.startsWith('http') ? () => _launch(url) : null,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: AppNetworkImage(url, width: 64, height: 64),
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

class _SupplySection extends StatelessWidget {
  const _SupplySection({required this.rows});
  final List<Json> rows;

  static num _limit(Json e, String type) {
    final retail = numOr(e, const ['retailStockLimit']);
    final wholesale = numOr(e, const ['wholesaleStockLimit']);
    return type == 'retail' ? retail : (type == 'wholesale' ? wholesale : (retail > wholesale ? retail : wholesale));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final label = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.textSecondary);
    return FormSection(
      title: 'Supply Details & Customer Matching (${rows.length} ${rows.length == 1 ? 'Category' : 'Categories'})',
      icon: Icons.inventory_2_outlined,
      children: [
        if (rows.isEmpty)
          const InlineEmpty('No supply details recorded for this vendor.', icon: Icons.inventory_2_outlined),
        for (final e in rows)
          Builder(
            builder: (context) {
              final type = str(e, const ['supplyType'], 'wholesale');
              final subs = _strings(e['subcategories']);
              final products = _strings(e['productNames']);
              final single = str(e, const ['productName']);
              final stockPoint = str(e, const ['stockPoint']);
              final hasStock = e['stockQuantity'] != null;
              final limit = _limit(e, type);
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _orange.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _orange.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Pill(str(e, const ['category']), color: _orange, dense: true)),
                        const SizedBox(width: 6),
                        Pill(type, color: type == 'retail' ? _purple : _blue, dense: true),
                        const Spacer(),
                        Text(
                          subs.isNotEmpty ? '${subs.length} subcategories' : 'All subcategories',
                          style: AppFonts.panel(size: 11.5, color: c.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('Subcategories Supplied:', style: label),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: subs.isNotEmpty
                          ? [for (final s in subs) Pill(s, color: const Color(0xFF64748B), dense: true)]
                          : const [Pill('All subcategories included', color: Color(0xFF64748B), dense: true)],
                    ),
                    const Divider(height: 18),
                    Text('Products Supplied:', style: label),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: products.isNotEmpty
                          ? [for (final p in products) Pill(p, color: _orange, dense: true)]
                          : single.isNotEmpty
                          ? [Pill(single, color: _orange, dense: true)]
                          : const [Pill('All products included', color: Color(0xFF64748B), dense: true)],
                    ),
                    if (stockPoint.isNotEmpty || hasStock) ...[
                      const Divider(height: 18),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(stockPoint.isNotEmpty ? 'Stock Point: ' : 'Supply Mode: ', style: label),
                              stockPoint.isNotEmpty
                                  ? Pill(stockPoint, color: _cyan, dense: true)
                                  : Pill(
                                      type,
                                      color: type == 'retail' ? _purple : (type == 'both' ? _blue : _orange),
                                      dense: true,
                                    ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Vendor Stock: ', style: label),
                              Pill(Fmt.number(numOr(e, const ['stockQuantity'])), color: _green, dense: true),
                              if (limit > 0)
                                Text(
                                  ' (Min: ${Fmt.number(limit + 1)})',
                                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

class _DocumentsSection extends StatelessWidget {
  const _DocumentsSection({required this.documents});
  final List<Json> documents;

  static (String, Color, IconData) _kind(Json d) {
    final type = str(d, const ['fileType']).toLowerCase();
    final name = str(d, const ['name']).toLowerCase();
    if (type == 'pdf' || name.endsWith('.pdf')) return ('PDF', const Color(0xFFEF4444), Icons.picture_as_pdf_outlined);
    if (type == 'image' || RegExp(r'\.(jpg|jpeg|png|webp|gif|svg|avif)$').hasMatch(name)) {
      return ('IMG', const Color(0xFF3B82F6), Icons.image_outlined);
    }
    if (type == 'word' || RegExp(r'\.(doc|docx)$').hasMatch(name)) return ('DOC', _blue, Icons.description_outlined);
    if (type == 'excel' || RegExp(r'\.(xls|xlsx|csv)$').hasMatch(name)) {
      return ('XLS', _green, Icons.table_chart_outlined);
    }
    return ('FILE', _orange, Icons.insert_drive_file_outlined);
  }

  static String _size(num n) {
    if (n < 1024) return '${Fmt.number(n)} B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FormSection(
      title: 'Documents (${documents.length})',
      icon: Icons.folder_open_outlined,
      children: [
        if (documents.isEmpty)
          const InlineEmpty('No documents attached for this vendor.', icon: Icons.folder_off_outlined),
        for (final d in documents)
          Builder(
            builder: (context) {
              final (badge, color, icon) = _kind(d);
              final url = str(d, const ['url']);
              final size = numOr(d, const ['size']);
              final open = url.isEmpty ? null : () => _launch(url);
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.bgMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Row(
                  children: [
                    InkWell(
                      onTap: open,
                      child: Container(
                        width: 54,
                        height: 54,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: color.withValues(alpha: 0.3)),
                        ),
                        child: badge == 'IMG' && url.isNotEmpty
                            ? AppNetworkImage(url, placeholderIcon: icon)
                            : Icon(icon, color: color),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            children: [
                              Pill(badge, color: color, dense: true),
                              const Pill('S3', color: _green, dense: true),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            str(d, const ['name'], 'Vendor Document'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          Text(
                            [vendorDate(d['uploadedAt']), if (size > 0) _size(size)].join('  ·  '),
                            style: AppFonts.panel(size: 11.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                    TextButton(onPressed: open, child: const Text('View')),
                    IconButton(
                      tooltip: 'Download',
                      onPressed: open,
                      icon: Icon(Icons.download_rounded, color: c.action),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

class _StockPointsSection extends StatelessWidget {
  const _StockPointsSection({required this.points});
  final List<Json> points;

  @override
  Widget build(BuildContext context) {
    return FormSection(
      title: 'Stock Points & Loading Yards (${points.length})',
      icon: Icons.warehouse_outlined,
      children: [
        for (final (i, e) in points.indexed)
          Builder(
            builder: (context) {
              final taluk = str(e, const ['taluk']);
              final person = str(e, const ['contactPerson']);
              final phone = str(e, const ['contactPhone']);
              final primary = e['isPrimary'] == true;
              return _InfoCard(
                highlight: primary,
                title: _titleRow(
                  context,
                  str(e, const ['location'], 'Stock Point #${i + 1}'),
                  tag: primary ? const Pill('Primary Stock Point', color: _orange, dense: true) : null,
                ),
                rows: [
                  ('Address', str(e, const ['address'], '—')),
                  (
                    'Location',
                    '${taluk.isEmpty ? '' : '$taluk, '}${str(e, const ['district'], '—')}, '
                        '${str(e, const ['state'], 'Tamil Nadu')} - ${str(e, const ['pincode'], '—')}',
                  ),
                  if (person.isNotEmpty) ('Contact', '$person ${phone.isEmpty ? '' : '($phone)'}'.trim()),
                ],
              );
            },
          ),
      ],
    );
  }
}

// ─── Orders ──────────────────────────────────────────────────────────────────

class _OrdersTab extends StatelessWidget {
  const _OrdersTab({
    required this.orders,
    required this.loading,
    required this.description,
    required this.empty,
    required this.onRefresh,
  });
  final List<Json> orders;
  final bool loading;
  final String description;
  final String empty;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (loading && orders.isEmpty) return const LoadingView();
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Text(description, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          const SizedBox(height: 10),
          if (orders.isEmpty)
            InlineEmpty(empty, icon: Icons.receipt_long_outlined)
          else
            for (final o in orders) ...[_OrderCard(order: o), const SizedBox(height: 8)],
        ],
      ),
    );
  }
}

/// One row of the web's orders table (Order Number, Customer, Product /
/// Items, Delivery Location, Total Amount, Status, Order Date).
class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});
  final Json order;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order;
    final status = str(o, const ['status']);
    final so = str(o, const ['soNumber']);
    final phone = str(o, const ['customerPhone']);
    final items = asJsonList(o['items']);
    final orderDate = str(o, const ['orderDate']);
    return PanelCard(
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
                      str(o, const ['orderNumber']),
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (so.isNotEmpty) Text('SO: $so', style: AppFonts.panel(size: 11, color: c.textMuted)),
                  ],
                ),
              ),
              if (status.isNotEmpty)
                Pill(status, color: status == 'Delivered' || status == 'delivered' ? _green : _blue, dense: true),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            str(o, const ['customer']),
            style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
          ),
          if (phone.isNotEmpty) Text(phone, style: AppFonts.panel(size: 11, color: c.textMuted)),
          const SizedBox(height: 4),
          Text(
            str(o, const ['product']),
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: _orange),
          ),
          if (items.isNotEmpty)
            Text(
              items
                  .map(
                    (e) =>
                        '${str(e, const ['name'])} (${str(e, const ['quantity'], '1')} ${str(e, const ['unit'])})',
                  )
                  .join(', '),
              style: AppFonts.panel(size: 11, color: c.textMuted),
            ),
          const SizedBox(height: 4),
          MetaLine(Icons.location_on_outlined, str(o, const ['deliveryLocation'], '—')),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                _rupees(o, const ['totalAmount']),
                style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary),
              ),
              const Spacer(),
              Text(
                orderDate.isNotEmpty ? orderDate : vendorDate(o['createdAt']),
                style: AppFonts.panel(size: 11.5, color: c.textMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Rate negotiations ───────────────────────────────────────────────────────

/// The Rate Negotiations table filter: exact status match, then the search
/// over product, record, customer, negotiator and remarks.
List<Json> filterVendorNegotiations(List<Json> all, {String status = 'all', String query = ''}) {
  final q = query.trim().toLowerCase();
  return all.where((t) {
    if (status != 'all' && '${t['status'] ?? ''}' != status) return false;
    if (q.isEmpty) return true;
    return [
      'productName',
      'sourceNumber',
      'sourceType',
      'customerName',
      'negotiatedBy',
      'remarks',
    ].any((k) => '${t[k] ?? ''}'.toLowerCase().contains(q));
  }).toList();
}

class _NegotiationsTab extends StatefulWidget {
  const _NegotiationsTab({required this.future, required this.onRefresh});
  final Future<Json> future;
  final Future<void> Function() onRefresh;

  @override
  State<_NegotiationsTab> createState() => _NegotiationsTabState();
}

class _NegotiationsTabState extends State<_NegotiationsTab> {
  String _status = 'all';
  String _q = '';

  static String _rate(Json n, String key) => n[key] == null ? '—' : '₹${Fmt.number(numOr(n, [key]))}';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FutureBuilder<Json>(
      future: widget.future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const LoadingView();
        final data = snap.data ?? const <String, dynamic>{};
        final all = asJsonList(data['negotiations']);
        final counts = asJson(data['counts']);
        final rows = filterVendorNegotiations(all, status: _status, query: _q);
        final err = snap.error;
        return RefreshIndicator(
          onRefresh: widget.onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
            children: [
              _Grid(
                children: [
                  for (final (title, key, color) in [
                    ('Total Negotiations', 'total', c.textPrimary),
                    ('Accepted Negotiations', 'accepted', _green),
                    ('Pending Negotiations', 'pending', _amber),
                    ('Rejected Negotiations', 'rejected', _red),
                  ])
                    CrmKpi(
                      label: title,
                      value: Fmt.number(numOr(counts, [key])),
                      icon: Icons.handshake_outlined,
                      color: color,
                    ),
                ],
              ),
              if (err != null) ...[
                const SizedBox(height: 10),
                NoticeBanner(
                  icon: Icons.error_outline_rounded,
                  color: c.danger,
                  title: err is ApiException && err.message.isNotEmpty
                      ? err.message
                      : 'Failed to load this vendor’s rate negotiation history.',
                ),
              ],
              const SizedBox(height: 10),
              PanelSearchField(
                hint: 'Search product, record, customer, or remarks',
                onChanged: (v) => setState(() => _q = v),
              ),
              ChipFilterBar(
                options: const ['all', 'accepted', 'pending', 'rejected'],
                selected: _status,
                labelOf: (s) => s == 'all' ? 'All statuses' : Fmt.label(s),
                onSelected: (s) => setState(() => _status = s),
              ),
              if (rows.isEmpty)
                InlineEmpty(
                  all.isNotEmpty
                      ? 'No negotiations match the current filters.'
                      : 'No rate negotiation history found for this vendor.',
                  icon: Icons.handshake_outlined,
                )
              else
                for (final n in rows) ...[_negotiationCard(c, n), const SizedBox(height: 8)],
            ],
          ),
        );
      },
    );
  }

  Widget _negotiationCard(PanelColors c, Json n) {
    final status = str(n, const ['status'], 'pending').toLowerCase();
    final color = status == 'accepted' ? _green : (status == 'rejected' ? _red : _amber);
    Widget cell(String label, String value, {bool strong = false}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 10.5, color: c.textMuted)),
          Text(
            value,
            style: AppFonts.panel(
              size: 13,
              weight: strong ? FontWeight.w800 : FontWeight.w600,
              color: strong && value != '—' ? _green : c.textPrimary,
            ),
          ),
        ],
      ),
    );
    return PanelCard(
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
                      str(n, const ['productName'], '—'),
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      '${str(n, const ['sourceType'])} · ${str(n, const ['sourceNumber'], '—')}',
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Pill(status.isEmpty ? '' : status[0].toUpperCase() + status.substring(1), color: color, dense: true),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              cell('Original Vendor Rate', _rate(n, 'originalVendorRate')),
              cell('Proposed Rate', _rate(n, 'proposedRate')),
              cell('Final Negotiated Rate', _rate(n, 'finalNegotiatedRate'), strong: true),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              cell('Negotiation Date', vendorDate(n['negotiationDate'])),
              cell('Negotiated By', str(n, const ['negotiatedBy'], '—')),
            ],
          ),
          const SizedBox(height: 6),
          MetaLine(Icons.notes_rounded, 'Remarks: ${str(n, const ['remarks'], '—')}', maxLines: 3),
        ],
      ),
    );
  }
}

// ─── Ratings & Reviews ───────────────────────────────────────────────────────

class _ReviewsTab extends StatelessWidget {
  const _ReviewsTab({required this.vendor, required this.canRate, required this.onRefresh, required this.onRate});
  final Json vendor;
  final bool canRate;
  final Future<void> Function() onRefresh;
  final VoidCallback onRate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vendor;
    final rating = numOr(v, const ['rating']);
    final reviews = asJsonList(v['reviews']);
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted))),
          Text(value, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary)),
        ],
      ),
    );
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          PanelCard(
            child: Column(
              children: [
                Text('Overall Quality Score', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                Text(
                  rating.toStringAsFixed(1),
                  style: AppFonts.panel(size: 34, weight: FontWeight.w800, color: c.textPrimary),
                ),
                StarRating(rating, size: 18),
                const SizedBox(height: 4),
                Text(
                  'Weighted: 40% RPC Employee + 60% Customer Reviews',
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
                const Divider(height: 20),
                line('RPC Internal Rating:', '${numOr(v, const ['rpcEmployeeRating']).toStringAsFixed(1)} ★'),
                line('Customer Rating:', '${numOr(v, const ['customerRating']).toStringAsFixed(1)} ★'),
                line('Total Reviews:', '${reviews.length}'),
                if (canRate) ...[
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: c.action, minimumSize: const Size.fromHeight(44)),
                    onPressed: onRate,
                    icon: const Icon(Icons.rate_review_outlined),
                    label: const Text('Record Review'),
                  ),
                ],
              ],
            ),
          ),
          const PanelSectionTitle('Verified Review Audit Log'),
          if (reviews.isEmpty)
            const InlineEmpty('No reviews recorded for this vendor yet.', icon: Icons.star_outline_rounded)
          else
            for (final r in reviews) ...[_reviewCard(c, r), const SizedBox(height: 8)],
        ],
      ),
    );
  }

  Widget _reviewCard(PanelColors c, Json r) {
    final rpc = r['ratingSource'] == 'rpc_employee';
    final score = numOrNull(r, const ['rating']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill(rpc ? 'RPC Quality Team' : 'Customer Review', color: rpc ? _blue : _green, dense: true),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  str(r, const ['reviewer.name', 'customerName'], 'Auditor'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              StarRating(score == null || score == 0 ? 5 : score),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '"${str(r, const ['comment'])}"',
            style: AppFonts.panel(size: 13, color: c.textSecondary, height: 1.4),
          ),
          if (str(r, const ['createdAt']).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(vendorDate(r['createdAt']), style: AppFonts.panel(size: 11, color: c.textMuted)),
          ],
        ],
      ),
    );
  }
}
