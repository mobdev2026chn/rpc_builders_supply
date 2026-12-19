import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../orders/orders_repository.dart';
import '../staff_nav.dart';
import '../widgets/date_preset_filter.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'module_kit.dart';
import 'vendor_models.dart';
import 'vendor_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Vendor dashboard — the deployed web page, section for section (the same
// component the web shows for "Vendor Management" in the dashboard picker):
// date filter (default Today), five vendor KPIs, status distribution, current
// vendor orders, vendors summary (8 a page) and the two quick links. Nothing
// else: the data is GET /vendors and GET /orders, filtered the web's way.
// ═══════════════════════════════════════════════════════════════════════════

String _lower(dynamic v) => v == null ? '' : '$v'.trim().toLowerCase();

/// A person reference the way the web's staffScope compares one: a populated
/// user's name or email, else the value itself, lower-cased.
String _personKey(dynamic v) =>
    v is Map ? str(asJson(v), const ['fullName', 'name', 'email']).toLowerCase() : _lower(v);

/// The web dashboard's vendor visibility rule: super admins and staff logins
/// see every vendor; a vendor login sees its own record and the vendors
/// assigned to it, directly or through a user it has Other Access to.
bool vendorVisibleTo(Json vendor, Json? user, {required bool isSuperAdmin}) {
  if (isSuperAdmin) return true;
  if (user == null) return false;
  final userId = str(user, const ['_id', 'id']);
  final name = str(user, const ['fullName', 'name']).toLowerCase();
  final email = str(user, const ['email']).toLowerCase();
  final ownVendorId = idOf(user['vendorId']);
  final vendorEmail = str(vendor, const ['email']).toLowerCase();
  if (ownVendorId.isNotEmpty && str(vendor, const ['_id', 'id']) == ownVendorId) return true;
  if (userId.isNotEmpty && idOf(vendor['userId']) == userId) return true;
  if (email.isNotEmpty && vendorEmail.isNotEmpty && email == vendorEmail) return true;
  final vendorLogin =
      user['userType'] == 'vendor' ||
      ownVendorId.isNotEmpty ||
      '${user['designation'] ?? ''}'.toLowerCase() == 'vendor';
  if (!vendorLogin) return true;
  final assignedUserId = idOf(vendor['assignedToUser']);
  if (assignedUserId.isNotEmpty && userId.isNotEmpty && assignedUserId == userId) return true;
  final assignedTo = _lower(vendor['assignedTo']);
  if (assignedTo.isNotEmpty && (assignedTo == name || assignedTo == email)) return true;
  return _otherAccessMatch(vendor, user, userId);
}

/// staffScope's Other Access check: the vendor's assigned staff include a user
/// the signed-in user was granted Other Access to.
bool _otherAccessMatch(Json vendor, Json user, String userId) {
  final list = user['otherAccessUsers'];
  final people = [
    if (list is List)
      for (final p in list)
        if (p is Map && str(asJson(p), const ['_id', 'id']) != userId) asJson(p),
  ];
  final ids = {for (final p in people) str(p, const ['_id', 'id'])}..remove('');
  final names = {for (final p in people) str(p, const ['fullName', 'name']).toLowerCase()}..remove('');
  final emails = {for (final p in people) str(p, const ['email']).toLowerCase()}..remove('');
  if (ids.isEmpty && names.isEmpty) return false;
  for (final field in const ['assignedToUser', 'assignedUsers']) {
    final v = vendor[field];
    for (final e in v is List ? v : [v]) {
      if (ids.contains(idOf(e))) return true;
    }
  }
  final assignedTo = _personKey(vendor['assignedTo']);
  return assignedTo.isNotEmpty && (names.contains(assignedTo) || emails.contains(assignedTo));
}

/// The web summary's status tag (label, colour) for a lower-cased status;
/// any other status shows as it is, in grey.
(String, Color) vendorStatusTag(String status, PanelColors c) => switch (status) {
  'active' || 'accepted' => ('Active', c.success),
  'inactive' => ('Inactive', c.textMuted),
  'blocked' => ('Blocked', c.danger),
  'pending' => ('Pending', c.info),
  'warning' => ('Warning', c.warning),
  _ => (status.isEmpty ? 'Active' : status, c.textMuted),
};

