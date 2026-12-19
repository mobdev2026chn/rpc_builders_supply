import 'package:flutter/material.dart';

import '../../../core/utils/json.dart';
import '../../../data/models/app_user.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../core/theme/rpc_icons.dart';

// Light wrappers over the loosely-typed JSON returned by the lead, activity,
// assignment-rule and dashboard endpoints (Backend/src/models/lead.model.js,
// services/lead.service.js, services/indiamartLeadAssignment.service.js).

/// Static option lists and colours shared by the CRM core screens
/// (same values as GET /leads/enums and the web panel).
class CrmMeta {
  CrmMeta._();

  static const stages = ['New Lead', 'Contacted', 'Qualified', 'Proposal', 'Negotiation', 'Won', 'Lost'];
  static const priorities = ['Low', 'Medium', 'High', 'Urgent'];
  static const sources = ['whatsapp', 'indiamart', 'facebook', 'website', 'direct', 'referel', 'agent'];
  static const leadTypes = ['New', 'existing'];
  static const followupTypes = ['Phone Call', 'WhatsApp', 'Email', 'Meeting'];
  static const taskPriorities = ['Low', 'Medium', 'High'];
  static const ruleSources = ['indiamart', 'website', 'whatsapp'];
  static const allDistricts = 'All Districts';

  /// Standard channels shown in the source pickers (enum minus `agent`).
  static List<String> get standardSources => sources.where((s) => s != 'agent').toList();

  static String sourceLabel(String source) {
    final s = source.toLowerCase();
    if (s == 'referel' || s == 'referral') return 'Referral';
    if (s == 'indiamart' || s == 'indiamart lead') return 'IndiaMART';
    if (s == 'whatsapp') return 'WhatsApp';
    if (s.isEmpty) return 'Website';
    return s[0].toUpperCase() + s.substring(1);
  }

  static String leadTypeLabel(String type) => type.toLowerCase() == 'existing' ? 'Existing' : 'New';

  static Color stageColor(String stage) => switch (stage) {
    'New Lead' => const Color(0xFF6366F1),
    'Contacted' => const Color(0xFF0284C7),
    'Qualified' => const Color(0xFF0D9488),
    'Proposal' => const Color(0xFFCA8A04),
    'Negotiation' => const Color(0xFFEA580C),
    'Won' => const Color(0xFF16A34A),
    'Lost' => const Color(0xFFDC2626),
    'Existing Lead' => const Color(0xFF2563EB),
    _ => const Color(0xFF64748B),
  };

  static Color priorityColor(String p) => switch (p.toLowerCase()) {
    'urgent' => const Color(0xFFDC2626),
    'high' => const Color(0xFFEA580C),
    'medium' => const Color(0xFFCA8A04),
    'low' => const Color(0xFF16A34A),
    _ => const Color(0xFF64748B),
  };

  static Color sourceColor(String source) {
    final s = source.toLowerCase();
    if (s.startsWith('agent')) return const Color(0xFF7C3AED);
    return switch (s) {
      'indiamart' || 'indiamart lead' => const Color(0xFFEA580C),
      'website' => const Color(0xFF2563EB),
      'whatsapp' => const Color(0xFF16A34A),
      'facebook' => const Color(0xFF1D4ED8),
      'referel' || 'referral' => const Color(0xFF0D9488),
      'manual' => const Color(0xFF10B981),
      _ => const Color(0xFF64748B),
    };
  }

  /// Chart palette used by the web dashboard.
  static const palette = [
    Color(0xFF163B8A),
    Color(0xFFEA580C),
    Color(0xFFF59E0B),
    Color(0xFF2563EB),
    Color(0xFF0284C7),
    Color(0xFF8B5CF6),
  ];

  /// Task templates of CreateTaskModal.jsx (validator → default name / description).
  static const taskTemplates = <TaskTemplate>[
    TaskTemplate(
      'Online Demo Meeting',
      Icons.videocam_outlined,
      'Schedule an online demo meeting to:\n- Walk through product catalog and specifications\n'
          '- Present pricing and order terms\n- Address technical and delivery requirements',
    ),
    TaskTemplate(
      'On-site Client Visit',
      Icons.location_on_outlined,
      'Schedule an on-site visit to:\n- Inspect site construction requirements and access\n'
          '- Verify material quantity and delivery logistics\n- Meet site engineer or purchase supervisor',
    ),
    TaskTemplate(
      'WhatsApp Appointment Reminder',
      RpcIcons.whatsapp,
      'Send WhatsApp confirmation and material catalog for scheduled appointment.',
    ),
    TaskTemplate(
      'Follow-up Call',
      RpcIcons.call,
      'Schedule a follow-up call to discuss:\n- Previous conversation outcomes\n- Next steps\n'
          '- Any questions or concerns',
    ),
    TaskTemplate(
      'Follow-up Email',
      RpcIcons.mail,
      'Send a follow-up email summarizing:\n- Quotation details and itemized pricing\n'
          '- Payment terms and delivery timeline\n- Action items for order finalization',
    ),
  ];

