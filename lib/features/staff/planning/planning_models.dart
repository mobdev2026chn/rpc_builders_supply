import '../../../core/utils/json.dart';
import '../reports/ops_kit.dart';

// Models for /api/planning (PlanningLead + PlanningWork Mongo models) and the
// option lists / tag rules of the live web planning pages (E9, U3e, Z3e, r6e
// and their modals _9, C9, b9, N9, j9, e6e).

/// Lead modal (`_9`) building / property types (N3e).
const planningBuildingTypes = [
  'Residential',
  'Commercial',
  'Industrial',
  'Villa',
  'Apartment',
  'Renovation',
  'Interior',
  'Other',
];

/// Leads page "All Property Types" filter (V3e — no "Other").
const leadFilterBuildingTypes = [
  'Residential',
  'Commercial',
  'Industrial',
  'Villa',
  'Apartment',
  'Renovation',
  'Interior',
];

/// Priority options in the web selects (filter order: Urgent → Low).
const planningPriorities = ['Low', 'Medium', 'High', 'Urgent'];
const planningPriorityFilter = ['Urgent', 'High', 'Medium', 'Low'];

/// Pipeline stages (k9): stored value, kanban / filter label, column colour.
const planningLeadStatuses = <(String, String, int)>[
  ('New', 'New Lead', 0xFF0284C7),
  ('Contacted', 'Contacted', 0xFF2563EB),
  ('Requirement Analysis', 'Requirements', 0xFF7C3AED),
  ('Site Visit Scheduled', 'Site Visit', 0xFF9333EA),
  ('Quotation Sent', 'Quotation Sent', 0xFFD97706),
  ('Negotiation', 'Negotiation', 0xFFEA580C),
  ('Converted', 'Converted', 0xFF16A34A),
  ('Dropped', 'Dropped', 0xFFDC2626),
];

String planningLeadStatusLabel(String v) =>
    planningLeadStatuses.firstWhere((s) => s.$1 == v, orElse: () => (v, v, 0)).$2;

/// "Pipeline Status" select of the edit-lead modal (only "New" is relabelled).
String leadFormStatusLabel(String v) => v == 'New' ? 'New Lead' : v;

/// Services Required (P3e).
const planningServices = [
  '2D Floor Plan',
  '3D Elevation & Render',
  'Structural Design & Column Layout',
  'Interior Architecture',
  'Municipality / DTCP Approval Drawing',
  'Estimation & BOQ',
  'Site Survey & Valuation',
  'Landscape Architecture',
];

/// Interaction Medium (L3e).
const followUpTypes = ['Phone Call', 'WhatsApp', 'In-Person Meeting', 'Site Visit', 'Email', 'Video Call'];

const followUpStatuses = <(String, String)>[
  ('Completed', 'Completed'),
  ('Pending', 'Pending / Scheduled'),
  ('Rescheduled', 'Rescheduled'),
  ('Cancelled', 'Cancelled'),
];

/// Job Work Type options of the assign-work modal (y9).
const jobWorkTypes = [
  '2D Architectural Floor Plan',
  '3D Elevation & Photorealistic Render',
  'Structural Column & Footing Layout',
  'Interior 3D View & Lighting Plan',
  'Municipality / DTCP Approval Plan Set',
  'Plumbing & Electrical Working Drawings',
  'Estimation, BOQ & Material Takeoff',
  'Site Survey & Contour Mapping',
];

/// "All Job Work Types" filter of the work-orders page (X3e — no survey).
const workOrderFilterJobTypes = [
  '2D Architectural Floor Plan',
  '3D Elevation & Photorealistic Render',
  'Structural Column & Footing Layout',
  'Interior 3D View & Lighting Plan',
  'Municipality / DTCP Approval Plan Set',
  'Plumbing & Electrical Working Drawings',
  'Estimation, BOQ & Material Takeoff',
];

/// "All Statuses" filter of the work-orders page (Y3e).
const workOrderFilterStatuses = [
  'Assigned',
  'In Progress',
  'Submitted',
  'Revision Requested',
  'Approved',
  'Completed',
  'On Hold',
];

/// Status filter of the job-worker portal (value, label).
const myTaskStatusFilters = <(String, String)>[
  ('Assigned', 'Newly Assigned'),
  ('In Progress', 'In Progress'),
  ('Submitted', 'Submitted (In Review)'),
  ('Revision Requested', 'Revision Requested'),
  ('Approved', 'Approved / Completed'),
];

/// Building Category of the assign-work modal.
const workBuildingCategories = ['Residential', 'Commercial', 'Villa', 'Apartment', 'Industrial', 'Interior'];

