import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import 'crm_core_models.dart';
import 'crm_web_fields.dart';

// Pure ports of the live web Add / Edit Lead form (AddLead.jsx, bundle
// component `dQ`, and the helpers it calls: a8e / o8e / s8e option fallbacks,
// F3e / oZ / sZ / lZ staff options, n8e / oQ IndiaMART location lock, Y6e / rQ
// / X6e Google Maps autofill and the onFinish request body). Kept free of
// widgets so tests can check them directly.

const leadFormFixedState = 'TamilNadu';
const leadFormFixedCountry = 'India';

/// a8e — sources used when GET /leads/enums has none (Live Marketing last).
const leadFormDefaultSources = crmDefaultSources;

/// jZe — lead types used when GET /leads/enums has none.
const leadFormDefaultLeadTypes = ['New', 'existing'];

/// MZe — priorities used when GET /leads/enums has none.
const leadFormDefaultPriorities = ['Low', 'Medium', 'High', 'Urgent'];

/// DEFAULT_LEAD_STATUSES in `AddLead.jsx`.
const leadFormDefaultStatuses = [
  'Untouched',
  'Quotation Raised',
  'Possible to Convert',
  'Long Follow-up',
  'Unqualified',
];

/// w0 — the IndiaMART location lock messages.
const leadLocationLockMessages = {
  'country': 'This lead is from another country. You cannot edit this location.',
  'state': 'This lead is from another state. Only Tamil Nadu leads can be edited.',
  'district': 'This district is outside Tamil Nadu. You cannot edit this location.',
};

/// JS truthiness read of `obj[key]` as a string ('' for null / false / '').
String _raw(Json j, String key) {
  final v = j[key];
  if (v == null || v == false) return '';
  if (v is Map) return '';
  return v.toString();
}

bool _isAgentOrReferralSource(String source) {
  final s = source.toLowerCase().trim();
  return s == 'referel' || s == 'referral' || s == 'agent' || s.startsWith('agent:');
}

/// Whether the source keeps the assignee chosen in the form (referral and
/// agent leads); every other source is self-assigned for Sales & Purchase.
bool leadFormIsAgentOrReferralSource(String source) => _isAgentOrReferralSource(source);

// ─── Option lists (GET /leads/enums) ──────────────────────────────────────────

class LeadFormEnums {
  const LeadFormEnums({
    this.sources = leadFormDefaultSources,
    this.leadTypes = leadFormDefaultLeadTypes,
    this.priorities = leadFormDefaultPriorities,
    this.statuses = leadFormDefaultStatuses,
  });

  /// `re?.sources || re?.data?.sources || k0`, `re?.leadTypes ||
  /// re?.data?.leadTypes || re?.data?.types || jZe`, `re?.priorities || MZe`,
  /// `re?.statuses || re?.data?.statuses || leadFormDefaultStatuses`.
  factory LeadFormEnums.fromJson(Json? res) {
    if (res == null) return const LeadFormEnums();
    final data = asJson(res['data']);
    List<String>? list(dynamic v) => v is List && v.isNotEmpty ? v.map((e) => '$e').toList() : null;
    List<String>? rawList(dynamic v) => v is List ? v.map((e) => '$e').toList() : null;
    return LeadFormEnums(
      sources: rawList(res['sources']) ?? rawList(data['sources']) ?? leadFormDefaultSources,
      leadTypes: rawList(res['leadTypes']) ?? rawList(data['leadTypes']) ?? rawList(data['types']) ?? leadFormDefaultLeadTypes,
      priorities: rawList(res['priorities']) ?? leadFormDefaultPriorities,
      statuses: list(res['statuses']) ?? list(data['statuses']) ?? leadFormDefaultStatuses,
    );
  }

  final List<String> sources;
  final List<String> leadTypes;
  final List<String> priorities;
  final List<String> statuses;
}

/// KZ — label of a standard source option ("Referral", "IndiaMART",
/// "WhatsApp", "Live Marketing", otherwise a capital first letter).
String leadFormSourceLabel(String source) => crmSourceLabel(source);

/// Lead Type option label: the value with a capital first letter.
String leadFormTypeLabel(String type) => type.isEmpty ? '' : type[0].toUpperCase() + type.substring(1);

/// One option of the "Lead Source" select.
class LeadSourceOption {
  const LeadSourceOption({
    required this.value,
    required this.label,
    required this.group,
    this.agentId = '',
    this.agentName = '',
  });

  final String value;

  /// The web option label (agents: `[AGENT-ID] `, trimmed here).
  final String label;

  /// Option group header ("Standard Channels" / "Registered Agents (n)").
  final String group;
  final String agentId;
  final String agentName;
  bool get isAgent => value.startsWith('agent:');
}

/// `be` — active agents (status exactly `active`) as source options.
List<LeadSourceOption> leadFormAgentOptions(List<Json> agents, {String group = ''}) => [
  for (final a in agents)
    if (_raw(a, 'status') == 'active')
      LeadSourceOption(
        value: 'agent:${str(a, const ['_id', 'id'])}',
        label: _raw(a, 'agentId').isNotEmpty ? '[${_raw(a, 'agentId')}]' : '',
        group: group,
        agentId: str(a, const ['_id', 'id']),
        agentName: _raw(a, 'agentName').isNotEmpty ? _raw(a, 'agentName') : 'Agent',
      ),
];

