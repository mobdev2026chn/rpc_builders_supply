import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/json.dart';
import '../reports/ops_kit.dart';

// Models for /api/documents and /api/staff-reports (Document + StaffReport
// Mongo models), plus the live web's display maps and KPI formulas
// (DocumentHub / EmployeeDocuments / VehicleDocuments / CustomerDocuments /
// VendorDocuments / AssetDocuments / StaffReports in the deployed bundle).

class DocCategory {
  const DocCategory(this.key, this.tab, this.label, this.entityLabel, this.icon, this.hint);
  final String key;
  final String tab;
  final String label;
  final String entityLabel;
  final IconData icon;
  final String hint;
}

const docCategories = <DocCategory>[
  DocCategory(
    'EMPLOYEE',
    'employee',
    'Employee Documents',
    'Employee / Staff',
    Icons.badge_outlined,
    'Aadhaar, PAN, Degrees, Driving License, Voter ID',
  ),
  DocCategory(
    'VEHICLE',
    'vehicle',
    'Vehicle Documents',
    'Vehicle',
    Icons.local_shipping_outlined,
    'R.C Books, Insurance, Vehicle Photos, Fitness, PUC',
  ),
  DocCategory(
    'CUSTOMER',
    'customer',
    'Customer Documents',
    'Customer',
    Icons.groups_outlined,
    'GST Certificates, Site Pictures/Videos, Logos',
  ),
  DocCategory(
    'VENDOR',
    'vendor',
    'Vendor Documents',
    'Vendor',
    Icons.storefront_outlined,
    'GST, Permit Slips, Weighment Slips, Lab Reports',
  ),
  DocCategory(
    'ASSET',
    'assets',
    'Asset Management',
    'Asset / Inventory',
    Icons.precision_manufacturing_outlined,
    'Asset Photos, Purchase Invoices, Warranties',
  ),
  DocCategory(
    'GENERAL',
    'hub',
    'General Documents',
    '',
    Icons.folder_outlined,
    'Policies, legal and certificates',
  ),
];

DocCategory docCategory(String key) =>
    docCategories.firstWhere((c) => c.key == key.toUpperCase(), orElse: () => docCategories.last);

/// Upload modal's category picker labels (C7).
String docCategoryShortLabel(String key) => switch (key.toUpperCase()) {
  'EMPLOYEE' => 'Employee',
  'VEHICLE' => 'Vehicle',
  'CUSTOMER' => 'Customer',
  'VENDOR' => 'Vendor',
  'ASSET' => 'Asset',
  _ => 'General',
};

/// Antd tag colour of the hub's Category column.
String docCategoryTagColor(String key) => switch (key) {
  'EMPLOYEE' => 'blue',
  'VEHICLE' => 'orange',
  'CUSTOMER' => 'green',
  'VENDOR' => 'purple',
  'ASSET' => 'gold',
  _ => 'default',
};