// ─── Tags (label + antd colour name or hex) ─────────────────────────────────

/// Leads page pipeline tag (U3e).
(String, String) leadStatusTag(String s) => switch (s) {
  'New' => ('New Lead', 'cyan'),
  'Contacted' => ('Contacted', 'blue'),
  'Requirement Analysis' => ('Requirements', 'geekblue'),
  'Site Visit Scheduled' => ('Site Visit', 'purple'),
  'Quotation Sent' => ('Quotation Sent', 'orange'),
  'Negotiation' => ('Negotiation', 'volcano'),
  'Converted' => ('Converted', 'green'),
  'Dropped' => ('Dropped', 'red'),
  _ => (s, 'default'),
};

/// Overview "Recent Planning Leads" tag colour (the raw status is shown).
String overviewLeadStatusColor(String s) => switch (s) {
  'New' => 'cyan',
  'Contacted' || 'Site Visit Scheduled' => 'processing',
  'Converted' => 'success',
  'Dropped' => 'error',
  _ => 'default',
};

/// Priority tag: anything but Urgent / High / Medium shows "Low".
(String, String) priorityTag(String p) => switch (p) {
  'Urgent' => ('Urgent', '#f5222d'),
  'High' => ('High', '#fa8c16'),
  'Medium' => ('Medium', '#1890ff'),
  _ => ('Low', '#52c41a'),
};

/// Work-order status tag of the admin hub (Z3e): unknown statuses show "Assigned".
(String, String) workStatusTag(String s) => switch (s) {
  'Approved' || 'Completed' => (s, 'green'),
  'Submitted' => ('Submitted for Review', 'blue'),
  'In Progress' => ('In Progress', 'processing'),
  'Revision Requested' => ('Revision Requested', 'orange'),
  'On Hold' => ('On Hold', 'warning'),
  _ => ('Assigned', 'default'),
};

/// Colour of the raw-status tag in the details drawer (N9); the overview uses
/// the same colours without the On Hold case.
String workStatusColorName(String s, {bool onHold = true}) => switch (s) {
  'Approved' || 'Completed' => 'green',
  'Submitted' => 'blue',
  'In Progress' => 'processing',
  'Revision Requested' => 'orange',
  'On Hold' when onHold => 'warning',
  _ => 'default',
};

/// Job-worker portal status tag (r6e).
(String, String) workerStatusTag(String s) => switch (s) {
  'Approved' || 'Completed' => ('Approved / Done', 'green'),
  'Submitted' => ('Under Admin Review', 'blue'),
  'In Progress' => ('In Progress', 'processing'),
  'Revision Requested' => ('Revision Needed', 'orange'),
  'On Hold' => ('On Hold', 'warning'),
  _ => ('New Assigned', 'default'),
};

/// Submission review tag (N9).
String reviewStatusColorName(String s) => switch (s) {
  'Approved' => 'green',
  'Revision Requested' => 'orange',
  _ => 'blue',
};

// ─── Formatting ──────────────────────────────────────────────────────────────

/// `${(size/1024/1024).toFixed(2)} MB`, or '' when the size is 0 / missing.
String planningFileMb(num size) => size > 0 ? '${(size / 1024 / 1024).toStringAsFixed(2)} MB' : '';

/// dayjs `fromNow()` with the default English locale and thresholds.
String dayjsFromNow(DateTime date, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final ms = date.difference(ref).inMilliseconds;
  final months = _monthDiff(date, ref);
  // dayjs relativeTime thresholds: (format, limit, unit diff or null = keep).
  final steps = <(String, int?, double?)>[
    ('a few seconds', 44, ms / 1000),
    ('a minute', 89, null),
    ('%d minutes', 44, ms / 60000),
    ('an hour', 89, null),
    ('%d hours', 21, ms / 3600000),
    ('a day', 35, null),
    ('%d days', 25, ms / 86400000),
    ('a month', 45, null),
    ('%d months', 10, months),
    ('a year', 17, null),
    ('%d years', null, months / 12),
  ];
  var result = 0.0;
  var text = '';
  for (var i = 0; i < steps.length; i++) {
    var step = steps[i];
    if (step.$3 != null) result = step.$3!;
    final abs = result.abs().round();
    if (step.$2 == null || abs <= step.$2!) {
      if (abs <= 1 && i > 0) step = steps[i - 1];
      text = step.$1.replaceAll('%d', '$abs');
      break;
    }
  }
  return result > 0 ? 'in $text' : '$text ago';
}