/// `He` — the grouped source options: the enums' sources (Live Marketing
/// added when missing, "agent" dropped; an empty list from the API stays
/// empty apart from Live Marketing, as on the web), then the active agents.
/// Agent logins only see their own registered agents (all agents when they
/// have none linked).
List<LeadSourceOption> leadFormSourceOptions({
  required List<String> sources,
  required List<Json> agents,
  required bool isAgentLogin,
  List<String> agentIds = const [],
}) {
  final all = leadFormAgentOptions(agents);
  if (isAgentLogin) {
    final mine = agentIds.isNotEmpty ? all.where((a) => agentIds.contains(a.agentId)).toList() : all;
    return [for (final a in mine) _withGroup(a, 'Registered Agents (${mine.length})')];
  }
  return [
    for (final s in crmStandardSources(sources))
      LeadSourceOption(value: s, label: crmSourceLabel(s), group: 'Standard Channels'),
    for (final a in all) _withGroup(a, 'Registered Agents (${all.length})'),
  ];
}

LeadSourceOption _withGroup(LeadSourceOption a, String group) =>
    LeadSourceOption(value: a.value, label: a.label, group: group, agentId: a.agentId, agentName: a.agentName);

// ─── Assigned Staff options (j1 / M1 / N1 / F1) ───────────────────────────────

class LeadStaffChoice {
  const LeadStaffChoice({
    required this.label,
    required this.value,
    required this.userId,
    required this.userName,
    this.email = '',
  });

  final String label;
  final String value;
  final String userId;
  final String userName;
  final String email;

  LeadStaffChoice withLabel(String l) =>
      LeadStaffChoice(label: l, value: value, userId: userId, userName: userName, email: email);
}

/// M1 — a user as a staff option.
LeadStaffChoice leadStaffChoiceOf(Json u) {
  final label = str(u, const ['fullName', 'name', 'email'], 'Staff');
  final id = str(u, const ['_id', 'id']);
  return LeadStaffChoice(
    label: label,
    value: id.isNotEmpty ? id : label,
    userId: id,
    userName: label,
    email: str(u, const ['email']),
  );
}

String _roleName(Json u) {
  final role = u['role'];
  final fromRole = role is Map ? _raw(asJson(role), 'name') : '';
  if (fromRole.isNotEmpty) return fromRole.toLowerCase().trim();
  final rn = _raw(u, 'roleName');
  if (rn.isNotEmpty) return rn.toLowerCase().trim();
  return role is String ? role.toLowerCase().trim() : '';
}

String _designation(Json u) {
  final d = _raw(u, 'designation');
  if (d.isNotEmpty) return d.toLowerCase().trim();
  final role = u['role'];
  return role is Map ? str(asJson(role), const ['designation']).toLowerCase().trim() : '';
}

/// j1 — an active Sales & Purchase staff member, or the person named
/// [currentAssignedTo] (name or email).
bool leadFormIsSalesStaff(Json? u, [String currentAssignedTo = '']) {
  if (u == null || u['isActive'] == false) return false;
  final name = str(u, const ['fullName', 'name', 'email']).toLowerCase();
  final cur = currentAssignedTo.trim().toLowerCase();
  if (cur.isNotEmpty && (name == cur || _raw(u, 'email').toLowerCase() == cur)) return true;
  final role = _roleName(u);
  final des = _designation(u);
  if (role == 'customer' || des == 'customer') return false;
  return des.replaceAll('&', 'and').replaceAll(RegExp(r'[\s_-]+'), ' ').trim() == 'sales and purchase';
}

bool _hasChoice(List<LeadStaffChoice> list, String v) {
  final t = v.toLowerCase();
  return list.any((o) => o.value.toLowerCase() == t || o.userId.toLowerCase() == t || o.userName.toLowerCase() == t);
}

/// The current assignee (name) put first when it is not an option. The web
/// uses the name as the option's userId too; the lead's assignedToUser id is
/// kept instead so saving never sends a name as `assignedToUser`.
List<LeadStaffChoice> _withCurrent(List<LeadStaffChoice> list, String current, String currentUserId) {
  final cur = current.trim();
  if (cur.isEmpty || _hasChoice(list, cur)) return list;
  return [LeadStaffChoice(label: cur, value: cur, userId: currentUserId, userName: cur), ...list];
}

/// N1 — active Sales & Purchase staff, sales / purchase designations first,
/// then by name.
List<LeadStaffChoice> leadFormSalesStaffChoices(
  List<Json> users, {
  String currentAssignedTo = '',
  String currentAssignedToUserId = '',
}) {
  final list = users.where((u) => leadFormIsSalesStaff(u, currentAssignedTo)).toList();
  bool salesy(Json u) {
    final d = _designation(u);
    return d.contains('sales') || d.contains('purchase');
  }

  list.sort((a, b) {
    final sa = salesy(a), sb = salesy(b);
    if (sa && !sb) return -1;
    if (!sa && sb) return 1;
    return str(a, const [
      'fullName',
      'name',
      'email',
    ]).toLowerCase().compareTo(str(b, const ['fullName', 'name', 'email']).toLowerCase());
  });
  return _withCurrent(list.map(leadStaffChoiceOf).toList(), currentAssignedTo, currentAssignedToUserId);
}

/// The next user of a matching agent assignment rule (`Ee`).
class LeadRuleAssignee {
  const LeadRuleAssignee({required this.userId, required this.userName, required this.district});
  final String userId;
  final String userName;
  final String district;
}