/// Document types per category (value → label) of the upload / edit modals (w7 / O7).
const docSubTypes = <String, List<(String, String)>>{
  'EMPLOYEE': [
    ('AADHAAR', 'Aadhaar Card'),
    ('PAN', 'PAN Card'),
    ('EDUCATIONAL_CERTIFICATE', 'Educational Certificate'),
    ('DRIVING_LICENSE', 'Driving License'),
    ('VOTER_ID', 'Voter ID'),
    ('RESUME', 'Resume / CV'),
    ('OFFER_LETTER', 'Offer / Appointment Letter'),
    ('OTHER', 'Other Employee Doc'),
  ],
  'VEHICLE': [
    ('RC', 'R.C (Registration Certificate)'),
    ('INSURANCE', 'Insurance Policy'),
    ('VEHICLE_IMAGE', 'Vehicle Image / Photo'),
    ('FITNESS', 'Fitness Certificate'),
    ('POLLUTION', 'Pollution Under Control (PUC)'),
    ('ROAD_TAX', 'Road Tax Receipt'),
    ('PERMIT', 'Permit Slip'),
    ('OTHER', 'Other Vehicle Doc'),
  ],
  'CUSTOMER': [
    ('GST_CERTIFICATE', 'GST Certificate'),
    ('SITE_MEDIA', 'Site Pictures / Videos'),
    ('LOGO', 'Company Logo Image'),
    ('AGREEMENT', 'Client Agreement / Work Order'),
    ('QUOTATION', 'Quotation / RFQ Document'),
    ('OTHER', 'Other Customer Doc'),
  ],
  'VENDOR': [
    ('GST_CERTIFICATE', 'GST Certificate'),
    ('PERMIT_SLIP', 'Permit Slip'),
    ('WEIGHMENT_SLIP', 'Weighment Slip'),
    ('LAB_REPORT', 'Lab Reports'),
    ('VENDOR_CONTRACT', 'Vendor Contract / Agreement'),
    ('OTHER', 'Other Vendor Doc'),
  ],
  'ASSET': [
    ('ASSET_IMAGE', 'Asset Photo / Image'),
    ('INVOICE', 'Purchase Invoice'),
    ('WARRANTY', 'Warranty Card / Certificate'),
    ('MAINTENANCE_LOG', 'Maintenance / Service Record'),
    ('CALIBRATION', 'Calibration Certificate'),
    ('OTHER', 'Other Asset Doc'),
  ],
  'GENERAL': [
    ('POLICY', 'Policy Document'),
    ('LEGAL', 'Legal Document'),
    ('CERTIFICATE', 'General Certificate'),
    ('OTHER', 'Other Document'),
  ],
};

String docSubTypeLabel(String category, String value) {
  for (final (v, l) in docSubTypes[category.toUpperCase()] ?? const <(String, String)>[]) {
    if (v == value) return l;
  }
  return value.isEmpty ? '—' : value.replaceAll('_', ' ');
}

/// "All Document Types" filter options of each category tab (their labels
/// differ from the upload modal's, and Vehicle has no Road Tax option).
const docSubTypeFilters = <String, List<(String, String)>>{
  'EMPLOYEE': [
    ('AADHAAR', 'Aadhaar Card'),
    ('PAN', 'PAN Card'),
    ('EDUCATIONAL_CERTIFICATE', 'Educational Certificate'),
    ('DRIVING_LICENSE', 'Driving License'),
    ('VOTER_ID', 'Voter ID'),
    ('RESUME', 'Resume / CV'),
    ('OFFER_LETTER', 'Offer Letter'),
    ('OTHER', 'Other Employee Doc'),
  ],
  'VEHICLE': [
    ('RC', 'R.C (Registration Certificate)'),
    ('INSURANCE', 'Insurance Policy'),
    ('VEHICLE_IMAGE', 'Vehicle Image / Photo'),
    ('FITNESS', 'Fitness Certificate'),
    ('POLLUTION', 'PUC Certificate'),
    ('PERMIT', 'Permit Slip'),
    ('OTHER', 'Other Vehicle Doc'),
  ],
  'CUSTOMER': [
    ('GST_CERTIFICATE', 'GST Certificate'),
    ('SITE_MEDIA', 'Site Pictures / Videos'),
    ('LOGO', 'Company Logo Image'),
    ('AGREEMENT', 'Client Agreement / Contract'),
    ('QUOTATION', 'Quotation / RFQ Document'),
    ('OTHER', 'Other Customer Doc'),
  ],
  'VENDOR': [
    ('GST_CERTIFICATE', 'GST Certificate'),
    ('PERMIT_SLIP', 'Permit Slip'),
    ('WEIGHMENT_SLIP', 'Weighment Slip'),
    ('LAB_REPORT', 'Lab Test Report'),
    ('VENDOR_CONTRACT', 'Vendor Agreement'),
    ('OTHER', 'Other Vendor Doc'),
  ],
  'ASSET': [
    ('ASSET_IMAGE', 'Asset Photo / Image'),
    ('INVOICE', 'Purchase Invoice'),
    ('WARRANTY', 'Warranty Card'),
    ('MAINTENANCE_LOG', 'Maintenance Log'),
    ('CALIBRATION', 'Calibration Certificate'),
    ('OTHER', 'Other Asset Doc'),
  ],
};