/// dayjs' fractional month difference (a − b).
double _monthDiff(DateTime a, DateTime b) {
  if (a.isBefore(b)) return -_monthDiff(b, a);
  final whole = (a.year - b.year) * 12 + (a.month - b.month);
  final anchor = _addMonths(b, whole);
  if (a.isBefore(anchor)) {
    final prev = _addMonths(b, whole - 1);
    return whole - 1 + a.difference(prev).inMilliseconds / anchor.difference(prev).inMilliseconds;
  }
  final next = _addMonths(b, whole + 1);
  return whole + a.difference(anchor).inMilliseconds / next.difference(anchor).inMilliseconds;
}

DateTime _addMonths(DateTime d, int months) {
  final m = d.month - 1 + months;
  final y = d.year + (m / 12).floor();
  final month = m % 12 + 1;
  final lastDay = DateTime(y, month + 1, 0).day;
  return DateTime(y, month, d.day > lastDay ? lastDay : d.day, d.hour, d.minute, d.second, d.millisecond);
}

// ─── Records ─────────────────────────────────────────────────────────────────

class PlanningFile {
  const PlanningFile({
    required this.name,
    required this.fileUrl,
    this.fileType = '',
    this.size = 0,
    this.category = '',
    this.uploadedAt,
    this.approvedAt,
  });

  factory PlanningFile.fromJson(Json j) => PlanningFile(
    name: str(j, const ['name', 'fileName']),
    fileUrl: str(j, const ['fileUrl', 'url']),
    fileType: str(j, const ['fileType']),
    size: numOr(j, const ['size', 'fileSize']),
    category: str(j, const ['category']),
    uploadedAt: dateOrNull(j, const ['uploadedAt']),
    approvedAt: dateOrNull(j, const ['approvedAt']),
  );

  final String name;
  final String fileUrl;
  final String fileType;
  final num size;
  final String category;
  final DateTime? uploadedAt;
  final DateTime? approvedAt;

  bool get isImage => looksLikeImage(name.isEmpty ? fileUrl : name, fileType);

  /// The web's `{name, fileUrl, fileType: fileType||'', size: size||0[, category]}`.
  Json toJson({String? category}) => {
    'name': name,
    'fileUrl': fileUrl,
    'fileType': fileType,
    'size': size,
    if ((category ?? this.category).isNotEmpty) 'category': category ?? this.category,
  };
}

class PlanningFollowUp {
  PlanningFollowUp(this.raw);
  final Json raw;
  DateTime? get followUpDate => dateOrNull(raw, const ['followUpDate']);
  String get followUpType => str(raw, const ['followUpType']);
  String get discussionNotes => str(raw, const ['discussionNotes']);
  DateTime? get nextFollowUpDate => dateOrNull(raw, const ['nextFollowUpDate']);
  String get status => str(raw, const ['status']);
}