/// `Ee` — on create, an agent source + district + lead type matching an
/// assignment rule picks the rule's next active user (round robin).
LeadRuleAssignee? leadFormRuleAssignee({
  required List<AssignmentRule> rules,
  required String source,
  required String? district,
  required String leadType,
  required bool isEdit,
}) {
  if (isEdit) return null;
  final src = source.toLowerCase().trim();
  final d = (district ?? '').toLowerCase().trim();
  final lt = leadType.toLowerCase().trim();
  final type = lt == 'existing' || lt == 'exists' ? 'existing' : 'new';
  if (!src.startsWith('agent:') || d.isEmpty) return null;
  for (final r in rules) {
    final rType = str(r.raw, const ['leadType'], 'new').toLowerCase().trim();
    if (str(r.raw, const ['source']).toLowerCase().trim() != src ||
        str(r.raw, const ['district']).toLowerCase().trim() != d ||
        rType != type) {
      continue;
    }
    final active = asJsonList(r.raw['assignedUsers']).where((u) => u['isActive'] != false).toList();
    if (active.isEmpty) return null;
    final idx = numOr(r.raw, const ['roundRobinIndex']).toInt();
    final u = active[(idx < 0 ? 0 : idx) % active.length];
    return LeadRuleAssignee(
      userId: str(u, const ['_id', 'id']),
      userName: str(u, const ['fullName', 'name'], 'Assigned Staff'),
      district: r.district,
    );
  }
  return null;
}

/// `De` — the "Assigned Staff" options. Non-admins who are Sales & Purchase
/// or have Other Access pick among themselves and the staff they can see
/// (F1); everyone else (and agent / referral leads) gets the Sales & Purchase
/// list (N1). Super admins are listed with "(Super Admin)", and a frozen
/// assignment-rule user is always present.
List<LeadStaffChoice> leadFormStaffChoices({
  required List<Json> users,
  required Json? user,
  required bool isSuperAdmin,
  required bool leadIsAgentOrReferral,
  String currentAssignedTo = '',
  String currentAssignedToUserId = '',
  LeadRuleAssignee? rule,
}) {
  List<LeadStaffChoice> list;
  if (!isSuperAdmin && !leadIsAgentOrReferral && user != null) {
    final role = _roleName(user);
    final des = _designation(user);
    final superByRole = role.contains('super admin') || role.contains('superadmin') || des.contains('super admin');
    final others = [
      for (final o in user['otherAccessUsers'] is List ? user['otherAccessUsers'] as List : const [])
        if (o is Map)
          asJson(o)
        else if (o is String && o.isNotEmpty)
          users.firstWhere((u) => str(u, const ['_id', 'id']) == o, orElse: () => {'_id': o}),
    ];
    if (!superByRole && (leadFormIsSalesStaff(user) || others.isNotEmpty)) {
      final seen = <String>{};
      list = [];
      for (final p in [user, ...others]) {
        if (p['isActive'] == false) continue;
        final c = leadStaffChoiceOf(p);
        final key = (c.userId.isNotEmpty ? c.userId : c.value).trim();
        if (key.isEmpty || !seen.add(key)) continue;
        list.add(c);
      }
      list = _withCurrent(list, currentAssignedTo, currentAssignedToUserId);
    } else {
      list = leadFormSalesStaffChoices(
        users,
        currentAssignedTo: currentAssignedTo,
        currentAssignedToUserId: currentAssignedToUserId,
      );
    }
  } else {
    list = leadFormSalesStaffChoices(
      users,
      currentAssignedTo: currentAssignedTo,
      currentAssignedToUserId: currentAssignedToUserId,
    );
  }
  if (isSuperAdmin && user != null) {
    final me = leadStaffChoiceOf(user);
    final present = list.any(
      (o) =>
          (me.userId.isNotEmpty && o.userId == me.userId) ||
          (o.userName.isNotEmpty ? o.userName : o.label).toLowerCase() == me.userName.toLowerCase(),
    );
    if (!present) list = [me.withLabel('${me.label} (Super Admin)'), ...list];
  }
  if (rule != null && rule.userId.isNotEmpty && !list.any((o) => o.value == rule.userId || o.userId == rule.userId)) {
    list = [
      LeadStaffChoice(label: rule.userName, value: rule.userId, userId: rule.userId, userName: rule.userName),
      ...list,
    ];
  }
  return list;
}

/// The option a field value (id or name) points at.
LeadStaffChoice? leadFormFindStaff(List<LeadStaffChoice> list, String? value) {
  if (value == null || value.isEmpty) return null;
  for (final o in list) {
    if (o.value == value || o.userId == value || o.userName == value) return o;
  }
  return null;
}

// ─── IndiaMART location lock (kZe / DZe) ──────────────────────────────────────

/// T0 — district aliases.
const _districtAliases = {
  'trichy': 'Tiruchirappalli',
  'tiruchi': 'Tiruchirappalli',
  'tiruchy': 'Tiruchirappalli',
  'tuticorin': 'Thoothukudi',
  'tuticoryn': 'Thoothukudi',
  'ooty': 'Nilgiris',
  'nilgiri': 'Nilgiris',
  'thenilgiris': 'Nilgiris',
  'trivellore': 'Tiruvallur',
  'tirupur': 'Tiruppur',
  'villupuram': 'Viluppuram',
  'nellai': 'Tirunelveli',
  'kanchi': 'Kanchipuram',
  'conjeevaram': 'Kanchipuram',
  'tanjore': 'Thanjavur',
  'madras': 'Chennai',
  'cbe': 'Coimbatore',
};