/// Type tag (label, antd colour) of each category tab's table (V7 / K7 / Z7 / n9 / h9).
/// Unknown values fall back to the map's OTHER entry, as on the web.
const _docTypeTags = <String, Map<String, (String, String)>>{
  'EMPLOYEE': {
    'AADHAAR': ('Aadhaar Card', 'blue'),
    'PAN': ('PAN Card', 'purple'),
    'EDUCATIONAL_CERTIFICATE': ('Degree / Certificate', 'green'),
    'DRIVING_LICENSE': ('Driving License', 'gold'),
    'VOTER_ID': ('Voter ID', 'cyan'),
    'RESUME': ('Resume / CV', 'geekblue'),
    'OFFER_LETTER': ('Offer Letter', 'magenta'),
    'OTHER': ('Other', 'default'),
  },
  'VEHICLE': {
    'RC': ('R.C (Registration)', 'blue'),
    'INSURANCE': ('Insurance Policy', 'green'),
    'VEHICLE_IMAGE': ('Vehicle Photo', 'purple'),
    'FITNESS': ('Fitness Certificate', 'orange'),
    'POLLUTION': ('PUC Certificate', 'cyan'),
    'ROAD_TAX': ('Road Tax', 'gold'),
    'PERMIT': ('Permit', 'geekblue'),
    'OTHER': ('Other', 'default'),
  },
  'CUSTOMER': {
    'GST_CERTIFICATE': ('GST Certificate', 'blue'),
    'SITE_MEDIA': ('Site Photos & Videos', 'purple'),
    'LOGO': ('Company Logo', 'green'),
    'AGREEMENT': ('Client Agreement', 'gold'),
    'QUOTATION': ('Quotation / RFQ', 'cyan'),
    'OTHER': ('Other', 'default'),
  },
  'VENDOR': {
    'GST_CERTIFICATE': ('GST Certificate', 'blue'),
    'PERMIT_SLIP': ('Permit Slip', 'green'),
    'WEIGHMENT_SLIP': ('Weighment Slip', 'orange'),
    'LAB_REPORT': ('Lab Test Report', 'purple'),
    'VENDOR_CONTRACT': ('Vendor Agreement / PO', 'gold'),
    'OTHER': ('Other', 'default'),
  },
  'ASSET': {
    'ASSET_IMAGE': ('Asset Photo / Image', 'blue'),
    'INVOICE': ('Purchase Invoice', 'green'),
    'WARRANTY': ('Warranty Card', 'gold'),
    'MAINTENANCE_LOG': ('Maintenance Log', 'purple'),
    'CALIBRATION': ('Calibration Certificate', 'cyan'),
    'OTHER': ('Other', 'default'),
  },
};

/// (label, antd colour) of a document type in a category tab.
(String, String) docTypeTag(String category, String subType) {
  final map = _docTypeTags[category.toUpperCase()];
  if (map == null) return (subType.isEmpty ? 'General' : subType, 'cyan');
  return map[subType] ?? map['OTHER']!;
}

const docStatuses = ['VERIFIED', 'PENDING', 'REJECTED', 'EXPIRED'];

/// Labels of the upload / edit modal's "Verification Status" options.
String docStatusLabel(String s) => switch (s.toUpperCase()) {
  'VERIFIED' => 'Verified',
  'PENDING' => 'Pending Review',
  'REJECTED' => 'Rejected',
  'EXPIRED' => 'Expired',
  _ => s.isEmpty ? '—' : s,
};

/// Status tag (label, antd colour) of the hub table.
(String, String) docHubStatusTag(String s) => switch (s) {
  'VERIFIED' => ('Verified', 'success'),
  'PENDING' => ('Pending', 'warning'),
  'REJECTED' => ('Rejected', 'error'),
  'EXPIRED' => ('Expired', 'magenta'),
  _ => (s.isEmpty ? 'General' : s, 'default'),
};

/// Verification tag of the Employee tab.
(String, String) docEmployeeStatusTag(String s) => switch (s) {
  'VERIFIED' => ('Verified', 'success'),
  'PENDING' => ('Pending', 'warning'),
  'REJECTED' => ('Rejected', 'error'),
  _ => (s.isEmpty ? 'General' : s, 'default'),
};

/// Status tag of the Vendor tab (anything not verified / rejected is "Pending").
(String, String) docVendorStatusTag(String s) => switch (s) {
  'VERIFIED' => ('Verified', 'success'),
  'REJECTED' => ('Rejected', 'error'),
  _ => ('Pending', 'warning'),
};

