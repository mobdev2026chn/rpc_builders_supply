import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../crm/crm_records_widgets.dart' show CrmKpi;
import '../reports/ops_kit.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'documents_models.dart';
import 'documents_repository.dart';
import 'documents_widgets.dart';
import 'staff_reports_tab.dart';

/// Tab keys and labels of the live web's /admin/erp/document-management/:tab.
const documentTabs = <(String, String)>[
  ('hub', 'Document Hub'),
  ('employee', 'Employee Documents'),
  ('vehicle', 'Vehicle Documents'),
  ('customer', 'Customer Documents'),
  ('vendor', 'Vendor Documents'),
  ('staff-reports', 'Staff Reports'),
  ('assets', 'Asset Management'),
];

/// /staff/documents — Document Management (web: DocumentManagement page with
/// the Hub, five category repositories, Staff Reports and Asset tabs).
/// Like the web, every tab's actions are open to anyone who can open the
/// module (route guard DOCUMENT_MANAGEMENT); there are no per-action checks.
class DocumentManagementScreen extends StatefulWidget {
  const DocumentManagementScreen({super.key, this.initialTab});
  final String? initialTab;

  @override
  State<DocumentManagementScreen> createState() => _DocumentManagementScreenState();
}

class _DocumentManagementScreenState extends State<DocumentManagementScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    final i = documentTabs.indexWhere((t) => t.$1 == widget.initialTab);
    _tabs = TabController(length: documentTabs.length, vsync: this, initialIndex: i < 0 ? 0 : i);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _openTab(String key) {
    final i = documentTabs.indexWhere((t) => t.$1 == key);
    if (i >= 0) _tabs.animateTo(i);
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.documents,
      title: 'Document Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Document Management')),
flexibleSpace: const AppBarSkyline(),
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in documentTabs) Tab(text: t.$2)],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            DocumentHubTab(onOpenTab: _openTab),
            const CategoryDocsTab(category: 'EMPLOYEE'),
            const CategoryDocsTab(category: 'VEHICLE'),
            const CategoryDocsTab(category: 'CUSTOMER'),
            const CategoryDocsTab(category: 'VENDOR'),
            const StaffReportsTab(),
            const CategoryDocsTab(category: 'ASSET'),
          ],
        ),
      ),
    );
  }
}

Future<void> _upload(BuildContext context, String query, Future<void> Function() reload) async {
  await context.push<bool>('/staff/documents/upload?$query');
  // The web refetches whenever the upload modal closes.
  await reload();
}

/// Leading icon box of a document row, coloured by file type.
class _FileTypeIcon extends StatelessWidget {
  const _FileTypeIcon(this.doc);
  final DocItem doc;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = doc.isPdf
        ? (Icons.picture_as_pdf_outlined, const Color(0xFFEF4444))
        : doc.isImage
        ? (Icons.image_outlined, const Color(0xFF3B82F6))
        : doc.isVideo
        ? (Icons.videocam_outlined, const Color(0xFF8B5CF6))
        : (Icons.insert_drive_file_outlined, const Color(0xFF0284C7));
    return _IconBox(icon: icon, color: color);
  }
}

class _IconBox extends StatelessWidget {
  const _IconBox({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.22)),
    ),
    child: Icon(icon, size: 19, color: color),
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// Hub
// ═══════════════════════════════════════════════════════════════════════════

class DocumentHubTab extends StatefulWidget {
  const DocumentHubTab({super.key, required this.onOpenTab});
  final ValueChanged<String> onOpenTab;

  @override
  State<DocumentHubTab> createState() => _DocumentHubTabState();
}

class _DocumentHubTabState extends State<DocumentHubTab> with AutomaticKeepAliveClientMixin {
  static const _pageSize = 10;