/// DZe — the Tamil Nadu district a free-text value names ('' when none).
String leadFormTnDistrict(String value) {
  final t = value.trim();
  if (t.isEmpty || t == '—' || t == '-') return '';
  final n = t.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  final alias = _districtAliases[n];
  if (alias != null) return alias;
  String norm(String d) => d.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  for (final d in tamilNaduDistricts) {
    if (norm(d) == n) return d;
  }
  for (final d in tamilNaduDistricts) {
    final x = norm(d);
    if (n.contains(x) || x.contains(n)) return d;
  }
  return '';
}

bool _isIndiamartSource(String source) {
  final s = source.toLowerCase().trim();
  return s == 'indiamart' || s == 'indiamart lead';
}

class LeadLocationRestriction {
  const LeadLocationRestriction({
    this.isIndiamart = false,
    this.level,
    this.errors = const {},
    this.original = const {},
  });

  final bool isIndiamart;

  /// `country` / `state` / `district`, or null when the location is editable.
  final String? level;
  final Map<String, String> errors;
  final Map<String, String> original;
  bool get isRestricted => level != null;
  String get message => errors['general'] ?? '';
}

/// kZe — IndiaMART leads outside Tamil Nadu keep their original location.
LeadLocationRestriction leadLocationRestriction(Json? lead) {
  if (lead == null || !_isIndiamartSource(_raw(lead, 'source'))) return const LeadLocationRestriction();
  final country = _raw(lead, 'country').isNotEmpty ? _raw(lead, 'country').trim() : '';
  final state = _raw(lead, 'state').isNotEmpty ? _raw(lead, 'state').trim() : '';
  final c = country.isEmpty ? leadFormFixedCountry : country;
  final s = state.isEmpty ? leadFormFixedState : state;
  String pickNot(String key) {
    final v = _raw(lead, key);
    return v.isNotEmpty && v != '—' ? v.trim() : '';
  }

  final district = [
    pickNot('district'),
    pickNot('city'),
    pickNot('location'),
  ].firstWhere((v) => v.isNotEmpty, orElse: () => '');
  final cl = c.toLowerCase();
  final countryOk = cl == 'india' || cl == 'in';
  final sl = s.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  final stateOk = sl == 'tamilnadu' || sl == 'tn';
  final districtOk = district.isEmpty || leadFormTnDistrict(district).isNotEmpty;
  String? level;
  final errors = <String, String>{};
  if (!countryOk) {
    level = 'country';
    final m = leadLocationLockMessages['country']!;
    errors.addAll({'country': m, 'state': m, 'district': m, 'general': m});
  } else if (!stateOk) {
    level = 'state';
    final m = leadLocationLockMessages['state']!;
    errors.addAll({'state': m, 'district': m, 'general': m});
  } else if (!districtOk) {
    level = 'district';
    final m = leadLocationLockMessages['district']!;
    errors.addAll({'district': m, 'general': m});
  }
  final location = _raw(lead, 'location').isNotEmpty ? _raw(lead, 'location') : district;
  final address = _raw(lead, 'address').isNotEmpty ? _raw(lead, 'address') : _raw(lead, 'deliveryAddress');
  return LeadLocationRestriction(
    isIndiamart: true,
    level: level,
    errors: errors,
    original: {
      'country': c,
      'state': s,
      'district': district,
      'location': location.trim(),
      'address': address.trim(),
      'pincode': pickNot('pincode'),
      'locationUrl': _raw(lead, 'locationUrl').trim(),
    },
  );
}

// ─── Edit prefill (the web's setFieldsValue on load) ─────────────────────────

/// Field values the web form loads from a lead.
class LeadFormPrefill {
  const LeadFormPrefill({
    required this.leadId,
    required this.customerName,
    required this.dob,
    required this.mobile,
    required this.leadProfession,
    required this.email,
    required this.locationUrl,
    required this.address,
    required this.district,
    required this.pincode,
    required this.state,
    required this.country,
    required this.leadDate,
    required this.source,
    required this.leadType,
    required this.convertToCustomer,
    required this.agent,
    required this.agentName,
    required this.assignedTo,
    required this.assignedVendor,
    required this.priority,
    this.status = 'Untouched',
    required this.requirement,
    required this.images,
    this.constructionStage,
    this.sitePhoto = '',
    this.customerCategory,
    this.customerType,
    this.productCategoryType,
    this.productCategory,
    this.productSubCategory,
    this.products = const [],
    this.additionalContacts = const [],
  });

  final String leadId;
  final String customerName;
  final DateTime? dob;
  final String mobile;
  final String leadProfession;
  final String email;
  final String locationUrl;
  final String address;
  final String? district;
  final String pincode;
  final String state;
  final String country;
  final DateTime leadDate;
  final String source;
  final String leadType;
  final String convertToCustomer;
  final String? agent;
  final String agentName;
  final String? assignedTo;
  final String? assignedVendor;
  final String priority;
  final String status;
  final String requirement;
  final List<Json> images;

  /// Live Marketing: the saved stage and site photo url.
  final String? constructionStage;
  final String sitePhoto;

  /// Customer Category / Type (a saved type outside the category's options
  /// is dropped, as the web's option lookup does).
  final String? customerCategory;
  final String? customerType;

  /// `primary` / `secondary` (lower-cased), cascading category/subcategory, and product names.
  final String? productCategoryType;
  final String? productCategory;
  final String? productSubCategory;
  final List<String> products;

  /// `{contactName, phoneNumber}` rows (name || contactName, phone digits).
  final List<Json> additionalContacts;
}

