import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmAction, CrmActionBar, showCrmImport, showDeletedHistory;
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'module_kit.dart';
import 'vendor_actions.dart';
import 'vendor_assignment_screen.dart';
import 'vendor_data_tools.dart';
import 'vendor_directory.dart';
import 'vendor_models.dart';
import 'vendor_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Vendor Management — web d5: Vendors (directory), Vendor Assignment and
// Vendor Applications tabs. The ratings / categories / types routes of the
// web redirect here.
// ═══════════════════════════════════════════════════════════════════════════

final _pinRe = RegExp(r'^\d{6}$');

/// The filters behind the filter button (the status select stays on screen).
class _VendorFilters {
  String type = 'all';
  String gst = 'all';
  String category = 'all';
  String district = 'all';
  String pincode = '';
  num radiusKm = 0;

  /// Set by the sheet's Reset, which also clears the status select (web Reset).
  bool reset = false;

  bool get radiusActive => _pinRe.hasMatch(pincode) && radiusKm > 0;
  int get count => [
    type != 'all',
    gst != 'all',
    category != 'all',
    district != 'all',
    pincode.isNotEmpty,
  ].where((b) => b).length;

  _VendorFilters copy() => _VendorFilters()
    ..type = type
    ..gst = gst
    ..category = category
    ..district = district
    ..pincode = pincode
    ..radiusKm = radiusKm;
}

class VendorsScreen extends StatefulWidget {
  const VendorsScreen({super.key, this.initialTab = 'vendors'});

  /// vendors | assignments | applications
  final String initialTab;

  @override
  State<VendorsScreen> createState() => _VendorsScreenState();
}

class _VendorsScreenState extends State<VendorsScreen> {
  List<VendorRecord>? _all;
  Object? _error;
  Object? _searchError;
  bool _loading = true;
  String _query = '';
  String _appQuery = '';
  String _status = 'all';
  var _filters = _VendorFilters();
  List<String> _types = const [];
  List<String> _categories = const [];
  late String _tab = widget.initialTab;

  /// The web's Status select: All Status / Active / Inactive / Blocked / Pending.
  static const _statusChips = ['all', 'active', 'inactive', 'blocked', 'pending'];

  @override
  void initState() {
    super.initState();
    _reload();
    _loadTypes();
    _loadCategories();
  }

  /// "All Vendor Types": every vendor type from the master (its vendorType).
  Future<void> _loadTypes() async {
    try {
      final types = await VendorRepository.of(context).types();
      if (!mounted) return;
      setState(
        () => _types = types
            .map((t) => str(t.raw, const ['vendorType', 'name', 'type']))
            .where((n) => n.isNotEmpty)
            .toSet()
            .toList(),
      );
    } catch (_) {
      // The select stays on "All Vendor Types".
    }
  }