  static TaskTemplate? template(String validator) {
    for (final t in taskTemplates) {
      if (t.name == validator) return t;
    }
    return null;
  }

  static IconData activityIcon(String type) {
    final t = type.toLowerCase();
    if (t.contains('whatsapp')) return RpcIcons.whatsapp;
    if (t.contains('email')) return RpcIcons.mail;
    if (t.contains('meeting') || t.contains('demo')) return Icons.groups_outlined;
    if (t.contains('visit')) return Icons.location_on_outlined;
    if (t.contains('call') || t.contains('phone')) return RpcIcons.call;
    return Icons.task_alt_rounded;
  }

  static bool isTamilNaduDistrict(String d) =>
      tamilNaduDistricts.any((x) => x.toLowerCase() == d.trim().toLowerCase());
}

class TaskTemplate {
  const TaskTemplate(this.name, this.icon, this.description);
  final String name;
  final IconData icon;
  final String description;
}

/// "Sales & Purchase" / "sales and purchase" → "sales and purchase".
String normalizeDesignationText(String d) =>
    d.toLowerCase().replaceAll('&', ' and ').replaceAll(RegExp(r'\s+'), ' ').trim();

// ─── Lead ─────────────────────────────────────────────────────────────────────

class CrmLead {
  CrmLead(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get leadId => str(raw, const ['leadId'], '—');
  String get customerName => str(raw, const ['customerName', 'name'], 'Unnamed lead');
  String get mobile => str(raw, const ['mobile', 'phone']);
  String get email => str(raw, const ['email']);
  String get dob => str(raw, const ['dob']);
  String get company => str(raw, const ['company', 'leadProfession', 'indiamart.senderCompany']);
  String get leadProfession => str(raw, const ['leadProfession']);
  String get district => str(raw, const ['district', 'deliveryDistrict', 'city', 'location']);
  String get location => str(raw, const ['location']);
  String get locationUrl => str(raw, const ['locationUrl']);
  String get state => str(raw, const ['state'], 'TamilNadu');
  String get country => str(raw, const ['country'], 'India');
  String get pincode => str(raw, const ['pincode']);
  String get website => str(raw, const ['website']);
  num get leadValue => numOr(raw, const ['leadValue']);
  bool get addressPending => address == 'WhatsApp (Address to be collected)';
  String get address {
    final a = str(raw, const ['address', 'deliveryAddress']);
    if (a.isNotEmpty) return a;
    if (sourceKey == 'whatsapp') {
      return district.isEmpty ? 'WhatsApp (Address to be collected)' : '$district, Tamil Nadu';
    }
    return '';
  }

  String get sourceKey => str(raw, const ['source', 'leadSource'], 'website').toLowerCase();
  String get agentDbId => idOf(raw['agent']);
  String get agentCode => str(raw, const ['agent.agentId', 'agentId']);
  String get agentName => str(raw, const ['agentName', 'agent.agentName']);
  bool get isAgentLead => sourceKey == 'agent' || agentDbId.isNotEmpty || agentName.isNotEmpty;
  bool get isReferral => sourceKey == 'referel' || sourceKey == 'referral';

  /// Source label as the web shows it (agent leads show the agent code).
  String get sourceLabel {
    if (isAgentLead) {
      return agentCode.isNotEmpty ? 'Agent $agentCode' : (agentName.isNotEmpty ? agentName : 'Agent');
    }
    return CrmMeta.sourceLabel(sourceKey);
  }

  List<Json> get activityLogs => asJsonList(raw['activityLogs'] ?? raw['activityLog']);
  bool get isRepeatLead => boolOr(raw, const ['isRepeatLead']);
  int get repeatCount => numOr(raw, const ['repeatCount']).toInt();

  /// Lead type the web computes: repeated IndiaMART enquiries count as existing.
  String get leadType {
    final indiamartLogs = activityLogs
        .where((l) => str(l, const ['action']).toLowerCase().contains('indiamart'))
        .length;
    if (indiamartLogs > 1 || isRepeatLead || repeatCount > 0) return 'existing';
    final t = str(raw, const ['leadType'], 'new').toLowerCase();
    return t == 'existing' ? 'existing' : 'new';
  }

  bool get isExisting => leadType == 'existing';

  /// The type the web list filters on and shows on the card's type tag:
  /// repeats → `existing`, otherwise the raw value lower-cased (default `new`).
  String get listLeadType => isExisting ? 'existing' : str(raw, const ['leadType'], 'new').toLowerCase();
  String get assignedTo => str(raw, const ['assignedTo']);
  String get assignedToUserId => idOf(raw['assignedToUser']);
  String get assignedBy => str(raw, const ['assignedBy']);
  bool get isAssigned => assignedTo.isNotEmpty && !assignedTo.startsWith('Agent: ');
  String get assignedVendor => str(raw, const ['assignedVendor']);
  String get priority {
    final p = str(raw, const ['priority']);
    return p == '-' ? '' : p;
  }

  String get requirement =>
      str(raw, const ['requirement', 'requirements', 'remarks', 'description']).isNotEmpty
      ? str(raw, const ['requirement', 'requirements', 'remarks', 'description'])
      : notes.map((n) => n.content).where((s) => s.isNotEmpty).join('\n');
  String get stage => str(raw, const ['status', 'stage'], 'New Lead');

  /// The label the web shows on the stage pill.
  String get stageLabel => isExisting && stage == 'New Lead' ? 'Existing Lead' : stage;
  bool get isActive => raw['isActive'] != false;
  bool get isConverted => boolOr(raw, const ['isConverted']);
  String get inactivatedReason => str(raw, const ['inactivatedReason']);
  String get convertToCustomer => str(raw, const ['convertToCustomer']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt', 'leadDate']);
  DateTime? get leadDate => dateOrNull(raw, const ['leadDate', 'createdAt']);
  DateTime? get assignedAt => dateOrNull(raw, const ['assignedAt']);
  DateTime? get lastRepeatAt => dateOrNull(raw, const ['lastRepeatAt']);

  /// Date used by the list date-range filter (web: assignedAt || createdAt || convertedAt || followUpDate).
  DateTime? get filterDate =>
      dateOrNull(raw, const ['assignedAt', 'createdAt', 'convertedAt', 'followUpDate']);
  String get followUpRaw => str(raw, const ['followUpDateTime', 'followUpDate']);
  DateTime? get nextFollowUp => _parseLooseDate(followUpRaw);
  bool get followUpHasTime => followUpRaw.contains(':');

  List<LeadReminder> get reminders => asJsonList(raw['reminders']).map(LeadReminder.new).toList();
  List<LeadFollowup> get followups => asJsonList(raw['followups']).map(LeadFollowup.new).toList();
  List<LeadNote> get notes {
    final v = raw['notes'];
    if (v is String && v.trim().isNotEmpty) {
      return [
        LeadNote({'content': v}),
      ];
    }
    if (v is List) {
      return [
        for (final n in v)
          if (n is Map)
            LeadNote(asJson(n))
          else if (n is String && n.trim().isNotEmpty)
            LeadNote({'content': n}),
      ];
    }
    return const [];
  }

  List<Json> get images => asJsonList(raw['images']).where((i) => str(i, const ['url']).isNotEmpty).toList();
  Json get indiamart => asJson(raw['indiamart']);
  Json get whatsapp => asJson(raw['whatsapp']);

  /// Days left before an unassigned lead auto-inactivates (web: 30 days).
  int get daysBeforeInactive {
    final from = createdAt;
    if (from == null) return 30;
    return (30 - DateTime.now().difference(from).inDays).clamp(0, 30);
  }

  String get searchText => [
    customerName,
    email,
    leadId,
    str(raw, const ['customerId']),
    location,
    str(raw, const ['city']),
    district,
    address,
    company,
    state,
    assignedVendor,
    mobile,
    pincode,
    assignedTo,
  ].join(' ').toLowerCase();
}

DateTime? _parseLooseDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final iso = DateTime.tryParse(s.contains(' ') && !s.contains('T') ? s.replaceFirst(' ', 'T') : s);
  if (iso != null) return iso.isUtc ? iso.toLocal() : iso;
  // DD-MM-YYYY[ HH:mm] or DD/MM/YYYY
  final m = RegExp(r'^(\d{2})[-/](\d{2})[-/](\d{4})(?:[ T](\d{2}):(\d{2}))?').firstMatch(s);
  if (m != null) {
    return DateTime(
      int.parse(m[3]!),
      int.parse(m[2]!),
      int.parse(m[1]!),
      int.tryParse(m[4] ?? '') ?? 0,
      int.tryParse(m[5] ?? '') ?? 0,
    );
  }
  return null;
}

/// Parses the lead sub-document dates (`YYYY-MM-DD HH:mm`, ISO or DD-MM-YYYY).
DateTime? parseLooseDate(String raw) => _parseLooseDate(raw);

class LeadReminder {
  LeadReminder(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get title => str(raw, const ['title'], 'Untitled Task');
  String get taskValidator => str(raw, const ['taskValidator']);
  String get description => str(raw, const ['description']);
  String get priority => str(raw, const ['priority'], 'Medium');
  String get status => str(raw, const ['status'], 'Pending');
  bool get isCompleted => status.toLowerCase() == 'completed';
  bool get notified => boolOr(raw, const ['notified']);
  String get createdByName => str(raw, const ['createdByName']);
  String get dateRaw => str(raw, const ['dueDateTime', 'date']);
  DateTime? get due => dateOrNull(raw, const ['dueDateTime']) ?? parseLooseDate(str(raw, const ['date']));
  bool get isOverdue => !isCompleted && due != null && due!.isBefore(DateTime.now());
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
}

class LeadFollowup {
  LeadFollowup(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get type => str(raw, const ['type'], 'Phone Call');
  String get note => str(raw, const ['note']);
  String get by => str(raw, const ['by']);
  String get status => str(raw, const ['status']);
  String get dateRaw => str(raw, const ['date']);
  DateTime? get date => parseLooseDate(dateRaw);
  bool get isCompleted =>
      status.isEmpty ? (date != null && date!.isBefore(DateTime.now())) : status.toLowerCase() == 'completed';
}

class LeadNote {
  LeadNote(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get content => str(raw, const ['content', 'note', 'text']);
  String get author => str(raw, const ['author', 'by'], 'Staff');
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt', 'date']);
}

/// One entry of `lead.activityLogs` / `customer.activityLogs`.
class ActivityLogEntry {
  ActivityLogEntry(this.raw);
  final Json raw;