/// Status tag colour of the preview modal (raw status text).
String docPreviewStatusColor(String s) => switch (s) {
  'VERIFIED' => 'success',
  'PENDING' => 'warning',
  'REJECTED' => 'error',
  'EXPIRED' => 'magenta',
  _ => 'default',
};

/// The web's byte formatter: `0 KB` for empty, else 2-decimal value with
/// trailing zeros trimmed (`15 MB`, `1.5 KB`, `234.38 KB`).
String docSizeLabel(num? bytes) {
  final b = (bytes ?? 0).toDouble();
  if (b <= 0) return '0 KB';
  const units = ['Bytes', 'KB', 'MB', 'GB'];
  final i = math.min(units.length - 1, (math.log(b) / math.log(1024)).floor());
  final v = double.parse((b / math.pow(1024, i)).toStringAsFixed(2));
  final text = v == v.truncateToDouble() ? v.toStringAsFixed(0) : '$v';
  return '$text ${units[i]}';
}

/// `new Date(x).toLocaleDateString('en-IN')` → `5/1/2026`.
String docLocaleDate(DateTime? d) => d == null ? '—' : DateFormat('d/M/yyyy').format(d);

/// `new Date(x).toLocaleString('en-IN')` → `5/1/2026, 3:04:05 pm`.
String docLocaleDateTime(DateTime? d) =>
    d == null ? 'N/A' : '${DateFormat('d/M/yyyy').format(d)}, ${DateFormat('h:mm:ss a').format(d).toLowerCase()}';

/// `dayjs(x).format('YYYY-MM-DD')` used by the exports.
String docYmd(DateTime? d) => d == null ? '' : DateFormat('yyyy-MM-dd').format(d);

class DocFile {
  const DocFile({
    required this.fileUrl,
    this.fileKey = '',
    required this.fileName,
    this.fileType = '',
    this.fileSize = 0,
  });

  factory DocFile.fromJson(Json j) => DocFile(
    fileUrl: str(j, const ['fileUrl', 'url']),
    fileKey: str(j, const ['fileKey', 'key']),
    fileName: str(j, const ['fileName', 'name'], 'File'),
    fileType: str(j, const ['fileType', 'mimetype']),
    fileSize: numOr(j, const ['fileSize', 'size']),
  );

  final String fileUrl;
  final String fileKey;
  final String fileName;
  final String fileType;
  final num fileSize;

  bool get isImage => looksLikeImage(fileName.isEmpty ? fileUrl : fileName, fileType);
  bool get isVideo => fileType.startsWith('video/') || RegExp(r'\.(mp4|webm|mov|ogg|mkv)$', caseSensitive: false).hasMatch(fileName);
  bool get isPdf => fileType.toLowerCase() == 'application/pdf' || fileName.toLowerCase().endsWith('.pdf');

  Json toJson() => {
    'fileUrl': fileUrl,
    'fileKey': fileKey,
    'fileName': fileName,
    'fileType': fileType,
    'fileSize': fileSize,
  };
}

/// Expiry state used for tags and the Vehicle tab KPIs (30-day window).
enum ExpiryState { none, valid, soon, expired }

/// `Math.ceil((expiry - now) / 1 day)` — the web's days-to-expiry.
int? docDaysToExpiry(DateTime? expiry, [DateTime? now]) {
  if (expiry == null) return null;
  final ms = expiry.millisecondsSinceEpoch - (now ?? DateTime.now()).millisecondsSinceEpoch;
  return (ms / Duration.millisecondsPerDay).ceil();
}

ExpiryState docExpiryState(DateTime? expiry, [DateTime? now]) {
  final d = docDaysToExpiry(expiry, now);
  if (d == null) return ExpiryState.none;
  if (d < 0) return ExpiryState.expired;
  if (d <= 30) return ExpiryState.soon;
  return ExpiryState.valid;
}