/// The first [n] digits of [v].
String _firstDigits(String v, int n) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  return d.length > n ? d.substring(0, n) : d;
}

String _requirementText(dynamic v) {
  if (v is String) return v;
  if (v is List) {
    return v
        .map((e) {
          if (e is Map) {
            final m = asJson(e);
            if (_raw(m, 'content').isNotEmpty) return _raw(m, 'content');
            return _raw(m, 'name').isNotEmpty ? _raw(m, 'name') : jsonEncode(m);
          }
          return '$e';
        })
        .join(', ');
  }
  return '';
}

/// The web's load effect: every field the form fills from [lead].
LeadFormPrefill leadFormPrefill(
  Json lead, {
  required List<LeadSourceOption> agentOptions,
  required bool isSalesStaff,
  required String userId,
  DateTime? now,
}) {
  final agentRef = lead['agent'];
  final agentId = agentRef is Map ? str(asJson(agentRef), const ['_id', 'id']) : _raw(lead, 'agent');
  var source = _raw(lead, 'source').isNotEmpty ? _raw(lead, 'source').toLowerCase() : 'website';
  if (agentId.isNotEmpty) {
    source = 'agent:$agentId';
  } else if (source == 'agent' && _raw(lead, 'agentName').isNotEmpty && agentOptions.isNotEmpty) {
    final name = _raw(lead, 'agentName').toLowerCase();
    for (final a in agentOptions) {
      if (a.agentName.toLowerCase() == name) {
        source = a.value;
        break;
      }
    }
  }
  final digits = _raw(lead, 'mobile').replaceAll(RegExp(r'\D'), '');
  final mobile = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  final indiamartCompany = str(lead, const ['indiamart.senderCompany']);
  final company = _raw(lead, 'company').isNotEmpty
      ? _raw(lead, 'company')
      : (_raw(lead, 'leadProfession').isNotEmpty ? _raw(lead, 'leadProfession') : indiamartCompany);
  final rawSource = _raw(lead, 'source');
  final leadDistrict = _raw(lead, 'district');
  var address = _raw(lead, 'address').isNotEmpty ? _raw(lead, 'address') : _raw(lead, 'deliveryAddress');
  if (address.isEmpty && rawSource == 'whatsapp') {
    address = leadDistrict.isNotEmpty ? '$leadDistrict, Tamil Nadu' : 'WhatsApp (Address to be collected)';
  }
  final location = _raw(lead, 'location');
  final district = leadDistrict.isNotEmpty && leadDistrict != '—'
      ? leadDistrict
      : (location.isNotEmpty && location != '—' ? location : null);
  final pin = _raw(lead, 'pincode');
  final indiamart = _isIndiamartSource(rawSource);
  DateTime? date(String key) {
    final v = _raw(lead, key);
    if (v.isEmpty) return null;
    final d = DateTime.tryParse(v);
    return d?.toLocal();
  }

  final selfAssigned = isSalesStaff && !_isAgentOrReferralSource(source);
  final assignedUser = idOf(lead['assignedToUser']);
  final assignedTo = selfAssigned
      ? userId
      : (assignedUser.isNotEmpty
            ? assignedUser
            : (_raw(lead, 'assignedTo').isNotEmpty ? _raw(lead, 'assignedTo') : null));
  final images = lead['images'] is List ? lead['images'] as List : const [];
  final category = crmMatchCustomerCategory(_raw(lead, 'customerCategory'));
  final productType = _raw(lead, 'productCategoryType').toLowerCase();
  final productCat = _raw(lead, 'productCategory');
  final productSub = _raw(lead, 'productSubCategory');
  final products = lead['products'] is List ? lead['products'] as List : const [];
  final rawStatus = _raw(lead, 'status').isNotEmpty ? _raw(lead, 'status') : _raw(lead, 'stage');
  return LeadFormPrefill(
    leadId: _raw(lead, 'leadId'),
    customerName: _raw(lead, 'customerName'),
    dob: date('dob'),
    mobile: mobile,
    leadProfession: company,
    email: _raw(lead, 'email'),
    locationUrl: _raw(lead, 'locationUrl'),
    address: address,
    district: district,
    pincode: pin.isNotEmpty && pin != '—' ? pin : '',
    state: indiamart ? (_raw(lead, 'state').isNotEmpty ? _raw(lead, 'state') : leadFormFixedState) : leadFormFixedState,
    country: indiamart
        ? (_raw(lead, 'country').isNotEmpty ? _raw(lead, 'country') : leadFormFixedCountry)
        : leadFormFixedCountry,
    leadDate: date('leadDate') ?? date('createdAt') ?? now ?? DateTime.now(),
    source: source,
    leadType: _raw(lead, 'leadType').isNotEmpty ? _raw(lead, 'leadType') : 'New',
    convertToCustomer: _raw(lead, 'convertToCustomer').toLowerCase() == 'yes' ? 'yes' : 'no',
    agent: agentId.isEmpty ? null : agentId,
    agentName: _raw(lead, 'agentName').isNotEmpty
        ? _raw(lead, 'agentName')
        : (agentRef is Map ? _raw(asJson(agentRef), 'agentName') : ''),
    assignedTo: assignedTo,
    assignedVendor: _raw(lead, 'assignedVendor').isNotEmpty ? _raw(lead, 'assignedVendor') : null,
    priority: _raw(lead, 'priority').isNotEmpty ? _raw(lead, 'priority') : 'Medium',
    status: rawStatus.isNotEmpty ? rawStatus : 'Untouched',
    requirement: _requirementText(lead['requirement']),
    images: [
      for (var i = 0; i < images.length; i++)
        if (images[i] is Map)
          {
            'url': _raw(asJson(images[i]), 'url'),
            'name': _raw(asJson(images[i]), 'name').isNotEmpty
                ? _raw(asJson(images[i]), 'name')
                : 'lead-image-${i + 1}.jpg',
          },
    ],
    constructionStage: _raw(lead, 'constructionStage').isEmpty ? null : _raw(lead, 'constructionStage'),
    sitePhoto: _raw(lead, 'sitePhoto'),
    customerCategory: category,
    customerType: crmMatchCustomerType(category, lead['customerType']),
    productCategoryType: productType.isEmpty ? null : productType,
    productCategory: productCat.isEmpty ? null : productCat,
    productSubCategory: productSub.isEmpty ? null : productSub,
    products: [
      for (final p in products)
        if (p is Map) str(asJson(p), const ['productName', 'name']) else if (p != null) '$p',
    ].where((p) => p.isNotEmpty).toList(),
    additionalContacts: [
      for (final c in asJsonList(lead['additionalContacts']))
        {
          'contactName': str(c, const ['contactName', 'name']),
          'phoneNumber': _firstDigits(str(c, const ['phoneNumber', 'phone']), 10),
        },
    ],
  );
}