  String get action => str(raw, const ['action'], 'Update');
  String get description => str(raw, const ['description']).replaceAll(RegExp(r'<br\s*/?>'), '\n');
  String get performedBy => str(raw, const ['performedBy', 'by'], 'System');
  DateTime? get timestamp => dateOrNull(raw, const ['timestamp', 'createdAt', 'date']);
  bool get isIndiamart => action.toLowerCase().contains('indiamart');
}

// ─── Activities (GET /leads/activities + GET /companies/activities) ──────────

class CrmActivity {
  CrmActivity(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get activityType => str(raw, const ['activityType'], 'reminder');
  bool get isReminder => activityType == 'reminder';
  String get type => str(raw, const ['taskValidator', 'type'], 'Task');
  String get taskValidator => str(raw, const ['taskValidator']);
  String get title => str(raw, const ['title'], 'Untitled Task');
  String get notes => str(raw, const ['description', 'notes']);
  String get description => str(raw, const ['description']);
  String get priority => str(raw, const ['priority'], 'Medium');
  String get status => str(raw, const ['status'], 'Pending');
  bool get isCompleted => status.toLowerCase() == 'completed';
  DateTime? get due => dateOrNull(raw, const ['dueDateTime']) ?? parseLooseDate(str(raw, const ['date']));
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  String get createdByName => str(raw, const ['createdByName'], 'Staff');

  /// `overdue` / `upcoming` / `completed` as the backend categorises it.
  String get category {
    final c = str(raw, const ['category']);
    if (c.isNotEmpty) return c;
    if (isCompleted) return 'completed';
    final d = due;
    return d != null && d.isBefore(DateTime.now()) ? 'overdue' : 'upcoming';
  }

  Json get target => asJson(raw['lead']);

  /// `lead` / `customer` / `company`.
  String get targetType {
    if (boolOr(raw, const ['companyRecord']) || boolOr(target, const ['isCompany'])) return 'company';
    if (boolOr(raw, const ['customerRecord']) || boolOr(target, const ['isCustomer'])) return 'customer';
    return 'lead';
  }

  String get targetDbId => switch (targetType) {
    'company' => str(target, const ['companyDbId', '_id']),
    'customer' => str(target, const ['customerDbId', '_id']),
    _ => str(target, const ['leadDbId', '_id']),
  };

  String get targetName => str(target, const ['customerName', 'name'], 'Unnamed');
  String get targetCode => switch (targetType) {
    'company' => str(target, const ['companyId']),
    'customer' => str(target, const ['customerId', 'leadId']),
    _ => str(target, const ['leadId']),
  };
  String get targetMobile => str(target, const ['mobile']);
  String get targetDistrict => str(target, const ['district']);
  String get assignedTo => str(target, const ['assignedTo'], 'Unassigned');

  String get searchText => [
    targetName,
    targetCode,
    targetMobile,
    title,
    notes,
    assignedTo,
    targetDistrict,
  ].join(' ').toLowerCase();
}

class ActivitiesResult {
  ActivitiesResult(this.items, {this.companyError});
  final List<CrmActivity> items;