/// An order row of the web's "Current Vendor Orders" table, mapped the way
/// the web dashboard maps GET /orders.
class VendorOrderRow {
  VendorOrderRow(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get orderNumber {
    final n = str(raw, const ['orderNumber', 'soNumber', 'orderNo']);
    if (n.isNotEmpty) return n;
    final tail = id.length > 6 ? id.substring(id.length - 6) : id;
    return 'SO-${tail.toUpperCase()}';
  }

  /// deliveryVendor, else vendorName, else the assigned vendor's company name.
  String get vendorName {
    final direct = str(raw, const ['deliveryVendor', 'vendorName']);
    if (direct.isNotEmpty) return direct;
    final assigned = raw['assignedVendor'];
    return assigned is Map ? str(asJson(assigned), const ['companyName']) : str(raw, const ['assignedVendor']);
  }

  String get vendorId => str(raw, const ['deliveryVendorId', 'vendorId']);
  String get customer => str(raw, const ['customer', 'customerName'], '—');

  /// The first non-zero of totalAmount, sellingPrice, amount.
  num get amount {
    for (final k in const ['totalAmount', 'sellingPrice', 'amount']) {
      final n = numOrNull(raw, [k]);
      if (n != null && n != 0) return n;
    }
    return 0;
  }

  String get status => str(raw, const ['status'], 'Pending');
  DateTime? get date => dateOrNull(raw, const ['orderDate', 'createdAt', 'date']);

  /// Has a vendor: delivery vendor, vendor name / id or vendor quotations.
  bool get hasVendor =>
      vendorName.isNotEmpty || vendorId.isNotEmpty || asJsonList(raw['vendorQuotations']).isNotEmpty;

  bool get isOpen {
    final s = status.toLowerCase();
    return s != 'delivered' && s != 'cancelled';
  }
}

/// The dashboard figures for one date range — the web's useMemo chain.
class VendorDashboardStats {
  VendorDashboardStats({
    required List<VendorRecord> vendors,
    required List<Json> orders,
    required DatePresetValue range,
    required bool isSuperAdmin,
    Json? user,
  }) {
    final visible = vendors.where((v) => vendorVisibleTo(v.raw, user, isSuperAdmin: isSuperAdmin)).toList();
    this.vendors = visible.where((v) => range.contains(createdOf(v))).toList();
    final ids = {for (final v in visible) v.id};
    final names = {
      for (final v in visible)
        if (str(v.raw, const ['companyName', 'name']).isNotEmpty)
          str(v.raw, const ['companyName', 'name']).toLowerCase(),
    };
    vendorOrders = orders.map(VendorOrderRow.new).where((o) {
      if (!range.contains(o.date) || !o.hasVendor) return false;
      return isSuperAdmin ||
          (o.vendorId.isNotEmpty && ids.contains(o.vendorId)) ||
          (o.vendorName.isNotEmpty && names.contains(o.vendorName.toLowerCase()));
    }).toList();
    currentOrders = vendorOrders.where((o) => o.isOpen).toList();
  }

  /// The visible vendors created (else updated) in the range.
  late final List<VendorRecord> vendors;
  late final List<VendorOrderRow> vendorOrders;
  late final List<VendorOrderRow> currentOrders;

  static DateTime? createdOf(VendorRecord v) => dateOrNull(v.raw, const ['createdAt', 'updatedAt']);

  /// companyName, else name, else "Vendor".
  static String nameOf(VendorRecord v) => str(v.raw, const ['companyName', 'name'], 'Vendor');

  int _count(bool Function(String status) test) => vendors.where((v) => test(v.status)).length;
  int get total => vendors.length;
  int get active => _count((s) => s == 'active' || s == 'accepted');
  int get inactive => _count((s) => s == 'inactive');
  int get blocked => _count((s) => s == 'blocked');
  int get pending => _count((s) => s == 'pending');
}

class VendorDashboardScreen extends StatefulWidget {
  const VendorDashboardScreen({super.key});

  @override
  State<VendorDashboardScreen> createState() => _VendorDashboardScreenState();
}

class _VendorDashboardScreenState extends State<VendorDashboardScreen> {
  late final VendorRepository _repo = VendorRepository.of(context);

  /// The web's Vendors Summary table page size.
  static const _pageSize = 8;