// ─── Request body (onFinish) ─────────────────────────────────────────────────

/// What the user entered, as the web form holds it.
class LeadFormValues {
  const LeadFormValues({
    required this.customerName,
    required this.mobile,
    required this.leadDate,
    required this.source,
    this.dob,
    this.leadProfession = '',
    this.email = '',
    this.password = '',
    this.leadType = 'New',
    this.convertToCustomer = 'no',
    this.assignedTo,
    this.agent,
    this.agentName = '',
    this.assignedVendor,
    this.priority = 'Medium',
    this.status = 'Untouched',
    this.locationUrl = '',
    this.district,
    this.address = '',
    this.pincode = '',
    this.state = leadFormFixedState,
    this.country = leadFormFixedCountry,
    this.requirement = '',
    this.images = const [],
    this.followUp,
    this.constructionStage,
    this.sitePhoto = '',
    this.customerCategory,
    this.customerType,
    this.productCategoryType,
    this.productCategory,
    this.productSubCategory,
    this.products = const [],
    this.additionalContacts = const [],
  });

  final String customerName;
  final DateTime? dob;
  final String mobile;
  final String leadProfession;
  final String email;
  final String password;
  final DateTime leadDate;
  final String source;
  final String leadType;
  final String convertToCustomer;

  /// The Assigned Staff field value (a user id, or a name).
  final String? assignedTo;

  /// The hidden `agent` / `agentName` form values.
  final String? agent;
  final String agentName;
  final String? assignedVendor;
  final String priority;
  final String status;
  final String locationUrl;
  final String? district;
  final String address;
  final String pincode;
  final String state;
  final String country;
  final String requirement;

  /// `{url, name}` of the uploaded images.
  final List<Json> images;
  final DateTime? followUp;

  /// Live Marketing fields (sent only while the source is Live Marketing).
  final String? constructionStage;
  final String sitePhoto;
  final String? customerCategory;
  final String? customerType;
  final String? productCategoryType;
  final String? productCategory;
  final String? productSubCategory;

  /// Product names of the chosen Product Category Type.
  final List<String> products;
  final List<CrmContactRow> additionalContacts;
}