  /// Set when GET /companies/activities failed (the web shows a toast).
  final Object? companyError;
}

// ─── Staff & agents ───────────────────────────────────────────────────────────

/// One option of the "Assigned Staff" pickers (GET /users/staff-options).
class StaffOption {
  StaffOption(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id', 'userId']);
  String get name => str(raw, const ['fullName', 'name', 'userName', 'email'], 'Staff');
  String get email => str(raw, const ['email']);
  String get designation => str(raw, const ['designation', 'role.designation']);
  String get roleName => str(raw, const ['roleName', 'role.name']);
  bool get isActive => raw['isActive'] != false;
  bool get isSalesAndPurchase => normalizeDesignationText(designation) == 'sales and purchase';

  @override
  bool operator ==(Object other) => other is StaffOption && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class CrmAgent {
  CrmAgent(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get code => str(raw, const ['agentId'], 'Agent');
  String get name => str(raw, const ['agentName', 'name']);
  bool get isActive => str(raw, const ['status'], 'active').toLowerCase() == 'active';
  String get sourceValue => 'agent:$id';
  String get label => name.isEmpty ? code : '$code — $name';
}

// ─── Assignment rules ────────────────────────────────────────────────────────

class AssignmentRule {
  AssignmentRule(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get source => str(raw, const ['source'], 'indiamart').toLowerCase();
  String get district => str(raw, const ['district']);
  /// Lower-cased lead type; the legacy `exists` reads as `existing` (web).
  String get leadType {
    final t = str(raw, const ['leadType'], 'new').toLowerCase();
    return t == 'exists' ? 'existing' : t;
  }

  /// Raw `assignedUsers` entries (populated objects or plain ids), or the
  /// legacy single `assignedUser`.
  List<Object> get assignedEntries {
    final v = raw['assignedUsers'];
    if (v is List && v.isNotEmpty) return [for (final Object? e in v) ?e];
    final single = raw['assignedUser'];
    return single == null || single == '' ? const [] : [single];
  }

  List<Json> get users {
    final list = asJsonList(raw['assignedUsers']);
    if (list.isNotEmpty) return list;
    final single = raw['assignedUser'];
    return single is Map ? [asJson(single)] : const [];
  }

  List<String> get userIds {
    final v = raw['assignedUsers'];
    if (v is List && v.isNotEmpty) return v.map(idOf).where((s) => s.isNotEmpty).toList();
    final single = idOf(raw['assignedUser']);
    return single.isEmpty ? const [] : [single];
  }

  int get roundRobinIndex => numOr(raw, const ['roundRobinIndex']).toInt();
  bool get isRoundRobin => userIds.length > 1;
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt']);
  String get updatedBy => str(raw, const ['updatedBy.fullName', 'updatedBy.name']);
  bool get isAgentRule => source.startsWith('agent:');
  String get agentId => isAgentRule ? source.substring(6) : '';

  /// Next user of the round robin (used to freeze the assignee on the lead form).
  Json? get nextUser {
    final active = users.where((u) => u['isActive'] != false).toList();
    if (active.isEmpty) return null;
    return active[roundRobinIndex % active.length];
  }

  String get searchText => [
    source,
    district,
    leadType,
    for (final u in users) ...[
      str(u, const ['fullName', 'name']),
      str(u, const ['email']),
    ],
  ].join(' ').toLowerCase();
}

class RuleImpact {
  RuleImpact(this.raw);
  final Json raw;

  int get affectedLeadCount => numOr(raw, const ['affectedLeadCount']).toInt();
  List<Json> get leadsPreview => asJsonList(raw['leadsPreview']);
  String get district => str(raw, const ['district']);
  String get source => str(raw, const ['source']);
}

class AllocationStats {
  AllocationStats(this.raw);
  final Json raw;

  Json get summary => asJson(raw['summary']);
  int _n(String key) => numOr(summary, [key]).toInt();
  int get totalAllocated => _n('totalAllocated');
  int get indiamartCount => _n('indiamartCount');
  int get websiteCount => _n('websiteCount');
  int get manualCount => _n('manualCount');
  int get yesterdayCount => _n('yesterdayCount');
  int get previousDayCount => _n('previousDayCount');
  int get activeUsersCount => _n('activeUsersCount');
  String get yesterdayDate => str(summary, const ['yesterdayDate']);
  List<AllocationUser> get users => asJsonList(raw['users']).map(AllocationUser.new).toList();
}

class AllocationUser {
  AllocationUser(this.raw);
  final Json raw;

  String get userId => str(raw, const ['userId']);
  String get name => str(raw, const ['userName', 'name'], 'Staff');
  String get email => str(raw, const ['email']);
  int get total => numOr(raw, const ['total']).toInt();
  int get indiamart => numOr(raw, const ['indiamart']).toInt();
  int get website => numOr(raw, const ['website']).toInt();
  int get manual => numOr(raw, const ['manual']).toInt();
}

// ─── Performance / history ───────────────────────────────────────────────────

class SalesPerformance {
  SalesPerformance(this.raw);
  final Json raw;

  Json get summary => asJson(raw['summary']);
  List<Json> get rows => asJsonList(raw['performance']);
}

class DeletedRecord {
  DeletedRecord(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get label => str(raw, const ['label'], 'Lead');
  Json get data => asJson(raw['data']);
  String get deletedBy => str(raw, const ['deletedBy.name', 'deletedBy.fullName'], 'Staff');
  DateTime? get deletedAt => dateOrNull(raw, const ['deletedAt', 'createdAt']);
}

// ─── Lead Management list (Leads.jsx → SZe) & staffScope.js ─────────────────

/// JavaScript truthiness (`!!v`) of a JSON value.
bool _truthy(Object? v) => switch (v) {
  null => false,
  bool b => b,
  num n => n != 0 && !n.isNaN,
  String s => s.isNotEmpty,
  _ => true,
};

/// `a || b || … || fallback` over JSON values.
Object? _or(List<Object?> values, [Object? fallback]) {
  for (final v in values) {
    if (_truthy(v)) return v;
  }
  return fallback;
}

/// `Number(v) || 0`.
num _number(Object? v) {
  final n = switch (v) {
    num n => n,
    bool b => b ? 1 : 0,
    String s => s.trim().isEmpty ? 0 : (num.tryParse(s.trim()) ?? 0),
    _ => 0,
  };
  return n.isNaN ? 0 : n;
}

/// `String(v?._id || v?.id || v || '')` — the id of a populated ref or a raw id.
String _refId(Object? v) {
  if (v is Map) return '${_or([v['_id'], v['id']], '')}';
  return _truthy(v) ? '$v' : '';
}

/// The record the web lead list works on (Leads.jsx `scopedLeads` map step):
/// lower-cased source (default `website`), the computed lead type (more than
/// one IndiaMART log, a repeat lead or a repeat count → `existing`, else the
/// lower-cased type, default `new`), status / stage, district / city /
/// location falling back on each other, the WhatsApp address placeholder,
/// Tamil Nadu / India defaults and `isConverted: false`. Other keys are kept.
Json leadListRecord(Json e) {
  final logs = e['activityLogs'];
  final indiamartLogs = logs is List
      ? logs.where((l) => l is Map && '${l['action'] ?? ''}'.toLowerCase().contains('indiamart')).length
      : 0;
  final repeatCount = _number(e['repeatCount']);
  final leadType = indiamartLogs > 1 || _truthy(e['isRepeatLead']) || repeatCount > 0
      ? 'existing'
      : (_truthy(e['leadType']) ? '${e['leadType']}'.toLowerCase() : 'new');
  final id = _or([e['_id'], e['id']]);
  final status = _or([e['status'], e['stage']], 'New Lead');
  final place = _or([e['district'], e['city'], e['location']], '');
  final agent = e['agent'];
  final whatsappAddress = e['source'] == 'whatsapp'
      ? (_truthy(e['district']) ? '${e['district']}, Tamil Nadu' : 'WhatsApp (Address to be collected)')
      : '';
  return {
    ...e,
    'id': id,
    '_id': id,
    'isBackend': true,
    'isActive': e['isActive'] != false,
    'source': _truthy(e['source']) ? '${e['source']}'.toLowerCase() : 'website',
    'leadType': leadType,
    'status': status,
    'stage': status,
    'pincode': _or([e['pincode']], ''),
    'city': _or([e['city'], e['district'], e['location']], ''),
    'district': place,
    'location': place,
    'address': _or([e['address'], e['deliveryAddress'], e['street']], whatsappAddress),
    'company': _or([e['company'], e['leadProfession']], ''),
    'website': _or([e['website']], ''),
    'leadValue': _or([e['leadValue']], 0),
    'state': _or([e['state']], 'Tamil Nadu'),
    'country': _or([e['country']], 'India'),
    'followUpDate': _or([e['followUpDate']], ''),
    'createdAt': _or([e['createdAt'], e['created_at']], ''),
    'assignedTo': _or([e['assignedTo']], ''),
    'assignedToUser': _or([e['assignedToUser']]),
    'agent': _or([agent]),
    'agentName': _or([e['agentName'], agent is Map ? agent['agentName'] : ''], ''),
    'assignedVendor': _or([e['assignedVendor']], ''),
    'isConverted': false,
    'isRepeatLead': _truthy(e['isRepeatLead']),
    'repeatCount': repeatCount,
    'lastRepeatAt': _or([e['lastRepeatAt']]),
    'sortDate': _or([e['sortDate'], e['lastRepeatAt'], e['createdAt']], ''),
  };
}

/// isLeadAlreadyConverted of the web lead list: a customer carries this
/// lead's Lead ID (or its id) as its `leadId`.
bool leadHasCustomer(Json lead, List<Json> customers) {
  if (lead['isConverted'] == true || customers.isEmpty) return false;
  final leadId = _truthy(lead['leadId']) ? '${lead['leadId']}'.trim() : '';
  final id = '${_or([lead['_id'], lead['id']], '')}'.trim();
  return customers.any((c) {
    final t = _truthy(c['leadId']) ? '${c['leadId']}'.trim() : '';
    if (t.isEmpty) return false;
    return (leadId.isNotEmpty && t == leadId) || (id.isNotEmpty && t == id);
  });
}

/// staffScope.js `otherAccessSet(user)`: the people of `user.otherAccessUsers`
/// (populated objects, the user excluded) by id, lower-cased name and email.
class OtherAccessSet {
  OtherAccessSet._(this.ids, this.names, this.emails, this.people);

  factory OtherAccessSet.of(Json user) {
    final self = '${_or([user['_id'], user['id']], '')}';
    final list = user['otherAccessUsers'];
    final people = [
      if (list is List)
        for (final p in list)
          if (_truthy(p) && (p is! Map || '${_or([p['_id'], p['id']], '')}' != self)) p,
    ];
    String low(Object? v) => '${v ?? ''}'.trim().toLowerCase();
    final maps = people.whereType<Map>().toList();
    return OtherAccessSet._(
      {for (final p in maps) '${_or([p['_id'], p['id']], '')}'}..remove(''),
      {for (final p in maps) low(_or([p['fullName'], p['name']]))}..remove(''),
      {for (final p in maps) low(p['email'])}..remove(''),
      people,
    );
  }

  final Set<String> ids;
  final Set<String> names;
  final Set<String> emails;

  /// The raw entries (maps or plain ids) as the web keeps them.
  final List<Object?> people;
}

/// staffScope.js `isOtherAccessRecord(record, user)`: the record's
/// [idFields] reference (or its [nameFields] name / email equals) one of the
/// staff the user was granted Other Access to.
bool isOtherAccessRecord(
  Json record,
  Json user, {
  List<String> idFields = const ['assignedToUser'],
  List<String> nameFields = const ['assignedTo'],
}) {
  final set = OtherAccessSet.of(user);
  if (set.ids.isEmpty && set.names.isEmpty) return false;
  for (final f in idFields) {
    final v = record[f];
    if ((v is List ? v : [v]).any((x) => set.ids.contains(_refId(x)))) return true;
  }
  for (final f in nameFields) {
    final v = record[f];
    final n = (v is Map ? '${_or([v['fullName'], v['name'], v['email']], '')}' : '${_or([v], '')}')
        .trim()
        .toLowerCase();
    if (n.isNotEmpty && (set.names.contains(n) || set.emails.contains(n))) return true;
  }
  return false;
}

// ─── Current user helpers (staffScope.js / useAdminAuth.js) ──────────────────

class CrmUserScope {
  CrmUserScope(this.user, {required this.isSuperAdmin});
  final AppUser user;
  final bool isSuperAdmin;

  String get id => user.id;
  String get name => str(user.raw, const ['fullName', 'name']);
  String get email => user.email;

  bool get isAgentLogin {
    final raw = user.raw;
    return str(raw, const ['userType']).toLowerCase() == 'agent' ||
        str(raw, const ['agentId']).isNotEmpty ||
        user.roleName.toLowerCase().contains('agent') ||
        user.designation.toLowerCase().contains('agent');
  }

  bool get isSalesAndPurchase => normalizeDesignationText(user.designation) == 'sales and purchase';

  List<String> get agentIds => [
    idOf(user.raw['agentId']),
    ...((user.raw['assignedAgents'] is List)
        ? (user.raw['assignedAgents'] as List).map(idOf)
        : const <String>[]),
  ].where((s) => s.isNotEmpty).toList();

  /// Staff the user was granted "Other Access" to (ids and names).
  List<Json> get otherAccessUsers {
    final v = user.raw['otherAccessUsers'];
    if (v is! List) return const [];
    return [
      for (final u in v)
        if (u is Map) asJson(u) else if (u is String && u.isNotEmpty) {'_id': u},
    ].where((u) => idOf(u) != id).toList();
  }

  bool get hasOtherAccess => otherAccessUsers.isNotEmpty;

  /// `isAgentUser` of the web lead list: an agent login (user type, linked
  /// agent, role name or designation) — never a super admin.
  bool get isAgentScoped {
    if (isSuperAdmin) return false;
    final raw = user.raw;
    final role = raw['role'];
    final roleName = '${_or([raw['roleName'], role is Map ? role['name'] : role], '')}'.toLowerCase();
    final designation = '${_or([raw['designation']], '')}'.toLowerCase();
    return raw['userType'] == 'agent' ||
        _truthy(raw['agentId']) ||
        roleName.contains('agent') ||
        designation.contains('agent');
  }

  /// The web lead list's visibility rule for one lead (Leads.jsx
  /// `scopedLeads`): super admins see every lead; anyone else sees leads of
  /// the staff they have Other Access to, (agent logins) leads of their
  /// agents or whose agent name is theirs, and leads assigned to them by user
  /// id or by name / email. Converted leads are dropped separately.
  bool seesListLead(Json lead) {
    if (isSuperAdmin) return true;
    final raw = user.raw;
    if (isOtherAccessRecord(lead, raw)) return true;
    final myId = '${_or([raw['id'], raw['_id'], raw['userId']], '')}';
    final myName = '${_or([raw['fullName'], raw['name']], '')}'.trim().toLowerCase();
    final myEmail = '${_or([raw['email']], '')}'.trim().toLowerCase();
    if (isAgentScoped) {
      final agent = lead['agent'];
      final agentId = (agent is Map ? '${_or([agent['_id'], agent['id']], '')}' : '${_or([agent], '')}').trim();
      if (agentId.isNotEmpty && agentIds.contains(agentId)) return true;
      final agentName = '${_or([lead['agentName'], agent is Map ? agent['agentName'] : ''], '')}'.trim().toLowerCase();
      if (myName.isNotEmpty && agentName.isNotEmpty && agentName == myName) return true;
    }
    // `String(lead.assignedToUser || '')`: a populated ref never matches.
    final assignedUser = lead['assignedToUser'];
    final assignedUserId = assignedUser is String || assignedUser is num ? '$assignedUser' : '';
    final assignedTo = '${_or([lead['assignedTo']], '')}'.trim().toLowerCase();
    return (myId.isNotEmpty && assignedUserId == myId) ||
        (myName.isNotEmpty && assignedTo == myName) ||
        (myEmail.isNotEmpty && assignedTo == myEmail);
  }

  /// Whether the user's name / email matches [name] (case-insensitive).
  bool isMe(String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return false;
    return n == this.name.toLowerCase() || n == email.toLowerCase();
  }

  /// isAssignedToUser of the web dashboard.
  bool owns({required String assignedTo, required String assignedToUserId}) {
    if (isSuperAdmin) return true;
    if (assignedToUserId.isNotEmpty && assignedToUserId == id) return true;
    if (isMe(assignedTo)) return true;
    for (final u in otherAccessUsers) {
      if (assignedToUserId.isNotEmpty && idOf(u) == assignedToUserId) return true;
      final a = assignedTo.trim().toLowerCase();
      if (a.isNotEmpty &&
          (a == str(u, const ['fullName', 'name']).toLowerCase() ||
              a == str(u, const ['email']).toLowerCase())) {
        return true;
      }
    }
    return false;
  }
}
