import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'crm_web_fields.dart' show crmIsLiveMarketing;
import 'customer_detail_logic.dart';
import 'customer_detail_orders.dart';
import 'customer_detail_tabs.dart';
import 'customer_ordered_products_tab.dart';
import 'customer_payment_sheet.dart';
import 'customers_screens.dart';
import 'matched_vendors.dart';

export 'customer_payment_sheet.dart';

// Customer detail — the live web's CustomerDetail (`_3`): Overview, Orders &
// RFQs (Customer RFQs / Current Orders / Order History), Tasks, Notes,
// Matched Vendors and Activity Logs, with Mark Active / Inactive, Edit and
// Delete in the header.

const _tabs = [
  ('overview', 'Overview'),
  ('ordered-products', 'Ordered Products'),
  ('orders', 'Orders & RFQs'),
  ('tasks', 'Tasks'),
  ('notes', 'Notes'),
  ('vendors', 'Matched Vendors'),
  ('activity', 'Activity Logs'),
];

class CustomerDetailScreen extends StatefulWidget {
  const CustomerDetailScreen({
    super.key,
    required this.customerId,
    this.initialTab,
    this.openPayment = false,
  });
  final String customerId;
  final String? initialTab;

  /// Opens the customer payment sheet once loaded (Customers list "Update
  /// Payment" and the RFQ credit tabs link here with `pay=1`).
  final bool openPayment;

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  final _key = GlobalKey<AsyncBuilderState<CustomerDetailData>>();
  bool _changed = false;
  bool _paymentShown = false;
  int? _vendorCount;
  int _vendorRequest = 0;

  /// GET /customers/:id, GET /orders, GET /rfqs and GET /products (the web
  /// loads them and keeps the customer's own orders / RFQs / product tree).
  Future<CustomerDetailData> _load() async {
    final repo = CrmRecordsRepository.of(context);
    final cust = await repo.customer(widget.customerId);
    var orders = const <OrderRecord>[];
    var all = const <RfqRecord>[];
    var products = const <ProductOption>[];
    String? ordersError;
    String? rfqsError;
    String? productsError;
    await Future.wait([
      () async {
        try {
          orders = customerDetailOrders(cust, await repo.orders());
        } catch (e) {
          ordersError = crmErrorText(e);
        }
      }(),
      () async {
        try {
          all = await repo.rfqs();
        } catch (e) {
          rfqsError = crmErrorText(e);
        }
      }(),
      () async {
        try {
          products = await repo.products();
        } catch (e) {
          productsError = crmErrorText(e);
        }
      }(),
    ]);
    _loadVendorCount(repo, cust);
    return CustomerDetailData(
      customer: cust,
      orders: orders,
      rfqs: customerDetailRfqs(cust, all),
      allRfqs: all,
      products: products,
      ordersError: ordersError,
      rfqsError: rfqsError,
      productsError: productsError,
    );
  }

  /// The Matched Vendors tab badge: the default (no product / pincode) match.
  Future<void> _loadVendorCount(CrmRecordsRepository repo, CustomerRecord cust) async {
    final request = ++_vendorRequest;
    try {
      final list = await repo.matchVendors(vendorEntityParams(VendorMatchHost.customer, cust.raw));
      if (!mounted || request != _vendorRequest) return;
      setState(() => _vendorCount = defaultMatchedVendors(VendorMatchHost.customer, cust.raw, list).length);
    } catch (_) {}
  }

  Future<void> _reload() async => _key.currentState?.reload();

  Future<void> _changedReload() async {
    _changed = true;
    await _reload();
  }

  bool _canUpdate(BuildContext context) {
    final perms = CustomerPerms(context, listen: false);
    return perms.superAdmin || perms.update;
  }

  /// Edit (also the Matched Vendors "Set Customer District").
  Future<void> _edit(CustomerRecord cust) async {
    final saved = await context.push<bool>('/staff/customers/${cust.id}/edit', extra: cust);
    if (saved == true) await _changedReload();
  }

  /// Header "Mark Active" / "Mark Inactive" and the Account Status tag.
  Future<void> _toggleStatus(CustomerRecord cust) async {
    if (!_canUpdate(context)) {
      showSnack(context, 'You do not have permission to update customer status.');
      return;
    }
    final next = !cust.isActive;
    final ok = await crmRun(
      context,
      () => CrmRecordsRepository.of(context).setCustomerActive(cust.id, next),
      success: 'Customer marked as ${next ? 'Active' : 'Inactive'}.',
    );
    if (ok) await _changedReload();
  }