class DocItem {
  DocItem(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get title => str(raw, const ['title']);
  String get category => str(raw, const ['category'], 'GENERAL').toUpperCase();
  String get subType => str(raw, const ['subType', 'documentType']);
  String get subTypeLabel => docSubTypeLabel(category, subType);
  String get documentNumber => str(raw, const ['documentNumber']);
  String get entityId => idOf(raw['entityId']);
  String get entityModel => str(raw, const ['entityModel']);
  String get entityName => str(raw, const ['entityName']);
  String get fileUrl => str(raw, const ['fileUrl']);
  String get fileKey => str(raw, const ['fileKey']);
  String get fileName => str(raw, const ['fileName']);
  String get fileType => str(raw, const ['fileType']);
  num get fileSize => numOr(raw, const ['fileSize']);
  DateTime? get issueDate => dateOrNull(raw, const ['issueDate']);
  DateTime? get expiryDate => dateOrNull(raw, const ['expiryDate']);

  /// Raw status (the web compares it as stored, e.g. `VERIFIED`).
  String get status => str(raw, const ['status']);
  String get notes => str(raw, const ['notes']);
  String get uploadedByName => str(raw, const ['uploadedByName', 'uploadedBy.fullName']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  List<String> get tags => (raw['tags'] is List ? raw['tags'] as List : const []).map((e) => '$e').toList();

  /// `files` of the record, or the single legacy `fileUrl` (preview / edit modals).
  List<DocFile> get files {
    final list = asJsonList(raw['files']).map(DocFile.fromJson).toList();
    if (list.isNotEmpty) return list;
    if (fileUrl.isEmpty) return const [];
    return [
      DocFile(
        fileUrl: fileUrl,
        fileKey: fileKey,
        fileName: fileName.isEmpty ? 'document' : fileName,
        fileType: fileType.isEmpty ? 'application/pdf' : fileType,
        fileSize: fileSize,
      ),
    ];
  }

  /// `files?.length || 1` — the "N files" tags of the lists.
  int get fileCount {
    final n = asJsonList(raw['files']).length;
    return n == 0 ? 1 : n;
  }

  /// The raw `files` array (thumbnail strip, shown only when it has 2+).
  List<DocFile> get rawFiles => asJsonList(raw['files']).map(DocFile.fromJson).toList();

  int? get daysToExpiry => docDaysToExpiry(expiryDate);
  ExpiryState get expiryState => docExpiryState(expiryDate);

  bool get isVideo => fileType.startsWith('video/');
  bool get isImage => fileType.startsWith('image/');
  bool get isPdf => fileType.contains('pdf');

  /// Image / Video / Document — the Customer tab's media classification
  /// (by the record's `fileType`, LOGO counts as an image).
  String get mediaKind {
    if (isVideo) return 'Video';
    if (isImage || subType == 'LOGO') return 'Image';
    return 'Document';
  }
}

class DocPage {
  const DocPage(this.items, this.total, this.totalPages);
  final List<DocItem> items;
  final int total;
  final int totalPages;
}

class DocStats {
  DocStats(this.raw);
  final Json raw;

  int get totalDocs => numOr(raw, const ['totalDocs']).toInt();
  num get totalStorageBytes => numOr(raw, const ['totalStorageBytes']);
  int get expiringSoon => numOr(raw, const ['expiringSoon']).toInt();
  int get expired => numOr(raw, const ['expired']).toInt();
  int categoryCount(String key) => numOr(raw, ['categoryCounts.$key']).toInt();
  num categorySize(String key) => numOr(raw, ['categorySizes.$key']);
  int statusCount(String key) => numOr(raw, ['statusCounts.$key']).toInt();
  List<DocItem> get recentUploads => asJsonList(raw['recentUploads']).map(DocItem.new).toList();
}

/// Row of GET /documents/entities-lookup.
class EntityOption {
  EntityOption(this.raw);
  final Json raw;
  String get id => str(raw, const ['value', 'id', '_id']);
  String get label => str(raw, const ['label', 'name'], 'Item');
  String get name => str(raw, const ['name']);
  String get model => str(raw, const ['model']);
  String get department => str(raw, const ['department']);
}

// ─── Category tab KPIs (the tabs' useMemo, over the loaded rows) ─────────────

/// One KPI card: title, value and the small subtitle under it.
typedef DocKpiValue = (String, int, String);

/// `total: data.total || items.length`.
int docTabTotal(int total, List<DocItem> items) => total != 0 ? total : items.length;

List<DocKpiValue> docTabKpis(String category, List<DocItem> items, int total, [DateTime? now]) {
  final t = docTabTotal(total, items);
  int count(bool Function(DocItem) test) => items.where(test).length;
  switch (category) {
    case 'VEHICLE':
      var expired = 0, soon = 0, valid = 0;
      for (final d in items) {
        switch (docExpiryState(d.expiryDate, now)) {
          case ExpiryState.expired:
            expired++;
          case ExpiryState.soon:
            soon++;
          case ExpiryState.valid:
            valid++;
          case ExpiryState.none:
            break;
        }
      }
      return [
        ('Total Documents', t, 'Records'),
        ('Valid Documents', valid, 'Compliant'),
        ('Expiring Soon', soon, 'Within 30d'),
        ('Expired', expired, 'Action Needed'),
      ];
    case 'CUSTOMER':
      return [
        ('Total Files', t, 'Records'),
        ('Documents', count((d) => d.mediaKind == 'Document'), 'PDFs'),
        ('Images', count((d) => d.mediaKind == 'Image'), 'Photos'),
        ('Videos', count((d) => d.mediaKind == 'Video'), 'Walkthroughs'),
      ];
    case 'ASSET':
      return [
        ('Total Documents', t, 'Records'),
        ('Asset Photos', count((d) => d.subType == 'ASSET_IMAGE'), 'Images'),
        ('Invoices & Warranty', count((d) => d.subType == 'INVOICE' || d.subType == 'WARRANTY'), 'Docs'),
        ('Maintenance Logs', count((d) => d.subType == 'MAINTENANCE_LOG'), 'Service'),
      ];
    default:
      return [
        ('Total Documents', t, 'Records'),
        ('Verified', count((d) => d.status == 'VERIFIED'), 'Approved'),
        ('Pending Review', count((d) => d.status == 'PENDING'), 'Awaiting'),
        ('Rejected', count((d) => d.status == 'REJECTED'), 'Attention'),
      ];
  }
}

// ─── Staff reports ───────────────────────────────────────────────────────────

/// Report Category options of the report modal (value → label).
const staffReportTypes = <(String, String)>[
  ('DAILY_REPORT', 'Daily Work Report'),
  ('WEEKLY_SCHEDULE', 'Weekly Schedule / Plan'),
  ('ORDER_SHEET', 'Order Sheet / Client Orders'),
  ('EXPENSE_SHEET', 'Staff Expense Sheet'),
  ('OTHER', 'Other Staff Report'),
];

/// "All Types" filter of the Staff Reports tab (no "Other" option on the web).
const staffReportTypeFilters = <(String, String)>[
  ('DAILY_REPORT', 'Daily Report'),
  ('WEEKLY_SCHEDULE', 'Weekly Schedule'),
  ('ORDER_SHEET', 'Order Sheet'),
  ('EXPENSE_SHEET', 'Expense Sheet'),
];

/// Report type tag label (w3e); unknown types show the raw value.
String staffReportTypeLabel(String v) => switch (v) {
  'DAILY_REPORT' => 'Daily Work Report',
  'WEEKLY_SCHEDULE' => 'Weekly Schedule',
  'ORDER_SHEET' => 'Order Sheet',
  'EXPENSE_SHEET' => 'Expense Sheet',
  _ => v,
};

/// Antd colour of the report type tag.
String staffReportTypeColor(String v) => switch (v) {
  'DAILY_REPORT' => 'blue',
  'WEEKLY_SCHEDULE' => 'purple',
  'ORDER_SHEET' => 'green',
  'EXPENSE_SHEET' => 'gold',
  _ => 'default',
};

const staffReportStatuses = ['SUBMITTED', 'REVIEWED', 'APPROVED', 'REJECTED'];

/// Status filter / modal option labels.
String staffReportStatusLabel(String s) => switch (s) {
  'SUBMITTED' => 'Submitted',
  'REVIEWED' => 'Reviewed',
  'APPROVED' => 'Approved',
  'REJECTED' => 'Needs Revision',
  _ => s.isEmpty ? '—' : s,
};

/// Status tag (label, antd colour) of the list and details drawer (T3e).
(String, String) staffReportStatusTag(String s) => switch (s) {
  'APPROVED' => ('Approved', 'success'),
  'REVIEWED' => ('Reviewed', 'cyan'),
  'SUBMITTED' => ('Submitted', 'warning'),
  'REJECTED' => ('Revision Req.', 'error'),
  _ => (s, 'default'),
};

const orderLineStatuses = ['Pending', 'Processing', 'Dispatched', 'Delivered'];

class OrderLine {
  OrderLine({
    this.orderId = '',
    this.clientName = '',
    this.itemsCount = 1,
    this.amount = 0,
    this.status = 'Pending',
    this.remarks = '',
  });
  factory OrderLine.fromJson(Json j) => OrderLine(
    orderId: str(j, const ['orderId']),
    clientName: str(j, const ['clientName']),
    itemsCount: numOr(j, const ['itemsCount'], 1),
    amount: numOr(j, const ['amount']),
    status: str(j, const ['status'], 'Pending'),
    remarks: str(j, const ['remarks']),
  );
  String orderId;
  String clientName;
  num itemsCount;
  num amount;
  String status;
  String remarks;

  Json toJson() => {
    'orderId': orderId,
    'clientName': clientName,
    'itemsCount': itemsCount,
    'amount': amount,
    'status': status,
    'remarks': remarks,
  };
}

class StaffReport {
  StaffReport(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeId => idOf(raw['employeeId']);
  String get employeeName => str(raw, const ['employeeName']);
  String get department => str(raw, const ['department']);
  String get reportType => str(raw, const ['reportType'], 'DAILY_REPORT');
  DateTime? get reportDate => dateOrNull(raw, const ['reportDate']);
  String get title => str(raw, const ['title']);
  String get summary => str(raw, const ['summary']);
  List<String> get tasksCompleted => _strings(raw['tasksCompleted']);
  List<String> get plannedTasks => _strings(raw['plannedTasks']);
  List<OrderLine> get orderSheet => asJsonList(raw['orderSheetData']).map(OrderLine.fromJson).toList();
  List<DocFile> get attachments => asJsonList(raw['attachments']).map(DocFile.fromJson).toList();
  String get status => str(raw, const ['status'], 'SUBMITTED');
  String get feedback => str(raw, const ['feedback']);
  String get reviewedByName => str(raw, const ['reviewedByName']);
  DateTime? get reviewedAt => dateOrNull(raw, const ['reviewedAt']);

  static List<String> _strings(dynamic v) => v is List ? v.map((e) => '$e').toList() : const [];
}

class StaffReportStats {
  StaffReportStats(this.raw);
  final Json raw;
  int get totalReports => numOr(raw, const ['totalReports']).toInt();
  int get todayReports => numOr(raw, const ['todayReports']).toInt();
  int get activeStaffCount => numOr(raw, const ['activeStaffCount']).toInt();
  int byType(String k) => numOr(raw, ['byType.$k']).toInt();
  int byStatus(String k) => numOr(raw, ['byStatus.$k']).toInt();

  /// The value at [path] when the server sent one (JS `??` semantics).
  int? maybe(String path) {
    final v = pick(raw, path);
    return v is num ? v.toInt() : null;
  }
}

/// The Staff Reports tab's KPI cards (stats with fallbacks to the loaded rows).
List<DocKpiValue> staffReportKpis(StaffReportStats? stats, List<StaffReport> items) {
  int countType(Set<String> types) => items.where((r) => types.contains(r.reportType)).length;
  final weekly = (stats?.maybe('byType.WEEKLY_SCHEDULE') ?? 0) + (stats?.maybe('byType.ORDER_SHEET') ?? 0);
  return [
    ('Total Reports Logged', stats?.maybe('totalReports') ?? items.length, 'Records'),
    ("Today's Submissions", stats?.maybe('todayReports') ?? 0, 'Today'),
    ('Daily Reports', stats?.maybe('byType.DAILY_REPORT') ?? countType(const {'DAILY_REPORT'}), 'Logs'),
    ('Weekly & Orders', weekly != 0 ? weekly : countType(const {'WEEKLY_SCHEDULE', 'ORDER_SHEET'}), 'Reports'),
  ];
}