  List<VendorRecord>? _vendors;
  List<Json> _orders = const [];
  Object? _error;
  bool _loading = true;
  DatePresetValue _range = DatePresetValue.today;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait<Object>([
        _repo.vendors(),
        OrdersRepository.of(context).orders().catchError((_) => <Order>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<VendorRecord>;
        _orders = [for (final o in results[1] as List<Order>) o.raw];
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_vendors == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSuperAdmin = staffPermissions(context).isSuperAdmin;
    final user = context.watch<AuthController>().user;
    return RequireAccess(
      module: ModuleKeys.vendors,
      submodule: 'vendor-dashboard',
      title: 'Vendor Dashboard',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context)
            ? null
            : AppBar(title: const LiveTitle(Text('Vendor Dashboard')), flexibleSpace: const AppBarSkyline()),
        body: _vendors == null
            ? (_loading
                  ? const LoadingView(message: 'Loading vendor dashboard...')
                  : MessageView.error(_error ?? 'Error', onRetry: _load))
            : RefreshIndicator(onRefresh: _load, child: _content(isSuperAdmin, user?.raw)),
      ),
    );
  }

  Widget _content(bool isSuperAdmin, Json? user) {
    final c = context.panel;
    final stats = VendorDashboardStats(
      vendors: _vendors!,
      orders: _orders,
      range: _range,
      isSuperAdmin: isSuperAdmin,
      user: user,
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Text(
          'Overview of total vendors, active/inactive/blocked status, and current vendor orders.',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: DatePresetButton(
            value: _range,
            onChanged: (v) => setState(() {
              _range = v;
              _page = 0;
            }),
          ),
        ),
        const SizedBox(height: 12),
        _kpis(stats),
        const SizedBox(height: 12),
        _statusSection(stats),
        _ordersSection(stats),
        _summarySection(stats),
        const SizedBox(height: 8),
        _quickLink(
          icon: Icons.storefront_outlined,
          color: const Color(0xFFEA580C),
          title: 'Vendors Directory',
          subtitle: 'Manage partner network, status, and vendor profiles',
          route: '/staff/vendors',
        ),
        const SizedBox(height: 8),
        _quickLink(
          icon: Icons.assignment_turned_in_outlined,
          color: const Color(0xFF163B8A),
          title: 'Vendor Applications',
          subtitle: 'Review website supplier registration requests',
          route: '/staff/vendors?tab=applications',
        ),
      ],
    );
  }