  Future<void> _delete(CustomerRecord cust) async {
    final name = jsText(cust.raw['name']);
    final code = jsOr(cust.raw, const ['customerId', 'id']);
    final yes = await confirmAction(
      context,
      title: 'Delete Customer',
      message: 'Are you sure you want to delete customer "$name" ($code)? This action cannot be undone.',
      confirmLabel: 'Delete Customer',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await CrmRecordsRepository.of(context).deleteCustomer(cust.id);
      if (!mounted) return;
      showSnack(context, 'Customer "$name" deleted. You can restore it from Deleted History.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to delete customer.');
    }
  }

  Future<void> _recordPayment(CustomerDetailData d) async {
    final perms = CustomerPerms(context, listen: false);
    final done = await showCustomerPaymentSheet(
      context,
      customer: d.customer,
      orders: d.ordersError == null ? d.orders : null,
      canPayOrders: perms.recordOrderPayment,
    );
    if (done == true) await _changedReload();
  }

  @override
  Widget build(BuildContext context) {
    final initial = _tabs.indexWhere((t) => t.$1 == widget.initialTab);
    return RequireAccess(
      module: ModuleKeys.crm,
      submodule: 'customers',
      title: 'Customer',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: AsyncBuilder<CustomerDetailData>(
          key: _key,
          load: _load,
          frame: (child) => Scaffold(
            appBar: AppBar(title: const LiveTitle(Text('Customer Details')), flexibleSpace: const AppBarSkyline()),
            body: child,
          ),
          builder: (context, d, reload) {
            if (widget.openPayment && !_paymentShown) {
              _paymentShown = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && CustomerPerms(context, listen: false).update) _recordPayment(d);
              });
            }
            final cust = d.customer;
            final me = context.read<AuthController>().user;
            final manage = customerManageable(
              assignedTo: cust.assignedTo,
              superAdmin: CustomerPerms(context).superAdmin,
              user: me?.raw ?? const {},
            );
            return DefaultTabController(
              length: _tabs.length,
              initialIndex: initial < 0 ? 0 : initial,
              child: Scaffold(
                appBar: AppBar(
                  title: LiveTitle(Text(cust.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
flexibleSpace: const AppBarSkyline(),
                  actions: _actions(cust),
                  bottom: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [for (final t in _tabs) Tab(text: _tabLabel(t.$1, t.$2, d))],
                  ),
                ),
                body: TabBarView(
                  children: [
                    _OverviewTab(
                      data: d,
                      onReload: reload,
                      onToggleStatus: _canUpdate(context) ? () => _toggleStatus(cust) : null,
                    ),
                    CustomerOrderedProductsTab(data: d, onReload: reload),
                    CustomerOrdersTab(data: d, onReload: reload),
                    CustomerTasksTab(customer: cust, manage: manage, onReload: reload, onChanged: _changedReload),
                    CustomerNotesTab(customer: cust, manage: manage, onReload: reload, onChanged: _changedReload),
                    MatchedVendorsView(
                      host: VendorMatchHost.customer,
                      entity: cust.raw,
                      onSetDistrict: () => _edit(cust),
                    ),
                    CustomerActivityTab(data: d, onReload: reload),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Tab titles with the web's badges (antd hides a zero badge).
  String _tabLabel(String key, String label, CustomerDetailData d) {
    final count = switch (key) {
      'orders' => d.orders.length + d.rfqs.length,
      'tasks' => d.customer.reminders.length,
      'notes' => d.customer.notes.length,
      'vendors' => _vendorCount ?? 0,
      'activity' => customerActivityLog(d.customer, d.orders, d.rfqs).length,
      _ => 0,
    };
    return count > 0 ? '$label ($count)' : label;
  }

  List<Widget> _actions(CustomerRecord cust) {
    final perms = CustomerPerms(context);
    final canUpdate = perms.superAdmin || perms.update;
    final canDelete = perms.superAdmin || perms.delete;
    return [
      if (canUpdate)
        IconButton(
          tooltip: 'Edit',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => _edit(cust),
        ),
      crmMenu(context, [
        if (canUpdate)
          CrmMenuItem(
            cust.isActive ? 'Mark Inactive' : 'Mark Active',
            cust.isActive ? Icons.block_rounded : Icons.check_circle_outline,
            () => _toggleStatus(cust),
          ),
        if (canDelete) CrmMenuItem('Delete', Icons.delete_outline_rounded, () => _delete(cust), destructive: true),
      ]),
    ];
  }
}

// ─── Overview ─────────────────────────────────────────────────────────────────

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.data, required this.onReload, this.onToggleStatus});
  final CustomerDetailData data;
  final Future<void> Function() onReload;

  /// Account Status tag tap (null without update permission).
  final VoidCallback? onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cust = data.customer;
    final r = cust.raw;
    final totals = customerDetailTotals(cust, data.orders);
    final linked = asJson(r['linkedCompany']);
    final linkedId = jsOr(linked, const ['_id']);
    final payStatus = jsText(r['paymentStatus']);
    final dobRaw = jsText(r['dob']);
    final dob = jsDate(dobRaw);
    final assignedAt = jsDate(r['assignedAt']);
    final products = r['products'];
    final subs = r['productSubCategories'];
    final requirement = r['requirement'];
    final remarks = r['remarks'];
    final active = r['isActive'] != false;
    final childId = jsText(r['childId']).trim();
    final companyText = jsText(r['company']).trim();
    final mapsHref = customerGoogleMapsHref(
      jsText(r['locationUrl']),
      [jsText(r['address']), jsText(r['district']), jsText(r['pincode'])].where((s) => s.trim().isNotEmpty).join(', '),
    );
    final periodicTime = jsText(r['periodicPurchaseTime']).trim();
    final purchaseType = jsText(r['customerPurchaseType']).trim();
    final projectStatus = jsText(r['projectStatus']).trim().toLowerCase();
    final projectUpcoming = jsDate(r['projectUpcomingDate']);
    final constructionStage = jsText(r['constructionStage']).trim();
    final customerRating = jsNum(r['customerRating']).toDouble();
    final buildingRating = jsNum(r['buildingRating']).toDouble();
    final sitePhoto = jsText(r['sitePhoto']).trim();
    final usageProducts = asJsonList(r['currentUsageProducts']);
    final sampleProducts = asJsonList(r['sampleProducts']);
    final uploadedImages = asJsonList(r['images']);
    final showProjectDetails =
        crmIsLiveMarketing(r['source']) ||
        projectStatus.isNotEmpty ||
        projectUpcoming != null ||
        constructionStage.isNotEmpty ||
        customerRating > 0 ||
        buildingRating > 0 ||
        sitePhoto.isNotEmpty;
    final isConvertedDate = cust.leadId.isNotEmpty || jsTruthy(r['convertedAt']);
    final createdOrConvertedAt = isConvertedDate ? (jsDate(r['convertedAt']) ?? cust.createdAt) : cust.createdAt;
    return RefreshIndicator(
      onRefresh: onReload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Text(
            jsOr(r, const ['name', 'customerName'], 'Customer Details'),
            style: AppFonts.panel(size: 20, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 10),
          // The web's detail grid, field by field in its order.
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              _Field('Customer ID', text: jsOr(r, const ['customerId', 'id'], '—')),
              _Field('Name', text: jsOr(r, const ['name', 'customerName'], '—')),
              _Field(
                'Customer Company Name',
                text: linked.isEmpty
                    ? companyText
                    : (companyText.isNotEmpty ? companyText : jsText(linked['name'])),
                onTap: linkedId.isEmpty ? null : () => context.push('/staff/companies/$linkedId'),
              ),
              _Field(
                'Company Name',
                text: linked.isEmpty ? 'Not attached to a company' : jsText(linked['name']),
                muted: linked.isEmpty,
                onTap: linkedId.isEmpty ? null : () => context.push('/staff/companies/$linkedId'),
              ),
              _Field(
                'Company ID',
                child: jsText(linked['companyId']).isEmpty
                    ? null
                    : _tag(jsText(linked['companyId']), tagGeekBlue),
              ),
              _Field(
                'Child ID',
                child: childId.isEmpty ? null : _tag(childId, tagPurple),
              ),
              _Field(
                'Company Link',
                muted: true,
                text: linked.isEmpty
                    ? 'Attach from Company Management → Customers'
                    : 'Attached in Company Management${jsTruthy(linked['isLegacyMatch']) ? ' (matched by company name)' : ''}',
              ),
              _Field(
                'Payment Status',
                child: _tag(
                  payStatus.isEmpty ? 'PENDING' : payStatus.toUpperCase(),
                  payStatus == 'paid'
                      ? tagGreen
                      : payStatus == 'partial'
                      ? tagOrange
                      : tagRed,
                ),
              ),
              _Field(
                'Mobile',
                text: jsText(r['mobile']),
                onTap: jsText(r['mobile']).isEmpty ? null : () => callNumber(jsText(r['mobile'])),
              ),
              _Field(
                'Email',
                text: jsText(r['email']),
                onTap: jsText(r['email']).isEmpty ? null : () => sendEmail(jsText(r['email'])),
              ),
              if (dobRaw.isNotEmpty) _Field('Date of Birth', text: dob == null ? dobRaw : Fmt.date(dob)),
              _Field('Customer Type', child: _tag(jsOr(r, const ['customerType'], 'Retail Buyer'), tagCyan)),
              _Field('Location / City', text: jsOr(r, const ['location', 'city'], '—')),
              _Field('State', text: jsOr(r, const ['state'], 'Tamil Nadu')),
              _Field('District', text: jsText(r['district'])),
              _Field('Complete Address', text: jsOr(r, const ['address', 'location'], '—')),
              _Field('Pincode', text: jsText(r['pincode'])),
              _Field(
                'Location URL',
                child: mapsHref.isEmpty
                    ? null
                    : InkWell(
                        onTap: () => openFileUrl(context, mapsHref),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.explore_outlined, size: 15, color: c.action),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                'Open in Google Maps',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.action),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              _Field('Product Category', text: jsOr(r, const ['productCategory'], 'General Construction Materials')),
              _Field(
                'Subcategories',
                text: subs is List && subs.isNotEmpty ? subs.map(jsText).join(', ') : jsText(r['productSubCategory']),
              ),
              _Field(
                'Preferred Products',
                text: products is List && products.isNotEmpty
                    ? products.map(jsText).join(', ')
                    : jsOr(r, const ['product'], 'Standard specifications'),
              ),
              _Field(
                'Assigned Vendor',
                child: cust.assignedVendor.isEmpty ? null : _tag(cust.assignedVendor, tagBlue, Icons.storefront_outlined),
              ),
              _Field(
                'Assigned Staff',
                child: cust.assignedTo.isEmpty
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _tag(cust.assignedTo, tagPurple, Icons.person_outline_rounded),
                          if (cust.assignedBy.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Assigned by: ${cust.assignedBy}${assignedAt == null ? '' : ' • ${Fmt.dateTime(assignedAt)}'}',
                                style: AppFonts.panel(size: 11.5, color: c.textMuted),
                              ),
                            ),
                        ],
                      ),
              ),
              _Field('Estimated Quantity', text: jsOr(r, const ['quantity'], 'As required per order')),
              _Field('Source', child: _tag(cssCapitalize(jsOr(r, const ['source'], 'Website')), tagGeekBlue)),
              _Field('Customer Type', child: _tag(jsOr(r, const ['customerType'], 'Retail Buyer'), tagCyan)),
              _Field('Total Amount', text: rupees(totals.total), color: c.primary, bold: true),
              _Field(
                'Periodic Purchase Time',
                child: periodicTime.isEmpty ? null : _tag(cssCapitalize(periodicTime), tagBlue),
              ),
              _Field(
                'Customer Purchase Type',
                child: purchaseType.isEmpty ? null : _tag(cssCapitalize(purchaseType), tagCyan),
              ),
              _Field(
                'Project Status',
                child: projectStatus.isEmpty
                    ? null
                    : _tag(cssCapitalize(projectStatus), projectStatus == 'ongoing' ? tagGreen : tagGold),
              ),
              if (showProjectDetails) ...[
                _Field(
                  projectStatus == 'upcoming' ? 'Upcoming Reminder Date' : 'Construction Stage',
                  child: projectStatus == 'upcoming'
                      ? (projectUpcoming == null ? null : _tag(Fmt.dateTime(projectUpcoming), tagVolcano))
                      : (constructionStage.isEmpty ? null : _tag(constructionStage, tagBlue)),
                ),
                _Field(
                  'Customer Rating',
                  child: customerRating > 0 ? _stars(customerRating) : null,
                ),
                _Field(
                  'Building Rating',
                  child: buildingRating > 0 ? _stars(buildingRating) : null,
                ),
                _Field(
                  'Site Photo',
                  child: sitePhoto.isEmpty
                      ? null
                      : InkWell(
                          onTap: () => openFileUrl(context, sitePhoto),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              sitePhoto,
                              width: 64,
                              height: 64,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => _tag('View Site Photo', tagOrange, Icons.image_outlined),
                            ),
                          ),
                        ),
                ),
                _Field(
                  'Current Usage Products',
                  child: usageProducts.isEmpty
                      ? null
                      : Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final item in usageProducts)
                              _tag(
                                [
                                  jsText(item['productCategory']),
                                  jsText(item['productSubCategory']),
                                  jsText(item['productName']),
                                ].where((s) => s.isNotEmpty).join(' • '),
                                tagGeekBlue,
                              ),
                          ],
                        ),
                ),
                if (sampleProducts.isNotEmpty)
                  _Field(
                    'Sample Products (${sampleProducts.length})',
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sp in sampleProducts)
                          _tag(
                            '${[
                              jsText(sp['productCategory']),
                              jsText(sp['productSubCategory']),
                              jsText(sp['productName']),
                            ].where((s) => s.isNotEmpty).join(' • ')} | Qty: ${jsText(sp['quantity'])} | ${jsOr(sp, const ['sampleStatus'], 'Not Given')}',
                            jsText(sp['sampleStatus']) == 'Given' ? tagGreen : tagOrange,
                          ),
                      ],
                    ),
                  ),
              ],
              _Field(
                'Payment Date',
                child: jsText(r['followUpDate']).isEmpty
                    ? null
                    : _tag(jsText(r['followUpDate']), tagVolcano, Icons.event_outlined),
              ),
              _Field(
                isConvertedDate ? 'Converted Date & Time' : 'Created Date & Time',
                text: createdOrConvertedAt == null ? '—' : Fmt.dateTime(createdOrConvertedAt),
              ),
              _Field('Advance Payment', text: rupees(totals.paid), color: tagGreen, bold: true),
              _Field(
                'Balance Payment',
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      rupees(totals.balance),
                      style: AppFonts.panel(
                        size: 13.5,
                        weight: FontWeight.w700,
                        color: totals.balance > 0 ? tagOrange : tagGreen,
                      ),
                    ),
                    if (totals.balance > 0) Pill('Pending', color: c.warning, dense: true),
                  ],
                ),
              ),
              _Field(
                'GST / Lead Ref',
                child: cust.leadId.isNotEmpty
                    ? _tag('Lead: ${cust.leadId}', tagOrange)
                    : jsTruthy(r['gst'])
                    ? _tag('GST: ${jsText(r['gst'])}', tagGeekBlue)
                    : null,
              ),
              _Field(
                'Requirement Scope',
                text: requirement is String
                    ? (requirement.isEmpty ? 'Standard supply scope' : requirement)
                    : (requirement is List
                          ? requirement
                                .map((e) => e is Map ? jsOr(asJson(e), const ['name', 'text', 'content']) : jsText(e))
                                .where((s) => s.isNotEmpty)
                                .join(', ')
                          : ''),
                fallback: 'Standard supply scope',
              ),
              _Field('Country', text: jsOr(r, const ['country'], 'India')),
              _Field(
                'Account Status',
                child: InkWell(
                  onTap: onToggleStatus,
                  borderRadius: BorderRadius.circular(99),
                  child: _tag(
                    active ? 'Active' : 'Inactive',
                    active ? tagGreen : tagRed,
                    active ? Icons.check_circle_outline_rounded : Icons.block_rounded,
                  ),
                ),
              ),
              _Field(
                'Staff Remarks',
                text: remarks is String ? remarks : (remarks is List ? remarks.map(jsText).join(', ') : ''),
              ),
              if (uploadedImages.isNotEmpty)
                _Field(
                  'Uploaded Images (${uploadedImages.length})',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final img in uploadedImages)
                        if (jsText(img['url']).isNotEmpty)
                          InkWell(
                            onTap: () => openFileUrl(context, jsText(img['url'])),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                jsText(img['url']),
                                width: 72,
                                height: 72,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => _tag('Image', tagBlue, Icons.image_outlined),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _stars(double value) => Wrap(
  spacing: 1,
  children: [
    for (var i = 1; i <= 5; i++)
      Icon(
        i <= value.round() ? Icons.star_rounded : Icons.star_outline_rounded,
        size: 16,
        color: i <= value.round() ? tagGold : const Color(0xFF94A3B8),
      ),
  ],
);

Widget _tag(String label, Color color, [IconData? icon]) => Builder(
  builder: (context) {
    final dark = context.panel.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  },
);

/// One label / value line of the Overview detail table.
class _Field extends StatelessWidget {
  const _Field(
    this.label, {
    this.text,
    this.child,
    this.onTap,
    this.muted = false,
    this.bold = false,
    this.color,
    this.fallback = '—',
  });
  final String label;
  final String? text;
  final Widget? child;
  final VoidCallback? onTap;
  final bool muted;
  final bool bold;
  final Color? color;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final value = (text ?? '').trim();
    final body =
        child ??
        Text(
          value.isEmpty ? fallback : value,
          style: AppFonts.panel(
            size: 13.5,
            weight: bold || onTap != null ? FontWeight.w700 : FontWeight.w500,
            color: onTap != null ? c.primary : (color ?? (muted || value.isEmpty ? c.textMuted : c.textPrimary)),
          ),
        );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 128,
              child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