/// The POST /leads (create) / PUT /leads/:id (update) body the web sends.
Json buildLeadFormBody({
  required LeadFormValues v,
  required Json? lead,
  required bool isEdit,
  required bool isSalesStaff,
  required String userId,
  required String userName,
  required bool isAgentLogin,
  required List<LeadStaffChoice> staffChoices,
  required List<LeadSourceOption> agentOptions,
  required bool ruleApplied,
  required LeadLocationRestriction restriction,
}) {
  final day = DateFormat('yyyy-MM-dd');
  final o = v.source.toLowerCase();
  final c = isSalesStaff && !_isAgentOrReferralSource(o) ? userId : v.assignedTo;
  final l = leadFormFindStaff(staffChoices, c);
  final assignedTo = l != null
      ? (l.userName.isNotEmpty ? l.userName : (l.label.isNotEmpty ? l.label : c ?? ''))
      : (c ?? '');
  final assignedToUser = l != null && l.userId.isNotEmpty ? l.userId : (c != null && c.length == 24 ? c : null);
  var source = v.source.isEmpty ? 'website' : v.source;
  final leadAgent = lead == null ? '' : idOf(lead['agent']);
  String? agent = (v.agent ?? '').isNotEmpty ? v.agent : (leadAgent.isNotEmpty ? leadAgent : null);
  var agentName = v.agentName.isNotEmpty ? v.agentName : (lead == null ? '' : _raw(lead, 'agentName'));
  if (source.startsWith('agent:')) {
    agent = source.replaceFirst('agent:', '').trim();
    source = 'agent';
  }
  if (agent != null && agent.isNotEmpty && agentName.isEmpty) {
    for (final a in agentOptions) {
      if (a.agentId == agent || a.value == 'agent:$agent') {
        agentName = a.agentName;
        break;
      }
    }
  }
  if (source != 'agent' && !v.source.startsWith('agent:')) {
    agent = null;
    agentName = '';
  }
  final r = restriction;
  String orig(String k) => r.original[k] ?? '';
  final followUp = v.followUp;
  final password = v.password.trim();
  final live = crmIsLiveMarketing(source);
  final productType = v.productCategoryType ?? '';
  final productCat = v.productCategory ?? '';
  final productSub = v.productSubCategory ?? '';
  final leadStatus = v.status.isEmpty ? 'Untouched' : v.status;
  return {
    'customerName': v.customerName.trim(),
    'dob': v.dob == null ? '' : day.format(v.dob!),
    'mobile': v.mobile.trim(),
    'company': v.leadProfession.trim(),
    'leadProfession': v.leadProfession.trim(),
    'email': v.email.trim(),
    'leadDate': day.format(v.leadDate),
    'source': source,
    'sitePhoto': live ? v.sitePhoto : '',
    'constructionStage': live ? (v.constructionStage ?? '') : '',
    'liveMarketingRating': live ? crmStageRating(v.constructionStage) : 0,
    'leadType': v.leadType.isEmpty ? 'New' : v.leadType,
    'customerCategory': v.customerCategory ?? '',
    'customerType': v.customerType ?? '',
    'productCategoryType': productType.toLowerCase(),
    'productCategory': productCat,
    'productSubCategory': productSub,
    'productSubCategories': productSub.isEmpty ? const <String>[] : [productSub],
    'products': [...v.products],
    'additionalContacts': crmAdditionalContactsPayload(v.additionalContacts),
    if (isAgentLogin) 'convertToCustomer': v.convertToCustomer.isEmpty ? 'no' : v.convertToCustomer,
    'assignedTo': assignedTo,
    'assignedToUser': ?assignedToUser,
    if (ruleApplied && !isEdit) '_useAgentAssignmentRule': true,
    'agent': agent,
    'agentName': agentName,
    'assignedBy': (c ?? '').isNotEmpty
        ? (lead != null && _raw(lead, 'assignedBy').isNotEmpty
              ? _raw(lead, 'assignedBy')
              : (userName.isNotEmpty ? userName : 'Admin'))
        : '',
    'assignedVendor': (v.assignedVendor ?? '').trim(),
    'priority': v.priority.isEmpty ? 'Medium' : v.priority,
    'status': leadStatus,
    'stage': leadStatus,
    'locationUrl': r.isRestricted ? orig('locationUrl') : v.locationUrl.trim(),
    // The web form has no "location" field, so it always sends the district.
    'location': r.isRestricted ? orig('location') : (v.district ?? ''),
    'address': r.isRestricted ? orig('address') : v.address.trim(),
    'district': r.isRestricted ? orig('district') : (v.district ?? ''),
    'pincode': r.isRestricted ? orig('pincode') : v.pincode.trim(),
    'state': r.isIndiamart
        ? (r.isRestricted ? orig('state') : (v.state.isEmpty ? leadFormFixedState : v.state))
        : leadFormFixedState,
    'country': r.isIndiamart
        ? (r.isRestricted ? orig('country') : (v.country.isEmpty ? leadFormFixedCountry : v.country))
        : leadFormFixedCountry,
    'requirement': v.requirement.trim(),
    'images': [
      for (final i in v.images)
        if (str(i, const ['url']).isNotEmpty)
          {
            'url': str(i, const ['url']),
            'name': str(i, const ['name'], 'lead-image.jpg'),
          },
    ],
    'isActive': !isEdit || lead?['isActive'] != false,
    if (!isEdit && followUp != null) ...{
      'followUpDate': day.format(followUp),
      'followUpDateTime': followUp.toUtc().toIso8601String(),
    },
    if (password.isNotEmpty) 'password': password,
  };
}

// ─── Field validation (antd rules) ───────────────────────────────────────────

/// `type: 'email'` rule plus "required when a password is set".
String? leadFormEmailError(String email, String password) {
  final e = email.trim();
  if (e.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) return 'Please enter a valid email address';
  if (password.isNotEmpty && e.isEmpty) return 'Email is required when creating a portal login password';
  return null;
}

/// Sync part of the mobile-number rule (the duplicate check runs after it).
String? leadFormMobileError(String mobile) {
  if (mobile.isEmpty) return 'Please enter mobile number';
  final d = mobile.replaceAll(RegExp(r'\D'), '');
  if (d.length < 10) return 'Mobile number must be 10 digits';
  if (!RegExp(r'^[6-9]\d{9}$').hasMatch(d)) return 'Please enter a valid 10-digit mobile number';
  return null;
}

/// Follow-up Date rules (create only).
String? leadFormFollowUpError(DateTime? followUp, {DateTime? now}) {
  if (followUp == null) return 'Please select the follow-up date';
  final n = now ?? DateTime.now();
  if (followUp.isBefore(n.subtract(const Duration(minutes: 1)))) return 'Follow-up date cannot be in the past';
  return null;
}

/// Pincode rules: required + 6 digits.
String? leadFormPincodeError(String pincode) {
  if (pincode.isEmpty) return 'Pincode is required';
  if (!RegExp(r'^[0-9]{6}$').hasMatch(pincode)) return 'Please enter a valid 6-digit pincode';
  return null;
}

/// Confirm password rules (`AddLead.jsx`): required & must match when password set.
String? leadFormConfirmPasswordError(String password, String confirm) {
  if (password.isEmpty && confirm.isEmpty) return null;
  if (confirm.isEmpty) return 'Please confirm the lead password';
  if (confirm != password) return 'Passwords do not match';
  return null;
}