  Widget _kpis(VendorDashboardStats s) {
    final c = context.panel;
    void open() => context.push('/staff/vendors');
    final tiles = [
      CrmKpi(
        label: 'Total Vendors',
        value: '${s.total}',
        caption: 'Registered vendors',
        icon: Icons.storefront_outlined,
        color: c.action,
        onTap: open,
      ),
      CrmKpi(
        label: 'Active Vendors',
        value: '${s.active}',
        caption: 'Approved & active',
        icon: Icons.check_circle_outline_rounded,
        color: c.success,
        onTap: open,
      ),
      CrmKpi(
        label: 'Inactive Vendors',
        value: '${s.inactive}',
        caption: 'Currently inactive',
        icon: Icons.pause_circle_outline_rounded,
        color: c.info,
        onTap: open,
      ),
      CrmKpi(
        label: 'Blocked Vendors',
        value: '${s.blocked}',
        caption: 'Restricted vendors',
        icon: Icons.block_rounded,
        color: s.blocked > 0 ? c.danger : const Color(0xFF8B5CF6),
        onTap: open,
      ),
      CrmKpi(
        label: 'Current Vendor Orders',
        value: '${s.currentOrders.length}',
        caption: '${s.vendorOrders.length} total vendor orders',
        icon: Icons.local_shipping_outlined,
        color: const Color(0xFF0891B2),
        onTap: () => context.push('/staff/orders'),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final w = (box.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < tiles.length; i++)
              SizedBox(width: i == tiles.length - 1 && tiles.length.isOdd ? box.maxWidth : w, child: tiles[i]),
          ],
        );
      },
    );
  }

  Widget _statusSection(VendorDashboardStats s) {
    final slices = [
      ChartSlice('Active', s.active, const Color(0xFF10B981)),
      ChartSlice('Inactive', s.inactive, const Color(0xFF64748B)),
      ChartSlice('Blocked', s.blocked, const Color(0xFFEF4444)),
      ChartSlice('Pending', s.pending, const Color(0xFF3B82F6)),
    ].where((x) => x.value > 0).toList();
    return FormSection(
      title: 'Vendor Status Distribution',
      icon: Icons.donut_large_rounded,
      children: [
        if (slices.isEmpty)
          const InlineEmpty('No vendors found in selected date range', icon: Icons.storefront_outlined)
        else
          // The web pie has no centre figure: its legend and tooltips carry the counts.
          DonutChart(slices: slices, centerValue: ''),
      ],
    );
  }

  Widget _ordersSection(VendorDashboardStats s) {
    final c = context.panel;
    final rows = s.currentOrders.take(6).toList();
    return FormSection(
      title: 'Current Vendor Orders',
      icon: Icons.local_shipping_outlined,
      trailing: TextButton(onPressed: () => context.push('/staff/orders'), child: const Text('View Orders')),
      spacing: 8,
      children: [
        if (rows.isEmpty)
          const InlineEmpty('No active vendor orders in selected date range', icon: Icons.local_shipping_outlined),
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, color: c.borderSubtle),
          InkWell(
            onTap: rows[i].id.isEmpty ? null : () => context.push('/staff/orders/${rows[i].id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rows[i].orderNumber,
                          style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.action),
                        ),
                        const SizedBox(height: 2),
                        MetaLine(
                          Icons.storefront_outlined,
                          rows[i].vendorName.isNotEmpty ? rows[i].vendorName : 'Assigned',
                        ),
                        MetaLine(Icons.person_outline_rounded, rows[i].customer),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '₹${Fmt.number(rows[i].amount)}',
                        style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Pill(rows[i].status, color: c.info, dense: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _summarySection(VendorDashboardStats s) {
    final c = context.panel;
    final pages = (s.vendors.length / _pageSize).ceil();
    final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
    final shown = s.vendors.skip(page * _pageSize).take(_pageSize).toList();
    return FormSection(
      title: 'Vendors Summary',
      icon: Icons.list_alt_rounded,
      trailing: TextButton(onPressed: () => context.push('/staff/vendors'), child: const Text('Manage Vendors')),
      spacing: 8,
      children: [
        if (shown.isEmpty) const InlineEmpty('No vendors found in selected date range', icon: Icons.storefront_outlined),
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) Divider(height: 1, color: c.borderSubtle),
          _summaryRow(shown[i]),
        ],
        // Like the web table: pages of 8, no pager when everything fits on one.
        if (pages > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Previous page',
                visualDensity: VisualDensity.compact,
                onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                '${page + 1} / $pages',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
              ),
              IconButton(
                tooltip: 'Next page',
                visualDensity: VisualDensity.compact,
                onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
      ],
    );
  }

  /// One row of the web's Vendors Summary table: Vendor Name (and type),
  /// Contact, Location, Status and Created.
  Widget _summaryRow(VendorRecord v) {
    final c = context.panel;
    final name = VendorDashboardStats.nameOf(v);
    final initials = (name.length > 2 ? name.substring(0, 2) : name).toUpperCase();
    final orange = c.isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
    final type = str(v.raw, const ['vendorType']);
    final phone = str(v.raw, const ['phone']);
    final email = str(v.raw, const ['email']);
    final place = [
      str(v.raw, const ['district', 'city']),
      str(v.raw, const ['state']),
    ].where((x) => x.isNotEmpty).join(', ');
    final (statusLabel, statusColor) = vendorStatusTag(v.status, c);
    return InkWell(
      onTap: () => context.push('/staff/vendors/${v.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.isDark ? const Color(0x29EA580C) : const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.isDark ? const Color(0x61EA580C) : const Color(0xFFFED7AA)),
              ),
              child: Text(initials, style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: orange)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Pill(statusLabel, color: statusColor, dense: true),
                    ],
                  ),
                  if (type.isNotEmpty) Text(type, style: AppFonts.panel(size: 11, color: c.textMuted)),
                  const SizedBox(height: 2),
                  if (phone.isNotEmpty) MetaLine(RpcIcons.call, phone),
                  if (email.isNotEmpty)
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 11, color: c.textMuted),
                    ),
                  if (phone.isEmpty && email.isEmpty) MetaLine(RpcIcons.call, '—'),
                  MetaLine(Icons.location_on_outlined, place.isEmpty ? '—' : place),
                  MetaLine(Icons.event_outlined, 'Created ${Fmt.date(v.createdAt)}'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickLink({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required String route,
  }) {
    final c = context.panel;
    return PanelCard(
      onTap: () => context.push(route),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
                Text(subtitle, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.textSubtle),
        ],
      ),
    );
  }
}