class PlanningLead {
  PlanningLead(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get leadNumber => str(raw, const ['leadNumber']);
  String get clientName => str(raw, const ['clientName']);
  String get phone => str(raw, const ['phone']);
  String get email => str(raw, const ['email']);
  String get location => str(raw, const ['location']);
  String get buildingType => str(raw, const ['buildingType']);
  String get plotArea => str(raw, const ['plotArea']);
  List<String> get servicesRequired =>
      (raw['servicesRequired'] is List ? raw['servicesRequired'] as List : const [])
          .map((e) => '$e')
          .toList();
  num get estimatedBudget => numOr(raw, const ['estimatedBudget']);
  String get priority => str(raw, const ['priority']);
  String get status => str(raw, const ['status']);
  String get notes => str(raw, const ['notes']);
  bool get isConverted => boolOr(raw, const ['isConverted']);
  List<PlanningFollowUp> get followUps => asJsonList(raw['followUps']).map(PlanningFollowUp.new).toList();
  List<PlanningFile> get attachments => asJsonList(raw['attachments']).map(PlanningFile.fromJson).toList();

  /// `followUps[followUps.length-1]?.nextFollowUpDate`.
  DateTime? get nextFollowUp => followUps.isEmpty ? null : followUps.last.nextFollowUpDate;

  /// Kanban column: `(e.status||'New')`.
  String get kanbanStatus => status.isEmpty ? 'New' : status;
}

class PlanningSubmission {
  PlanningSubmission(this.raw);
  final Json raw;
  int get versionNumber => numOr(raw, const ['versionNumber'], 1).toInt();
  String get submittedBy => str(raw, const ['submittedBy.fullName']);
  DateTime? get submittedAt => dateOrNull(raw, const ['submittedAt']);
  String get workerNotes => str(raw, const ['workerNotes']);
  List<PlanningFile> get files => asJsonList(raw['files']).map(PlanningFile.fromJson).toList();
  String get reviewStatus => str(raw, const ['reviewStatus']);
  String get adminFeedback => str(raw, const ['adminFeedback']);
}

class WorkOrder {
  WorkOrder(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get workOrderNumber => str(raw, const ['workOrderNumber']);
  String get projectTitle => str(raw, const ['projectTitle']);
  String get clientName => str(raw, const ['clientName']);
  String get clientPhone => str(raw, const ['clientPhone']);
  String get projectLocation => str(raw, const ['projectLocation']);
  String get plotArea => str(raw, const ['plotArea']);
  String get buildingType => str(raw, const ['buildingType']);
  String get jobType => str(raw, const ['jobType']);
  String get assignedWorkerId => idOf(raw['assignedWorker']);
  String get assignedWorkerName => str(raw, const ['assignedWorker.fullName']);
  String get assignedWorkerImage => str(raw, const ['assignedWorker.profileImage']);
  String get assignedWorkerRole {
    final r = pick(raw, 'assignedWorker.role');
    return r is Map ? str(asJson(r), const ['name']) : '';
  }

  String get priority => str(raw, const ['priority']);
  DateTime? get deadline => dateOrNull(raw, const ['deadline']);
  String get workDescription => str(raw, const ['workDescription']);
  List<PlanningFile> get referenceDocs =>
      asJsonList(raw['adminReferenceDocs']).map(PlanningFile.fromJson).toList();
  String get status => str(raw, const ['status']);
  List<PlanningSubmission> get submissions =>
      asJsonList(raw['submissions']).map(PlanningSubmission.new).toList();
  List<PlanningFile> get finalDeliverables =>
      asJsonList(raw['finalDeliverables']).map(PlanningFile.fromJson).toList();
  num get payoutAmount => numOr(raw, const ['payoutAmount']);
  List<Json> get timeline => asJsonList(raw['timeline']);

  PlanningSubmission? get latestSubmission => submissions.isEmpty ? null : submissions.last;

  /// The list's "Review vN" button: the latest submission is Pending.
  bool get awaitingReview => latestSubmission?.reviewStatus == 'Pending';
  bool get isDone => status == 'Approved' || status == 'Completed';

  /// Deadline passed — the overview and details drawer ignore the status.
  bool get deadlinePassed => deadline != null && deadline!.isBefore(DateTime.now());

  /// Work-orders list / worker portal: passed and not Completed / Approved.
  bool get isOverdue => deadlinePassed && !isDone;
}

class PlanningWorker {
  PlanningWorker(this.raw);
  final Json raw;
  String get id => str(raw, const ['_id', 'id']);
  String get fullName => str(raw, const ['fullName']);
  String get profileImage => str(raw, const ['profileImage']);
  String get roleName => str(raw, const ['role.name']);
}

/// GET /planning/stats (`data.crm` / `data.works`).
class PlanningStats {
  PlanningStats(this.raw);
  final Json raw;
  int get totalLeads => numOr(raw, const ['crm.totalLeads']).toInt();
  int get newLeads => numOr(raw, const ['crm.newLeads']).toInt();
  num get conversionRate => numOr(raw, const ['crm.conversionRate']);
  int get todayFollowUps => numOr(raw, const ['crm.todayFollowUpsCount']).toInt();
  int get totalWorks => numOr(raw, const ['works.totalWorks']).toInt();
  int get activeWorks => numOr(raw, const ['works.activeWorks']).toInt();
  int get submittedWorks => numOr(raw, const ['works.submittedWorks']).toInt();
  int get revisionWorks => numOr(raw, const ['works.revisionWorks']).toInt();
}

/// The job-worker portal's four counters, computed from the loaded page (r6e).
class MyTaskKpis {
  const MyTaskKpis(this.active, this.revisions, this.review, this.done);

  factory MyTaskKpis.of(List<WorkOrder> tasks) => MyTaskKpis(
    tasks.where((t) => t.status == 'In Progress' || t.status == 'Assigned').length,
    tasks.where((t) => t.status == 'Revision Requested').length,
    tasks.where((t) => t.status == 'Submitted').length,
    tasks.where((t) => t.status == 'Approved' || t.status == 'Completed').length,
  );

  final int active;
  final int revisions;
  final int review;
  final int done;
}

/// Groups leads into the eight kanban columns (`(e.status||'New')===key`).
Map<String, List<PlanningLead>> kanbanColumns(List<PlanningLead> leads) => {
  for (final s in planningLeadStatuses) s.$1: [for (final l in leads) if (l.kanbanStatus == s.$1) l],
};

class PlanningPage<T> {
  const PlanningPage(this.items, this.total, this.totalPages);
  final List<T> items;
  final int total;
  final int totalPages;
}