// ─── Google Maps link autofill (CZe / C0 / wZe) ──────────────────────────────

/// Whether the web autofills address / district from this Location URL.
bool leadFormIsMapsLink(String url) =>
    url.contains('google.com/maps') || url.contains('maps.app.goo.gl') || url.contains('goo.gl/maps');

class GoogleMapsLink {
  const GoogleMapsLink({this.lat, this.lng, this.placeName});
  final double? lat;
  final double? lng;
  final String? placeName;
}

String _decode(String s) {
  final plus = s.replaceAll('+', ' ');
  try {
    return Uri.decodeComponent(plus).trim();
  } catch (_) {
    return plus.trim();
  }
}

/// CZe — coordinates and place name in a Google Maps URL.
GoogleMapsLink parseGoogleMapsLink(String url) {
  final t = url.trim();
  double? lat, lng;
  String? place;
  final at = RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(t);
  if (at != null) {
    lat = double.parse(at[1]!);
    lng = double.parse(at[2]!);
  }
  if (lat == null || lng == null || lat == 0 || lng == 0) {
    final q = RegExp(r'[?&](?:q|ll|query)=(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(t);
    if (q != null) {
      lat = double.parse(q[1]!);
      lng = double.parse(q[2]!);
    }
  }
  final p = RegExp(r'/place/([^/@?]+)').firstMatch(t);
  if (p != null) place = _decode(p[1]!);
  if (place == null || place.isEmpty) {
    final q = RegExp(r'[?&]q=([^&]+)').firstMatch(t);
    if (q != null && !q[1]!.contains(',')) place = _decode(q[1]!);
  }
  return GoogleMapsLink(lat: lat, lng: lng, placeName: (place ?? '').isEmpty ? null : place);
}

/// C0 — loose Tamil Nadu district match ("Coimbatore District" → Coimbatore).
String? leadFormLooseDistrict(String? value) {
  if (value == null || value.isEmpty) return null;
  final t = value.toLowerCase().replaceAll(RegExp('district', caseSensitive: false), '').trim();
  for (final d in tamilNaduDistricts) {
    final n = d.toLowerCase();
    if (n == t || t.contains(n) || n.contains(t)) return d;
  }
  // Other spellings maps use ("Kancheepuram", "Thiruvallur", …).
  return matchTamilNaduDistrict(value);
}

class LeadMapsAutofill {
  const LeadMapsAutofill({this.address = '', this.district, this.location = '', this.pincode = ''});
  final String address;
  final String? district;
  final String location;
  final String pincode;
}

/// wZe — the place name of the link, refined by an OpenStreetMap reverse
/// geocode ([geo], the Nominatim JSON) when the link has coordinates.
LeadMapsAutofill composeMapsAutofill(GoogleMapsLink link, Json? geo) {
  var address = '';
  String? district;
  var location = '';
  var pincode = '';
  final place = link.placeName;
  if (place != null && place.isNotEmpty) {
    final parts = place.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    address = place;
    location = parts.isEmpty ? '' : parts.first;
    for (final p in parts) {
      final d = leadFormLooseDistrict(p);
      if (d != null) {
        district = d;
        break;
      }
    }
  }
  if (geo != null) {
    final a = asJson(geo['address']);
    String f(List<String> keys) => str(a, keys);
    final road = f(const ['road', 'street']);
    final area = f(const ['suburb', 'neighbourhood', 'residential', 'subdistrict']);
    final city = f(const ['city', 'town', 'village', 'county']);
    final stateDistrict = f(const ['state_district', 'county', 'city']);
    var code = f(const ['postcode']).replaceAll(RegExp(r'\D'), '');
    if (code.length > 6) code = code.substring(0, 6);
    final l =
        leadFormLooseDistrict(stateDistrict) ?? leadFormLooseDistrict(city) ?? leadFormLooseDistrict(area) ?? district;
    final bits = [
      road,
      area,
      city == l ? '' : city,
      l ?? '',
      code.isNotEmpty ? '- $code' : '',
    ].where((e) => e.isNotEmpty);
    address = bits.isNotEmpty ? bits.join(', ') : str(geo, const ['display_name'], address);
    district = l;
    if (code.isNotEmpty) pincode = code;
    location = area.isNotEmpty ? area : (city.isNotEmpty ? city : (road.isNotEmpty ? road : location));
  }
  return LeadMapsAutofill(address: address, district: district, location: location, pincode: pincode);
}

/// The reverse geocode the web runs in the browser (OpenStreetMap Nominatim).
Future<Json?> leadFormReverseGeocode(double lat, double lng) async {
  try {
    final res = await Dio().get<dynamic>(
      'https://nominatim.openstreetmap.org/reverse',
      queryParameters: {'format': 'json', 'lat': lat, 'lon': lng, 'zoom': 18, 'addressdetails': 1},
      options: Options(headers: {'Accept-Language': 'en'}, responseType: ResponseType.json),
    );
    return res.statusCode == 200 ? asJson(res.data) : null;
  } catch (_) {
    return null;
  }
}

/// wZe — address / district details for a pasted Google Maps link.
Future<LeadMapsAutofill> leadFormMapsAutofill(
  String url, {
  Future<Json?> Function(double lat, double lng) reverse = leadFormReverseGeocode,
}) async {
  final link = parseGoogleMapsLink(url);
  Json? geo;
  if (link.lat != null && link.lng != null && link.lat != 0 && link.lng != 0) geo = await reverse(link.lat!, link.lng!);
  return composeMapsAutofill(link, geo);
}