  /// "All Categories": the vendor category master (name || category).
  Future<void> _loadCategories() async {
    try {
      final cats = await VendorRepository.of(context).categories();
      if (!mounted) return;
      setState(
        () => _categories = cats
            .map((c) => str(c.raw, const ['name', 'category']))
            .where((n) => n.isNotEmpty)
            .toSet()
            .toList(),
      );
    } catch (_) {
      // The select stays on "All Categories".
    }
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final f = _filters;
      final data = await VendorRepository.of(
        context,
      ).vendors(pincode: f.radiusActive ? f.pincode : null, radiusKm: f.radiusActive ? f.radiusKm : null);
      if (!mounted) return;
      setState(() {
        _all = data;
        _error = null;
        _searchError = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_filters.radiusActive) {
        setState(() => _searchError = e);
      } else if (_all != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Json? get _userRaw => context.read<AuthController>().user?.raw;

  VendorDirectoryFilter get _directoryFilter => VendorDirectoryFilter(
    status: _status,
    type: _filters.type,
    gst: _filters.gst,
    category: _filters.category,
    district: _filters.district,
    search: _query,
  );

  List<VendorRecord> _rows(VendorAccess access) => vendorDirectoryRows<VendorRecord>(
    _all ?? const [],
    (v) => v.raw,
    _directoryFilter,
    vendorLogin: access.isVendorUser,
    user: _userRaw,
  );

  List<VendorRecord> _applications(VendorAccess access) => vendorApplicationRows<VendorRecord>(
    _all ?? const [],
    (v) => v.raw,
    _appQuery,
    vendorLogin: access.isVendorUser,
    user: _userRaw,
  );

  Future<void> _export(VendorAccess access) async {
    final format = await pickExportFormat(context);
    if (format == null || !mounted) return;
    await exportVendors(
      context,
      repo: VendorRepository.of(context),
      format: format,
      local: _rows(access),
      gst: _filters.gst,
    );
  }

  Future<void> _import() async {
    final imported = await showCrmImport(context, vendorImportSpec(VendorRepository.of(context)));
    if (imported) _reload();
  }

  Future<void> _openFilters() async {
    final result = await showPanelSheet<_VendorFilters>(
      context,
      title: 'Filter vendors',
      builder: (_) => _FilterSheet(initial: _filters.copy(), types: _types, categories: _categories),
    );
    if (result == null || !mounted) return;
    final radiusChanged =
        result.radiusActive != _filters.radiusActive ||
        (result.radiusActive && (result.pincode != _filters.pincode || result.radiusKm != _filters.radiusKm));
    setState(() {
      if (result.reset) _status = 'all';
      _filters = result..reset = false;
    });
    if (radiusChanged) _reload();
  }

  Future<void> _open(VendorRecord v) async {
    final changed = await context.push<bool>('/staff/vendors/${v.id}');
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final access = VendorAccess.of(p, context.watch<AuthController>().user);
    final tabs = [
      if (access.canViewList) 'vendors',
      if (access.canViewAssignments) 'assignments',
      if (access.canViewApplications) 'applications',
    ];
    return RequireAccess(
      module: ModuleKeys.vendors,
      submodule: 'vendors-list',
      title: 'Vendor Management',
      // Without any tab permission the web page renders no tabs at all.
      child: tabs.isEmpty
          ? Scaffold(appBar: AppBar(
            title: const LiveTitle(Text('Vendor Management')),
            flexibleSpace: const AppBarSkyline(),
          ))
          : DefaultTabController(
              key: ValueKey(tabs.join('|')),
              length: tabs.length,
              initialIndex: tabs.contains(_tab) ? tabs.indexOf(_tab) : 0,
              child: Builder(
                builder: (context) {
                  final controller = DefaultTabController.of(context);
                  return AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      _tab = tabs[controller.index];
                      return _scaffold(access, tabs);
                    },
                  );
                },
              ),
            ),
    );
  }

  Widget _scaffold(VendorAccess access, List<String> tabs) {
    final c = context.panel;
    final total = (_all ?? const []).length;
    final pending = _all == null ? 0 : _applications(access).length;
    Widget tabLabel(String text, int count) => Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Badge(backgroundColor: c.action, label: Text(count > 999 ? '999+' : '$count')),
          ],
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const LiveTitle(Text('Vendor Management')),
flexibleSpace: const AppBarSkyline(),
        bottom: TabBar(
          isScrollable: tabs.length > 2,
          tabAlignment: tabs.length > 2 ? TabAlignment.start : null,
          labelColor: c.action,
          indicatorColor: c.action,
          unselectedLabelColor: c.textMuted,
          tabs: [
            for (final t in tabs)
              switch (t) {
                'vendors' => tabLabel('Vendors', total),
                'assignments' => const Tab(text: 'Vendor Assignment'),
                _ => tabLabel('Vendor Applications', pending),
              },
          ],
        ),
      ),
      floatingActionButton: access.canCreate && _tab == 'vendors'
          ? FloatingActionButton.extended(
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              onPressed: () async {
                final created = await context.push<bool>('/staff/vendors/new');
                if (created == true) _reload();
              },
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('Add Vendor'),
            )
          : null,
      body: Column(
        children: [
          CrmActionBar([
            CrmAction(
              'Vendor Activities',
              Icons.history_rounded,
              () => showVendorActivities(context, VendorRepository.of(context)),
              color: const Color(0xFF0284C7),
            ),
            if (!access.isVendorUser && _tab == 'vendors')
              CrmAction(
                'Deleted History',
                Icons.restore_from_trash_outlined,
                () => showDeletedHistory(
                  context,
                  entityType: 'vendor',
                  title: 'Deleted Vendors History',
                  module: 'vendor-management',
                  onRestored: _reload,
                ),
              ),
            if (access.canExport) CrmAction('Export', Icons.download_rounded, () => _export(access)),
            if (access.canImport) CrmAction('Import', Icons.upload_file_rounded, _import),
          ]),
          Expanded(
            child: TabBarView(
              children: [
                for (final t in tabs)
                  switch (t) {
                    'vendors' => _loaded(() => _directory(access)),
                    'assignments' => const VendorAssignmentScreen(embedded: true),
                    _ => _loaded(() => _applicationsTab(access)),
                  },
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _loaded(Widget Function() child) {
    if (_all != null) return child();
    return _loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _reload);
  }

  /// The radius-search alert under the filters (web d5 Alert).
  Widget? _radiusAlert(int rows) {
    final c = context.panel;
    final f = _filters;
    final pin = f.pincode;
    final invalid = pin.isNotEmpty && !_pinRe.hasMatch(pin);
    if (!invalid && !f.radiusActive && !(pin.isNotEmpty && f.radiusKm == 0)) return null;
    final km = Fmt.number(f.radiusKm);
    final err = _searchError;
    final isError = invalid || (f.radiusKm > 0 && err != null);
    final String message;
    if (invalid) {
      message = 'Enter a valid 6-digit pincode.';
    } else if (f.radiusKm == 0) {
      message = 'Choose a KM radius to find vendors near this pincode.';
    } else if (err != null) {
      message = err is ApiException && err.message.isNotEmpty
          ? err.message
          : 'Could not search vendors near this pincode.';
    } else if (_loading) {
      message = 'Finding vendors within $km km of pincode $pin…';
    } else {
      message = '$rows vendor(s) within $km km of pincode $pin (including the pincode itself), nearest first.';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: NoticeBanner(
        icon: isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
        title: message,
        color: isError ? c.danger : c.info,
      ),
    );
  }

  Widget _directory(VendorAccess access) {
    final c = context.panel;
    final items = _rows(access);
    final alert = _radiusAlert(items.length);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Row(
            children: [
              Expanded(
                child: PanelSearchField(
                  hint: 'Search vendor ID, company, phone, pincode, GST…',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Filters',
                onPressed: _openFilters,
                icon: Badge(
                  isLabelVisible: _filters.count > 0,
                  backgroundColor: c.action,
                  label: Text('${_filters.count}'),
                  child: const Icon(Icons.tune_rounded),
                ),
              ),
            ],
          ),
        ),
        ChipFilterBar(
          options: _statusChips,
          selected: _status,
          labelOf: (s) => s == 'all' ? 'All Status' : VendorStatuses.label(s),
          onSelected: (s) => setState(() => _status = s),
        ),
        ?alert,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: Row(
            children: [
              Text(
                'Vendors Directory',
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(width: 8),
              Pill('${items.length} of ${(_all ?? const []).length}', color: const Color(0xFF0891B2), dense: true),
              const Spacer(),
              if (_loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: items.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 60),
                      MessageView(
                        icon: Icons.storefront_outlined,
                        title: 'No vendors found',
                        message: 'Try adjusting filters or add a new vendor.',
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => VendorCard(
                      vendor: items[i],
                      access: access,
                      radiusSearch: _filters.radiusActive,
                      onTap: () => _open(items[i]),
                      onChanged: _reload,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _applicationsTab(VendorAccess access) {
    final c = context.panel;
    final apps = _applications(access);
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
        children: [
          NoticeBanner(
            icon: Icons.how_to_reg_outlined,
            color: c.action,
            title: 'Website Vendor Registration Applications',
            message:
                "Applications submitted by prospective suppliers via the 'Become a Vendor' website portal. "
                'Review applicant information, contact person, business standing, and attached S3 compliance '
                'documents before approving or declining partnership.',
          ),
          const SizedBox(height: 10),
          PanelSearchField(
            hint: 'Search applications by company, contact, phone, email, district…',
            onChanged: (v) => setState(() => _appQuery = v),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Vendor Applications',
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
              Pill('${apps.length} pending', color: c.action, dense: true),
              Text.rich(
                TextSpan(
                  text: 'Pending: ',
                  children: [
                    TextSpan(
                      text: '${apps.length}',
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.action),
                    ),
                  ],
                ),
                style: AppFonts.panel(size: 12.5, color: c.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (apps.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: MessageView(
                icon: Icons.check_circle_outline_rounded,
                title: 'All caught up! No pending vendor applications at this time.',
              ),
            )
          else
            for (final v in apps) ...[_applicationCard(v), const SizedBox(height: 8)],
        ],
      ),
    );
  }

  Widget _applicationCard(VendorRecord v) {
    final c = context.panel;
    final r = v.raw;
    final phone = str(r, const ['phone', 'mobileNumber'], '—');
    final alt = str(r, const ['alternatePhone']);
    final category = str(r, const ['vendorCategory']);
    final type = str(r, const ['vendorType']);
    final docs = asJsonList(r['documents']).length;
    return PanelCard(
      onTap: () => _open(v),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _VendorAvatar(
                image: str(r, const ['image', 'logo', 'vendorImage']),
                name: str(r, const ['companyName']),
                size: 42,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      str(r, const ['companyName']),
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      'Contact: ${str(r, const ['vendorName', 'contactPerson'], '—')}',
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Pill('Pending Review', color: c.warning, dense: true),
            ],
          ),
          const SizedBox(height: 6),
          MetaLine(Icons.phone_outlined, alt.isEmpty ? phone : '$phone (Alt: $alt)'),
          if (v.email.isNotEmpty) ...[const SizedBox(height: 2), MetaLine(Icons.mail_outline_rounded, v.email)],
          if (category.isNotEmpty || type.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (category.isNotEmpty) Pill(category, color: c.info, dense: true),
                if (type.isNotEmpty) Pill(type, color: c.action, dense: true),
              ],
            ),
          ],
          const SizedBox(height: 6),
          MetaLine(Icons.location_on_outlined, str(r, const ['district', 'city'], 'Tamil Nadu')),
          if (v.address.isNotEmpty) ...[const SizedBox(height: 2), MetaLine(Icons.home_work_outlined, v.address)],
          const SizedBox(height: 2),
          MetaLine(
            Icons.attach_file_rounded,
            docs == 0 ? 'No docs' : '$docs ${docs == 1 ? 'file' : 'files'}',
            color: docs == 0 ? c.textSubtle : null,
          ),
          const SizedBox(height: 2),
          MetaLine(Icons.event_outlined, 'Submitted ${Fmt.date(v.createdAt)}'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                  onPressed: () async {
                    if (await acceptApplication(context, v)) _reload();
                  },
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                  label: const Text('Accept'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                  onPressed: () async {
                    if (await declineApplication(context, v)) _reload();
                  },
                  icon: const Icon(Icons.cancel_outlined, size: 18),
                  label: const Text('Decline'),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'View full details and attached documents',
                onPressed: () => _open(v),
                icon: Icon(Icons.visibility_outlined, color: c.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A "Vendors Directory" row (web d5 columns) as a card, with the row menu.
class VendorCard extends StatelessWidget {
  const VendorCard({
    super.key,
    required this.vendor,
    required this.access,
    required this.onTap,
    required this.onChanged,
    this.radiusSearch = false,
  });
  final VendorRecord vendor;
  final VendorAccess access;
  final VoidCallback onTap;
  final Future<void> Function() onChanged;

  /// Shows the Distance column of the KM radius search.
  final bool radiusSearch;

  Future<bool> _start(BuildContext context, String action) {
    final v = vendor;
    return switch (action) {
      'view' => context.push<bool>('/staff/vendors/${v.id}').then((r) => r == true),
      'edit' => context.push<bool>('/staff/vendors/${v.id}/edit').then((r) => r == true),
      'toggle' => toggleVendorActive(context, v),
      'block' => blockVendorFlow(context, v),
      'unblock' => unblockVendorFlow(context, v),
      'delete' => deleteVendorFlow(context, v),
      _ => Future.value(false),
    };
  }

  Future<void> _act(BuildContext context, String action) async {
    if (await _start(context, action)) await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = vendor;
    final r = v.raw;
    final status = vendorStatusKey(r);
    final manage = access.canManageVendor(v);
    final blocked = r['status'] == 'blocked';
    final canToggle = !access.isVendorUser && manage && VendorStatuses.canToggle(status);
    final branches = asJsonList(r['branchAddresses']).length;
    final gst = str(r, const ['gstin', 'gstNumber']).toUpperCase();
    final category = str(r, const ['vendorCategory']);
    final pins = vendorPincodes(r);
    final matched = vendorMatchedPincodes(r);
    final assigned = vendorAssignedUser(r);
    final productAssignees = vendorProductAssignees(r);
    // The web's row menu: each entry with its coloured icon.
    PopupMenuItem<String> item(String value, IconData icon, Color iconColor, String label, {bool danger = false}) =>
        PopupMenuItem(
          value: value,
          child: Row(
            children: [
              Icon(icon, size: 19, color: iconColor),
              const SizedBox(width: 10),
              Text(label, style: AppFonts.panel(size: 14, color: danger ? c.danger : c.textPrimary)),
            ],
          ),
        );
    final menu = <PopupMenuEntry<String>>[
      item('view', Icons.visibility_outlined, const Color(0xFF2563EB), 'View Details'),
      if (manage) item('edit', Icons.edit_outlined, const Color(0xFFEA580C), 'Edit Vendor'),
      if (!access.isVendorUser && manage) ...[
        const PopupMenuDivider(),
        if (blocked)
          item('unblock', Icons.lock_open_rounded, const Color(0xFF16A34A), 'Unblock Vendor')
        else
          item('block', Icons.block_rounded, const Color(0xFFDC2626), 'Block Vendor', danger: true),
      ],
      if (access.canDelete)
        item('delete', Icons.delete_outline_rounded, const Color(0xFFEF4444), 'Delete Vendor', danger: true),
    ];
    final statusPill = Pill(VendorStatuses.label(status), color: VendorStatuses.color(status), dense: true);
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _VendorAvatar(image: str(r, const ['image', 'logo']), name: str(r, const ['companyName'])),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        str(r, const ['companyName']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (canToggle)
                      Tooltip(
                        message: 'Tap to change',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(99),
                          onTap: () => _act(context, 'toggle'),
                          child: statusPill,
                        ),
                      )
                    else
                      statusPill,
                  ],
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: v.code.isEmpty ? '—' : v.code,
                        style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: c.action),
                      ),
                      if (category.isNotEmpty) TextSpan(text: '  ·  $category'),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (gst.isNotEmpty)
                      Pill('GST: $gst', color: const Color(0xFF16A34A), dense: true)
                    else
                      Pill('No GST', color: c.textMuted, dense: true),
                    if (branches > 0)
                      Pill(
                        '+$branches ${branches == 1 ? 'branch' : 'branches'}',
                        color: const Color(0xFF0891B2),
                        dense: true,
                      ),
                  ],
                ),
                if (radiusSearch) ...[const SizedBox(height: 6), _distance(context)],
                const SizedBox(height: 5),
                MetaLine(Icons.person_outline_rounded, str(r, const ['vendorName', 'contactPerson'], '—')),
                const SizedBox(height: 2),
                MetaLine(Icons.location_on_outlined, str(r, const ['district', 'city'], 'Tamil Nadu')),
                const SizedBox(height: 4),
                if (pins.isEmpty)
                  MetaLine(Icons.pin_drop_outlined, 'Not provided', color: c.textSubtle)
                else
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final p in pins)
                        matched.containsKey(p)
                            ? Pill('$p · ${matched[p]} km', color: const Color(0xFF16A34A), dense: true)
                            : Pill(p, color: c.textMuted, dense: true),
                    ],
                  ),
                const SizedBox(height: 4),
                if (assigned.isEmpty && productAssignees.isEmpty)
                  MetaLine(Icons.badge_outlined, 'Unassigned', color: c.textSubtle)
                else ...[
                  if (assigned.isNotEmpty) MetaLine(Icons.badge_outlined, assigned),
                  if (productAssignees.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final name in productAssignees)
                            Pill(name, color: const Color(0xFF0891B2), dense: true),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Actions',
            icon: Icon(Icons.more_vert_rounded, color: c.textMuted),
            onSelected: (a) => _act(context, a),
            itemBuilder: (_) => menu,
          ),
        ],
      ),
    );
  }

  /// The Distance column (radius search only).
  Widget _distance(BuildContext context) {
    final c = context.panel;
    final d = VendorDistance(vendor.raw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            Pill(d.label, color: c.info, dense: true),
            if (d.samePincode) Pill('Same pincode', color: const Color(0xFF16A34A), dense: true),
          ],
        ),
        for (final line in d.lines) Text(line, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
        if (d.more != null) Text(d.more!, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
      ],
    );
  }
}

/// Logo / image, else the first letter of the company on an orange tile.
class _VendorAvatar extends StatelessWidget {
  const _VendorAvatar({required this.image, required this.name, this.size = 40});
  final String image;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    const orange = Color(0xFFEA580C);
    final initial = name.trim().isEmpty ? 'V' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: orange.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: image.isNotEmpty
          ? AppNetworkImage(image, placeholderIcon: Icons.storefront_outlined)
          : Center(
              child: Text(
                initial,
                style: AppFonts.panel(size: size * 0.38, weight: FontWeight.w700, color: orange),
              ),
            ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial, required this.types, required this.categories});
  final _VendorFilters initial;
  final List<String> types;
  final List<String> categories;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final _f = widget.initial;
  late final _pin = TextEditingController(text: _f.pincode);

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final validPin = _pinRe.hasMatch(_pin.text.trim());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _pin,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Pincode', counterText: ''),
                onChanged: (v) {
                  // The web keeps digits only.
                  final digits = v.replaceAll(RegExp(r'\D'), '');
                  if (digits != v) _pin.text = digits;
                  setState(() => _f.pincode = digits);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: IgnorePointer(
                ignoring: !validPin,
                child: Opacity(
                  opacity: validPin ? 1 : 0.5,
                  child: PanelDropdown<num>(
                    label: 'KM Radius',
                    value: _f.radiusKm,
                    items: const [0, 2, 5, 10, 15, 20, 25, 30, 40, 50, 75, 100],
                    itemLabel: (n) => n == 0 ? 'KM radius' : '$n km',
                    onChanged: (v) => setState(() => _f.radiusKm = v ?? 0),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        PanelDropdown<String>(
          label: 'Vendor Type',
          value: widget.types.contains(_f.type) ? _f.type : 'all',
          items: ['all', ...widget.types],
          itemLabel: (s) => s == 'all' ? 'All Vendor Types' : s,
          onChanged: (v) => setState(() => _f.type = v ?? 'all'),
        ),
        const SizedBox(height: 12),
        Text(
          'GST',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'all', label: Text('All GST')),
            ButtonSegment(value: 'yes', label: Text('GST: Yes')),
            ButtonSegment(value: 'no', label: Text('GST: No')),
          ],
          selected: {_f.gst},
          onSelectionChanged: (s) => setState(() => _f.gst = s.first),
        ),
        const SizedBox(height: 12),
        PanelDropdown<String>(
          label: 'Category',
          value: widget.categories.contains(_f.category) ? _f.category : 'all',
          items: ['all', ...widget.categories],
          itemLabel: (s) => s == 'all' ? 'All Categories' : s,
          onChanged: (v) => setState(() => _f.category = v ?? 'all'),
        ),
        const SizedBox(height: 12),
        PanelDropdown<String>(
          label: 'District',
          value: _f.district,
          items: ['all', ...tamilNaduDistricts],
          itemLabel: (s) => s == 'all' ? 'All Districts' : s,
          onChanged: (v) => setState(() => _f.district = v ?? 'all'),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, _VendorFilters()..reset = true),
                child: const Text('Reset'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.action),
                onPressed: () {
                  _f.pincode = _pin.text.trim();
                  if (!_pinRe.hasMatch(_f.pincode)) _f.radiusKm = 0;
                  Navigator.pop(context, _f);
                },
                child: const Text('Apply filters'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