  DocStats? _stats;
  DocPage? _docs;
  Object? _error;
  bool _loading = false;
  String _search = '';
  String _category = 'ALL';
  int _page = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _refreshAll();
  }

  Future<void> _loadDocs() async {
    setState(() => _loading = true);
    try {
      final page = await DocumentsRepository.of(context).documents(
        search: _search,
        category: _category == 'ALL' ? null : _category,
        limit: 15,
      );
      if (!mounted) return;
      setState(() {
        _docs = page;
        _page = 0;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_docs == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshAll() async {
    final repo = DocumentsRepository.of(context);
    await Future.wait([
      _loadDocs(),
      () async {
        try {
          final s = await repo.stats();
          if (mounted) setState(() => _stats = s);
        } catch (e) {
          if (mounted && _stats != null) showErrorSnack(context, e);
          if (mounted && _stats == null) setState(() => _error = e);
        }
      }(),
    ]);
  }

  void _export(bool csv) => exportDocRows<DocItem>(
    context,
    rows: _docs?.items ?? const [],
    fileBase: 'RPC_Document_Repository',
    noun: 'Documents',
    csv: csv,
    columns: [
      ('Title', (d) => d.title),
      ('Sub Type', (d) => d.subType),
      ('Document Number', (d) => d.documentNumber),
      ('Category', (d) => _raw(d.raw['category'])),
      ('Linked Entity', (d) => d.entityName),
      ('File Size (bytes)', (d) => d.fileSize),
      ('Status', (d) => d.status),
      ('Expiry Date', (d) => _raw(d.raw['expiryDate'])),
    ],
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    if (_stats == null && _docs == null) {
      if (_error == null) return const LoadingView();
      return MessageView.error(_error!, onRetry: _refreshAll);
    }
    final s = _stats;
    final items = _docs?.items ?? const <DocItem>[];
    final shown = docPageSlice(items, _page, _pageSize);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'doc-hub-fab',
        backgroundColor: c.action,
        foregroundColor: Colors.white,
        onPressed: () => _upload(
          context,
          'defaultCategory=${_category == 'ALL' ? 'EMPLOYEE' : _category}',
          _refreshAll,
        ),
        icon: const Icon(Icons.upload_rounded),
        label: const Text('Upload Documents'),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
          children: [
            DocToolbar(
              onExport: _export,
            ),
            const SizedBox(height: 12),
            KpiGrid(
              tiles: [
                CrmKpi(
                  label: 'Total Archived Documents',
                  value: '${s?.totalDocs ?? 0}',
                  caption: 'Files',
                  icon: Icons.folder_copy_outlined,
                  color: c.primary,
                ),
                CrmKpi(
                  label: 'Total Storage Used',
                  value: docSizeLabel(s?.totalStorageBytes),
                  caption: 'On Cloud',
                  icon: Icons.cloud_done_outlined,
                  color: c.success,
                ),
                CrmKpi(
                  label: 'Expiring Within 30 Days',
                  value: '${s?.expiringSoon ?? 0}',
                  caption: 'Attention',
                  icon: Icons.schedule_rounded,
                  color: c.warning,
                ),
                CrmKpi(
                  label: 'Expired Documents',
                  value: '${s?.expired ?? 0}',
                  caption: 'Overdue',
                  icon: Icons.warning_amber_rounded,
                  color: c.danger,
                ),
              ],
            ),
            const PanelSectionTitle('Document Categories & Submodules'),
            _CategoryCards(stats: s, onOpenTab: widget.onOpenTab),
            const SizedBox(height: 16),
            PanelCard(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PanelSearchField(
                    hint: 'Search by title, number, entity, tags...',
                    onChanged: (v) {
                      _search = v;
                      _loadDocs();
                    },
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final (v, l) in const [
                          ('ALL', 'All Categories'),
                          ('EMPLOYEE', 'Employee'),
                          ('VEHICLE', 'Vehicle'),
                          ('CUSTOMER', 'Customer'),
                          ('VENDOR', 'Vendor'),
                          ('ASSET', 'Asset'),
                          ('GENERAL', 'General'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(l),
                              selected: _category == v,
                              onSelected: (_) {
                                setState(() => _category = v);
                                _loadDocs();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
                    child: Text(
                      'Showing ${items.length} of ${_docs?.total ?? 0} documents',
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                  ),
                  if (_docs == null && _loading)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (items.isEmpty)
                    const DocEmpty(
                      icon: Icons.folder_open_outlined,
                      title: 'No documents found',
                      hint: 'Upload documents or adjust the filters above.',
                    )
                  else
                    for (final d in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _HubDocCard(doc: d, onChanged: _refreshAll),
                      ),
                  DocPager(
                    page: _page,
                    count: items.length,
                    pageSize: _pageSize,
                    onPage: (p) => setState(() => _page = p),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `String(value ?? '')` for raw export cells.
String _raw(Object? v) => v == null ? '' : '$v';

class _CategoryCards extends StatelessWidget {
  const _CategoryCards({required this.stats, required this.onOpenTab});
  final DocStats? stats;
  final ValueChanged<String> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = stats;
    String count(String k) => '${s?.categoryCount(k) ?? 0}';
    String size(String k) => docSizeLabel(s?.categorySize(k));
    // Same order, titles and subtitles as the web's category cards.
    final cards = <(String, String, String, String, String, IconData, Color)>[
      (
        'employee',
        'Employee Documents',
        'Aadhaar, PAN, Degrees, Driving License, Voter ID',
        count('EMPLOYEE'),
        size('EMPLOYEE'),
        Icons.person_outline_rounded,
        const Color(0xFF3B82F6),
      ),
      (
        'vehicle',
        'Vehicle Documents',
        'R.C Books, Insurance, Vehicle Photos, Fitness, PUC',
        count('VEHICLE'),
        size('VEHICLE'),
        Icons.local_shipping_outlined,
        const Color(0xFFEA580C),
      ),
      (
        'customer',
        'Customer Documents',
        'GST Certificates, Site Pictures/Videos, Logos',
        count('CUSTOMER'),
        size('CUSTOMER'),
        Icons.groups_outlined,
        const Color(0xFF10B981),
      ),
      (
        'vendor',
        'Vendor Documents',
        'GST, Permit Slips, Weighment Slips, Lab Reports',
        count('VENDOR'),
        size('VENDOR'),
        Icons.storefront_outlined,
        const Color(0xFF8B5CF6),
      ),
      (
        'staff-reports',
        'Staff Reports',
        'Daily Reports, Weekly Schedules, Order Sheets',
        'Active',
        'Logs & Tables',
        Icons.person_outline_rounded,
        const Color(0xFF3B82F6),
      ),
      (
        'assets',
        'Asset Management',
        'Asset Photos, Purchase Invoices, Warranties',
        count('ASSET'),
        size('ASSET'),
        Icons.precision_manufacturing_outlined,
        const Color(0xFFF59E0B),
      ),
    ];
    return Column(
      children: [
        for (final card in cards)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PanelCard(
              onTap: () => onOpenTab(card.$1),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _IconBox(icon: card.$6, color: card.$7),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              card.$2,
                              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                            ),
                            Text(
                              card.$3,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 12, color: c.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18, color: c.textSubtle),
                    ],
                  ),
                  Divider(height: 18, color: c.borderSubtle),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text.rich(
                          TextSpan(
                            text: 'Files: ',
                            style: AppFonts.panel(size: 12, color: c.textMuted),
                            children: [
                              TextSpan(
                                text: card.$4,
                                style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                            ],
                          ),
                        ),
                        Text.rich(
                          TextSpan(
                            text: 'Storage: ',
                            style: AppFonts.panel(size: 12, color: c.textMuted),
                            children: [
                              TextSpan(
                                text: card.$5,
                                style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                            ],
                          ),
                        ),
                      ],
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

/// One row of the hub's repository table: Document, Category, Linked Entity,
/// Size, Status, Expiry and the actions menu.
class _HubDocCard extends StatelessWidget {
  const _HubDocCard({required this.doc, required this.onChanged});
  final DocItem doc;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final d = doc;
    final cat = d.category;
    final (statusLabel, statusColor) = docHubStatusTag(d.status);
    final expired = d.expiryDate != null && d.expiryDate!.isBefore(DateTime.now());
    return PanelCard(
      onTap: () => showDocumentPreview(context, d),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FileTypeIcon(d),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      d.title,
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (d.fileCount > 1) DocTag('${d.fileCount} files', 'blue'),
                  ],
                ),
                if (d.subType.isNotEmpty || d.documentNumber.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (d.subType.isNotEmpty) DocTag(d.subType, 'cyan'),
                      if (d.documentNumber.isNotEmpty)
                        Text(
                          '#${d.documentNumber}',
                          style: AppFonts.panel(size: 11, color: c.textMuted).copyWith(fontFamily: 'monospace'),
                        ),
                    ],
                  ),
                ],
                DocThumbStrip(files: d.rawFiles, size: 22),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Pill(
                      cat,
                      color: docTagColor(c, docCategoryTagColor(cat)),
                      dense: true,
                    ),
                    DocTag(statusLabel, statusColor),
                    MiniTag(docSizeLabel(d.fileSize), color: c.textSecondary, icon: Icons.sd_storage_outlined),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Linked Entity: ${d.entityName.isEmpty ? '—' : d.entityName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textSecondary),
                ),
                Text(
                  d.expiryDate == null ? 'Expiry: —' : 'Expiry: ${docLocaleDate(d.expiryDate)}${expired ? ' · Expired' : ''}',
                  style: AppFonts.panel(
                    size: 12,
                    weight: expired ? FontWeight.w600 : FontWeight.w400,
                    color: expired ? const Color(0xFFEF4444) : c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          DocActionsButton(
            previewLabel: 'Preview / View',
            onSelected: (a) => runDocAction(
              context,
              d,
              a,
              onChanged: onChanged,
              deletedMessage: 'Document deleted successfully!',
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Category tabs (employee / vehicle / customer / vendor / assets)
// ═══════════════════════════════════════════════════════════════════════════

/// Per-tab texts of the web's EmployeeDocuments / VehicleDocuments /
/// CustomerDocuments / VendorDocuments / AssetDocuments components.
class _TabSpec {
  const _TabSpec({
    required this.entityAll,
    required this.entityFallback,
    required this.uploaderFallback,
    required this.searchHint,
    required this.statusAll,
    required this.uploadLabel,
    required this.emptyTitle,
    required this.emptyHint,
    required this.fileBase,
    required this.noun,
    required this.deletedMessage,
    required this.refreshedMessage,
    required this.kpiIcons,
    required this.entityIcon,
    required this.exportColumns,
  });

  final String entityAll;
  final String entityFallback;
  final String uploaderFallback;
  final String searchHint;

  /// "All Status" label, or null when the tab has no status filter.
  final String? statusAll;
  final String uploadLabel;
  final String emptyTitle;
  final String emptyHint;
  final String fileBase;
  final String noun;
  final String deletedMessage;
  final String refreshedMessage;
  final List<IconData> kpiIcons;
  final IconData entityIcon;
  final List<DocExportColumn<DocItem>> exportColumns;
}

String _uploadDate(DocItem d) => docYmd(d.createdAt);
String _expiryYmd(DocItem d) => docYmd(d.expiryDate);

final _tabSpecs = <String, _TabSpec>{
  'EMPLOYEE': _TabSpec(
    entityAll: 'All Employees',
    entityFallback: 'Unassigned',
    uploaderFallback: 'Staff Record',
    searchHint: 'Search employee, title, document no...',
    statusAll: 'All Status',
    uploadLabel: 'Upload Employee Doc',
    emptyTitle: 'No employee documents found',
    emptyHint: 'Adjust filters above or upload a new document.',
    fileBase: 'RPC_Employee_Documents',
    noun: 'Employee documents',
    deletedMessage: 'Employee document deleted successfully',
    refreshedMessage: 'Repository refreshed.',
    kpiIcons: const [
      Icons.badge_outlined,
      Icons.check_circle_outline_rounded,
      Icons.schedule_rounded,
      Icons.warning_amber_rounded,
    ],
    entityIcon: Icons.person_outline_rounded,
    exportColumns: [
      ('Employee', (d) => d.entityName),
      ('Document Type', (d) => d.subType),
      ('Title', (d) => d.title),
      ('Reference No.', (d) => d.documentNumber),
      ('Status', (d) => d.status),
      ('Uploaded By', (d) => d.uploadedByName),
      ('Upload Date', _uploadDate),
    ],
  ),
  'VEHICLE': _TabSpec(
    entityAll: 'All Vehicles',
    entityFallback: 'Fleet Vehicle',
    uploaderFallback: 'Registered Record',
    searchHint: 'Search vehicle reg no, policy no, title...',
    statusAll: 'All Verification Status',
    uploadLabel: 'Upload Vehicle Doc',
    emptyTitle: 'No vehicle documents found',
    emptyHint: 'Adjust filters above or upload a new document.',
    fileBase: 'RPC_Vehicle_Documents',
    noun: 'Vehicle documents',
    deletedMessage: 'Vehicle document deleted successfully',
    refreshedMessage: 'Repository refreshed.',
    kpiIcons: const [
      Icons.local_shipping_outlined,
      Icons.check_circle_outline_rounded,
      Icons.schedule_rounded,
      Icons.warning_amber_rounded,
    ],
    entityIcon: Icons.local_shipping_outlined,
    exportColumns: [
      ('Vehicle', (d) => d.entityName),
      ('Document Type', (d) => d.subType),
      ('Title', (d) => d.title),
      ('Doc / Policy No.', (d) => d.documentNumber),
      ('Status', (d) => d.status),
      ('Expiry Date', _expiryYmd),
      ('Uploaded By', (d) => d.uploadedByName),
    ],
  ),
  'CUSTOMER': _TabSpec(
    entityAll: 'All Customers',
    entityFallback: 'Customer',
    uploaderFallback: 'Customer Files',
    searchHint: 'Search customer, title, GSTIN, site...',
    statusAll: null,
    uploadLabel: 'Upload Customer Files',
    emptyTitle: 'No customer documents or media found',
    emptyHint: 'Adjust filters above or upload new files.',
    fileBase: 'RPC_Customer_Documents',
    noun: 'Customer documents',
    deletedMessage: 'Customer document deleted successfully',
    refreshedMessage: 'Vault refreshed.',
    kpiIcons: const [
      Icons.groups_outlined,
      Icons.picture_as_pdf_outlined,
      Icons.image_outlined,
      Icons.videocam_outlined,
    ],
    entityIcon: Icons.groups_outlined,
    exportColumns: [
      ('Customer', (d) => d.entityName),
      ('Document Type', (d) => d.subType),
      ('Title', (d) => d.title),
      ('GSTIN / Ref', (d) => d.documentNumber),
      ('Media Type', (d) => d.fileType),
      ('Uploaded By', (d) => d.uploadedByName),
      ('Upload Date', _uploadDate),
    ],
  ),
  'VENDOR': _TabSpec(
    entityAll: 'All Vendors',
    entityFallback: 'Supplier',
    uploaderFallback: 'Vendor Records',
    searchHint: 'Search vendor, slip no, lab test, batch...',
    statusAll: 'All Status',
    uploadLabel: 'Upload Vendor Doc',
    emptyTitle: 'No vendor documents found',
    emptyHint: 'Adjust filters above or upload new files.',
    fileBase: 'RPC_Vendor_Documents',
    noun: 'Vendor documents',
    deletedMessage: 'Vendor document deleted successfully',
    refreshedMessage: 'Repository refreshed.',
    kpiIcons: const [
      Icons.storefront_outlined,
      Icons.check_circle_outline_rounded,
      Icons.assignment_turned_in_outlined,
      Icons.warning_amber_rounded,
    ],
    entityIcon: Icons.storefront_outlined,
    exportColumns: [
      ('Vendor', (d) => d.entityName),
      ('Document Type', (d) => d.subType),
      ('Title', (d) => d.title),
      ('Slip / GSTIN No.', (d) => d.documentNumber),
      ('Status', (d) => d.status),
      ('Uploaded By', (d) => d.uploadedByName),
      ('Upload Date', _uploadDate),
    ],
  ),
  'ASSET': _TabSpec(
    entityAll: 'All Assets',
    entityFallback: 'Asset',
    uploaderFallback: 'Asset Management',
    searchHint: 'Search asset, title, invoice, serial...',
    statusAll: null,
    uploadLabel: 'Upload Asset File',
    emptyTitle: 'No asset documents found',
    emptyHint: 'Adjust filters above or upload a new document.',
    fileBase: 'RPC_Asset_Documents',
    noun: 'Asset documents',
    deletedMessage: 'Asset document deleted successfully',
    refreshedMessage: 'Repository refreshed.',
    kpiIcons: const [
      Icons.precision_manufacturing_outlined,
      Icons.image_outlined,
      Icons.picture_as_pdf_outlined,
      Icons.build_outlined,
    ],
    entityIcon: Icons.precision_manufacturing_outlined,
    exportColumns: [
      ('Asset', (d) => d.entityName),
      ('Document Type', (d) => d.subType),
      ('Title', (d) => d.title),
      ('Serial / Invoice No.', (d) => d.documentNumber),
      ('Warranty / Expiry', _expiryYmd),
      ('Uploaded By', (d) => d.uploadedByName),
      ('Upload Date', _uploadDate),
    ],
  ),
};

class CategoryDocsTab extends StatefulWidget {
  const CategoryDocsTab({super.key, required this.category});
  final String category;

  @override
  State<CategoryDocsTab> createState() => _CategoryDocsTabState();
}

class _CategoryDocsTabState extends State<CategoryDocsTab> with AutomaticKeepAliveClientMixin {
  static const _pageSize = 12;

  DocPage? _docs;
  Object? _error;
  bool _loading = false;
  String _search = '';
  String _subType = 'ALL';
  String _status = 'ALL';
  EntityOption? _entity;
  List<EntityOption> _entities = const [];
  int _page = 0;

  _TabSpec get _spec => _tabSpecs[widget.category]!;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
    _loadEntities();
  }

  Future<void> _loadEntities() async {
    try {
      final list = await DocumentsRepository.of(context).entities(widget.category);
      if (mounted) setState(() => _entities = list);
    } catch (_) {
      // The web's entity dropdown just stays empty when the lookup fails.
    }
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final page = await DocumentsRepository.of(context).documents(
        category: widget.category,
        subType: _subType == 'ALL' ? null : _subType,
        entityId: _entity?.id,
        status: _spec.statusAll == null || _status == 'ALL' ? null : _status,
        search: _search,
      );
      if (!mounted) return;
      setState(() {
        _docs = page;
        _page = 0;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_docs == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickEntity() async {
    final res = await showSearchPicker<EntityOption>(
      context,
      title: _spec.entityAll.replaceFirst('All ', 'Select '),
      items: _entities,
      labelOf: (e) => e.label,
      idOf: (e) => e.id,
      selectedId: _entity?.id,
    );
    if (res == null) return;
    setState(() => _entity = res.item);
    _reload();
  }

  Widget _chips<T>(List<(T, String)> options, T selected, ValueChanged<T> onSelect) => SizedBox(
    height: 44,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final (v, l) in options)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(label: Text(l), selected: selected == v, onSelected: (_) => onSelect(v)),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final spec = _spec;
    if (_docs == null) {
      if (_error == null) return const LoadingView();
      return MessageView.error(_error!, onRetry: _reload);
    }
    final docs = _docs!;
    final items = docs.items;
    final shown = docPageSlice(items, _page, _pageSize);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'doc-${widget.category}-fab',
        backgroundColor: c.action,
        foregroundColor: Colors.white,
        onPressed: () => _upload(context, 'category=${widget.category}', _reload),
        icon: const Icon(Icons.upload_rounded),
        label: Text(spec.uploadLabel),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
          children: [
            DocToolbar(
              onExport: (csv) => exportDocRows<DocItem>(
                context,
                rows: items,
                columns: spec.exportColumns,
                fileBase: spec.fileBase,
                noun: spec.noun,
                csv: csv,
              ),
            ),
            const SizedBox(height: 12),
            DocKpiRow(docTabKpis(widget.category, items, docs.total), icons: spec.kpiIcons),
            const SizedBox(height: 12),
            PanelCard(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PanelSearchField(
                    hint: spec.searchHint,
                    onChanged: (v) {
                      _search = v;
                      _reload();
                    },
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        InputChip(
                          showCheckmark: false,
                          avatar: Icon(spec.entityIcon, size: 16, color: _entity != null ? context.panel.action : null),
                          label: Text(_entity?.label ?? spec.entityAll),
                          selected: _entity != null,
                          onPressed: _pickEntity,
                          onDeleted: _entity == null
                              ? null
                              : () {
                                  setState(() => _entity = null);
                                  _reload();
                                },
                        ),
                      ],
                    ),
                  ),
                  _chips<String>(
                    [('ALL', 'All Document Types'), ...?docSubTypeFilters[widget.category]],
                    _subType,
                    (v) {
                      setState(() => _subType = v);
                      _reload();
                    },
                  ),
                  if (spec.statusAll != null)
                    _chips<String>(
                      [
                        ('ALL', spec.statusAll!),
                        ('VERIFIED', 'Verified'),
                        ('PENDING', 'Pending Review'),
                        ('REJECTED', 'Rejected'),
                      ],
                      _status,
                      (v) {
                        setState(() => _status = v);
                        _reload();
                      },
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
                    child: Row(
                      children: [
                        Text(
                          'Showing ${items.length} of ${docs.total}',
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                        const Spacer(),
                        if (_loading)
                          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      ],
                    ),
                  ),
                  if (items.isEmpty)
                    DocEmpty(icon: spec.entityIcon, title: spec.emptyTitle, hint: spec.emptyHint)
                  else
                    for (final d in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _CategoryDocCard(doc: d, category: widget.category, spec: spec, onChanged: _reload),
                      ),
                  DocPager(
                    page: _page,
                    count: items.length,
                    pageSize: _pageSize,
                    onPage: (p) => setState(() => _page = p),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of a category table (entity, type tag, title & reference,
/// status / expiry / media type, upload date, actions).
class _CategoryDocCard extends StatelessWidget {
  const _CategoryDocCard({required this.doc, required this.category, required this.spec, required this.onChanged});
  final DocItem doc;
  final String category;
  final _TabSpec spec;
  final Future<void> Function() onChanged;

  Widget _mediaTag() {
    final n = doc.fileCount;
    if (doc.isVideo) return DocTag(n > 1 ? '$n Videos' : 'Video', 'purple');
    if (doc.isImage) return DocTag(n > 1 ? '$n Images' : 'Image', 'blue');
    return DocTag(n > 1 ? '$n Docs' : 'Document', 'default');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final d = doc;
    final (typeLabel, typeColor) = docTypeTag(category, d.subType);
    final Widget? statusOrExpiry = switch (category) {
      'EMPLOYEE' => () {
        final (l, col) = docEmployeeStatusTag(d.status);
        return DocTag(l, col);
      }(),
      'VENDOR' => () {
        final (l, col) = docVendorStatusTag(d.status);
        return DocTag(l, col);
      }(),
      'VEHICLE' || 'ASSET' => ExpiryTag(doc: d),
      'CUSTOMER' => _mediaTag(),
      _ => null,
    };
    final leading = category == 'EMPLOYEE'
        ? CircleAvatar(
            radius: 18,
            backgroundColor: const Color(0x1A0284C7),
            child: Text(
              d.entityName.isEmpty ? 'E' : d.entityName.substring(0, 1).toUpperCase(),
              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: const Color(0xFF0284C7)),
            ),
          )
        : _IconBox(icon: spec.entityIcon, color: const Color(0xFF0284C7));
    return PanelCard(
      onTap: () => showDocumentPreview(context, d),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.entityName.isEmpty ? spec.entityFallback : d.entityName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(
                  d.uploadedByName.isEmpty ? spec.uploaderFallback : 'Uploaded by ${d.uploadedByName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      d.title,
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: const Color(0xFF0284C7)),
                    ),
                    if (d.fileCount > 1) DocTag('${d.fileCount} files', 'blue'),
                  ],
                ),
                if (d.documentNumber.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      category == 'EMPLOYEE' ? 'Ref: ${d.documentNumber}' : d.documentNumber,
                      style: AppFonts.panel(size: 11, color: c.textMuted).copyWith(fontFamily: 'monospace'),
                    ),
                  ),
                DocThumbStrip(files: d.rawFiles),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DocTag(typeLabel, typeColor),
                    ?statusOrExpiry,
                    if (category != 'VEHICLE')
                      MiniTag(
                        d.createdAt == null ? '—' : docLocaleDate(d.createdAt),
                        color: c.textSecondary,
                        icon: Icons.schedule_rounded,
                      ),
                  ],
                ),
              ],
            ),
          ),
          DocActionsButton(
            previewLabel: 'Preview (${d.fileCount} files)',
            onSelected: (a) => runDocAction(
              context,
              d,
              a,
              onChanged: onChanged,
              deletedMessage: spec.deletedMessage,
              deleteFailedMessage: 'Failed to delete document',
            ),
          ),
        ],
      ),
    );
  }
}
