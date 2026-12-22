import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/utils/json.dart';
import '../../users/designation_scope.dart';

// Interviews (web: hrmanagement/Interviews.jsx, AddInterview.jsx,
// data/interviewdata.js; backend: models/interview.model.js,
// validators/interview.validator.js). Pure logic, kept apart from the
// screens so it can be tested.

/// `INTERVIEW_STATUSES`.
const interviewStatuses = ['Interview Started', 'Completed', 'Selected', 'Rejected'];

/// `INTERVIEW_MODES` of AddInterview.jsx.
const interviewModes = ['In-Person', 'Online', 'Phone'];

/// The salary type select of AddInterview.jsx.
const interviewSalaryTypes = ['Monthly', 'Weekly', 'Hourly'];

/// `RESUME_FILE_ACCEPT`.
const resumeExtensions = [
  'pdf',
  'doc',
  'docx',
  'png',
  'jpg',
  'jpeg',
  'webp',
  'gif',
  'avif',
  'bmp',
  'tif',
  'tiff', //
];

/// `INTERVIEW_STATUS_TONE` through EditableStatusSelect's TONE_COLOR
/// (brand → orange, warning, success, danger), which also matches the
/// read-only `STATUS_TAG_COLOR` tags.
Color interviewStatusColor(String status) => switch (status) {
  'Interview Started' => const Color(0xFFEA580C),
  'Completed' => const Color(0xFFCA8A04),
  'Selected' => const Color(0xFF16A34A),
  'Rejected' => const Color(0xFFDC2626),
  _ => const Color(0xFF64748B),
};

/// A row of GET /interviews (services/interview.service.js `toInterview`).
class Interview {
  Interview(this.raw);
  final Json raw;

  String get id => str(raw, const ['id', '_id']);
  String get candidateId => str(raw, const ['candidateId']);
  String get firstName => _s('firstName');
  String get lastName => _s('lastName');

  /// `${firstName || ''} ${lastName || ''}`.trim().
  String get fullName => '$firstName $lastName'.trim();
  String get mobileNumber => _s('mobileNumber');
  String get emailAddress => _s('emailAddress');
  String get appliedFor => _s('appliedFor');
  String get role => _s('role');
  String get interviewDate => _s('interviewDate');
  String get interviewMode => _s('interviewMode');
  String get interviewer => _s('interviewer');
  String get notes => _s('notes');
  String get status => _s('status');
  String get salaryType => _s('salaryType');
  num? get experienceYears => numOrNull(raw, const ['experienceYears']);
  num? get salaryAmount => numOrNull(raw, const ['salaryAmount']);
  bool get convertedToStaff => raw['convertedToStaff'] == true;
  String get convertedEmployeeId => _s('convertedEmployeeId');
  Json? get resume => raw['resume'] is Map ? asJson(raw['resume']) : null;

  /// `r.resume?.name`.
  String get resumeName => resume == null ? '' : str(resume!, const ['name']);

  /// The raw text of a field as the web reads it (`r.field || ''`).
  String _s(String key) {
    final v = raw[key];
    if (v == null) return '';
    return v is String ? v : '$v';
  }
}

/// The resume tag text: names over 18 characters are cut to 16 + `…`.
String resumeTagLabel(String name) => name.length > 18 ? '${name.substring(0, 16)}…' : name;

/// `isDurableFileUrl`: only http(s) links are kept in the saved payload.
bool isDurableFileUrl(Object? url) => url is String && RegExp(r'^https?://', caseSensitive: false).hasMatch(url);

/// `extractFileMeta` for one uploaded (or existing) resume: null unless it
/// has a durable URL.
Json? resumeMeta(Json? file) {
  if (file == null || !isDurableFileUrl(file['url'])) return null;
  return {
    'uid': file['uid'],
    'name': file['name'],
    'url': file['url'],
    'key': file['key'],
    'mimeType': file['mimeType'] ?? file['mimetype'],
    'size': file['size'],
  };
}

// ─── Designation / role options (AddInterview.jsx) ─────────────────────────

/// `designationOptions`: ALL_DESIGNATIONS plus the record's own value, minus
/// Agent, Vendor and SuperAdmin.
List<String> interviewDesignationOptions([String existing = '']) {
  final names = <String>{...webFixedDesignations, webSuperAdminDesignation};
  if (existing.isNotEmpty) names.add(existing);
  return names.where((n) => !const {'agent', 'vendor', 'superadmin'}.contains(n.trim().toLowerCase())).toList();
}

/// `roleOptions`: active roles (not Customer / SuperAdmin) whose designation
/// matches the chosen one, raw or normalised, plus the record's own role.
List<String> interviewRoleOptions(List<Json> roles, String designation, [String existingRole = '']) {
  final normSel = webNormalizeDesignation(designation).toLowerCase();
  final rawSel = designation.trim().toLowerCase();
  final matched = <String>{};
  if (normSel.isNotEmpty || rawSel.isNotEmpty) {
    for (final r in roles) {
      if (r['isActive'] == false) continue;
      final name = str(r, const ['name', 'roleName']);
      final nameNorm = name.toLowerCase();
      if (name.isEmpty || nameNorm == 'customer' || nameNorm == 'superadmin') {
        continue;
      }
      final desig = str(r, const ['designation']);
      final desigRaw = desig.toLowerCase();
      final desigNorm = webNormalizeDesignation(desig).toLowerCase();
      if ((normSel.isNotEmpty && desigNorm == normSel) || (rawSel.isNotEmpty && desigRaw == rawSel)) {
        matched.add(name);
      }
    }
  }
  if (existingRole.isNotEmpty) matched.add(existingRole);
  return matched.toList();
}

// ─── Salary (utils/salaryCalculations.js) ───────────────────────────────────

const _salaryPeriodsPerYear = {'Monthly': 12, 'Weekly': 52, 'Daily': 260};

/// `calculateAnnualSalaryLpa`: null for a type without periods (Hourly).
num? annualSalaryLpa(num amount, String salaryType) {
  final periods = _salaryPeriodsPerYear[salaryType];
  if (periods == null || !amount.isFinite) return null;
  return double.parse((amount * periods / 100000).toStringAsFixed(2));
}

/// The read-only "Annualized Salary (LPA)" box: empty without an amount,
/// else `${lpa} LPA` with JS number printing (3 → "3", 3.60 → "3.6").
String annualSalaryText(num? amount, String salaryType) {
  if (amount == null) return '';
  final lpa = annualSalaryLpa(amount, salaryType.isEmpty ? 'Monthly' : salaryType);
  return '${jsNumberText(lpa)} LPA';
}

/// JS `String(n)` for the numbers the page prints (`null` for null).
String jsNumberText(num? n) {
  if (n == null) return 'null';
  if (n % 1 == 0) return n.toInt().toString();
  return n.toString();
}

// ─── Form payload (AddInterview.jsx handleSubmit) ───────────────────────────

/// The body sent to POST /interviews or PUT /interviews/:id: the form values
/// with the date as `YYYY-MM-DD`, numbers coerced and the resume reduced to
/// its file meta. Fields the web form never set are left out.
Json buildInterviewPayload({
  required String candidateId,
  required String firstName,
  required String lastName,
  required String mobileNumber,
  required String emailAddress,
  required String? appliedFor,
  required String? role,
  required String experienceYears,
  required String? salaryType,
  required String salaryAmount,
  required DateTime? interviewDate,
  required String? interviewMode,
  required String interviewer,
  required String notes,
  required String? status,
  required Json? resume,
}) {
  final salary = parseSalaryAmount(salaryAmount);
  return {
    'candidateId': candidateId,
    'firstName': firstName,
    'lastName': lastName,
    'mobileNumber': mobileNumber,
    'emailAddress': emailAddress,
    'appliedFor': ?appliedFor,
    'role': ?role,
    'experienceYears': parseExperienceYears(experienceYears),
    'salaryType': ?salaryType,
    'salaryAmount': ?salary,
    'interviewDate': interviewDate == null ? '' : DateFormat('yyyy-MM-dd').format(interviewDate),
    'interviewMode': ?interviewMode,
    'interviewer': interviewer,
    'notes': notes,
    'status': ?status,
    'resume': resumeMeta(resume),
  };
}

/// The experience InputNumber (min 0, max 40): out-of-range values clamp,
/// an empty box is 0 (`Number(values.experienceYears || 0)`).
num parseExperienceYears(String text) {
  final n = num.tryParse(text.trim());
  if (n == null) return 0;
  return n.clamp(0, 40);
}

/// The salary InputNumber (min 0, precision 2): null when empty.
num? parseSalaryAmount(String text) {
  final n = num.tryParse(text.replaceAll(',', '').trim());
  if (n == null) return null;
  final v = n < 0 ? 0 : n;
  final rounded = double.parse(v.toStringAsFixed(2));
  return rounded % 1 == 0 ? rounded.toInt() : rounded;
}

// ─── Validation (AddInterview.jsx Form.Item rules) ──────────────────────────

String? validateFirstName(String v) => v.trim().isEmpty ? 'First name is required' : null;
String? validateLastName(String v) => v.trim().isEmpty ? 'Last name is required' : null;

String? validateMobile(String v) {
  if (v.isEmpty) return 'Mobile number is required';
  return RegExp(r'^\d{10}$').hasMatch(v) ? null : 'Enter a valid 10-digit mobile';
}

String? validateEmail(String v) {
  if (v.isEmpty) return 'Email is required';
  return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim()) ? null : 'Enter a valid email';
}

// ─── List filters (Interviews.jsx `filtered`) ───────────────────────────────

/// One advanced condition of FilterDataBar (`{field, value}`).
class FilterCondition {
  FilterCondition(this.field, [this.value = '']);
  String field;
  String value;

  FilterCondition copy() => FilterCondition(field, value);
}

enum FilterFieldType { text, select, date }

/// One entry of `interviewFilterFields`.
class InterviewFilterField {
  const InterviewFilterField(this.key, this.label, this.type, {this.options = const [], this.match});
  final String key;
  final String label;
  final FilterFieldType type;
  final List<String> options;
  final bool Function(Interview row, String value)? match;
}

/// `interviewFilterFields`.
final interviewFilterFields = <InterviewFilterField>[
  const InterviewFilterField('candidateId', 'Candidate ID', FilterFieldType.text),
  InterviewFilterField(
    'firstName',
    'Candidate Name',
    FilterFieldType.text,
    match: (r, v) => '${r.firstName} ${r.lastName}'.toLowerCase().contains(v.toLowerCase()),
  ),
  const InterviewFilterField('mobileNumber', 'Mobile', FilterFieldType.text),
  const InterviewFilterField('emailAddress', 'Email', FilterFieldType.text),
  const InterviewFilterField('appliedFor', 'Designation / Applied For', FilterFieldType.text),
  const InterviewFilterField('interviewer', 'Interviewer', FilterFieldType.text),
  const InterviewFilterField('status', 'Status', FilterFieldType.select, options: interviewStatuses),
  const InterviewFilterField('interviewDate', 'Interview Date', FilterFieldType.date),
];

InterviewFilterField? interviewFilterField(String key) {
  for (final f in interviewFilterFields) {
    if (f.key == key) return f;
  }
  return null;
}

/// `matchesFilterConditions`: every condition must hold (empty ones pass).
bool matchesInterviewConditions(Interview row, List<FilterCondition> conditions) {
  for (final cond in conditions) {
    final val = cond.value.trim().toLowerCase();
    if (cond.field.isEmpty || val.isEmpty) continue;
    final meta = interviewFilterField(cond.field);
    if (meta?.match != null) {
      if (!meta!.match!(row, cond.value)) return false;
      continue;
    }
    final cell = row.raw[cond.field];
    if (meta?.type == FilterFieldType.date) {
      final d = cell == null ? null : DateTime.tryParse('$cell');
      if (d == null || DateFormat('yyyy-MM-dd').format(d) != cond.value.trim()) {
        return false;
      }
      continue;
    }
    final cellStr = (cell == null ? '' : '$cell').trim().toLowerCase();
    if (meta?.type == FilterFieldType.select) {
      if (cellStr != val) return false;
    } else if (!cellStr.contains(val)) {
      return false;
    }
  }
  return true;
}

/// Only conditions with a field and a value are applied (`handleApply`).
List<FilterCondition> validConditions(List<FilterCondition> draft) =>
    draft.where((c) => c.field.isNotEmpty && c.value.trim().isNotEmpty).map((c) => c.copy()).toList();

/// `filtered`: the interview date range (whole days), the advanced
/// conditions, then the search box over name, ID, email, mobile, applied
/// for, role and interviewer.
List<Interview> filterInterviews(
  List<Interview> rows, {
  String search = '',
  DateTimeRange? range,
  List<FilterCondition> conditions = const [],
}) {
  final q = search.trim().toLowerCase();
  return rows.where((row) {
    if (range != null) {
      final d = row.interviewDate.isEmpty ? null : DateTime.tryParse(row.interviewDate);
      if (d == null) return false;
      final day = DateTime(d.year, d.month, d.day);
      final from = DateTime(range.start.year, range.start.month, range.start.day);
      final to = DateTime(range.end.year, range.end.month, range.end.day);
      if (day.isBefore(from) || day.isAfter(to)) return false;
    }
    if (conditions.isNotEmpty && !matchesInterviewConditions(row, conditions)) {
      return false;
    }
    if (q.isEmpty) return true;
    return '${row.firstName} ${row.lastName}'.toLowerCase().contains(q) ||
        row.candidateId.toLowerCase().contains(q) ||
        row.emailAddress.toLowerCase().contains(q) ||
        row.mobileNumber.toLowerCase().contains(q) ||
        row.appliedFor.toLowerCase().contains(q) ||
        row.role.toLowerCase().contains(q) ||
        row.interviewer.toLowerCase().contains(q);
  }).toList();
}

/// `kpis`, over the filtered rows.
class InterviewKpis {
  InterviewKpis(List<Interview> rows)
    : total = rows.length,
      started = rows.where((r) => r.status == 'Interview Started').length,
      selected = rows.where((r) => r.status == 'Selected').length,
      rejected = rows.where((r) => r.status == 'Rejected').length;

  final int total;
  final int started;
  final int selected;
  final int rejected;
}

// ─── Convert to staff (handleConvertToStaff) ────────────────────────────────

/// The `state` AddEmployee reads: `interviewId` only for a candidate not yet
/// converted (an already-converted one just opens the prefilled form).
Json convertToStaffExtra(Interview row) => {
  'fromInterview': true,
  if (!row.convertedToStaff) 'interviewId': row.id,
  'candidate': row.raw,
};

// ─── Export (handleExport) ──────────────────────────────────────────────────

/// Column labels and values of the export rows.
final interviewExportColumns = <(String, String Function(Interview))>[
  ('Candidate ID', (c) => c.candidateId),
  ('First Name', (c) => c.firstName),
  ('Last Name', (c) => c.lastName),
  ('Mobile Number', (c) => c.mobileNumber),
  ('Email Address', (c) => c.emailAddress),
  ('Designation', (c) => c.appliedFor),
  ('Role', (c) => c.role),
  ('Experience (Yrs)', (c) => jsNumberText(c.experienceYears ?? 0)),
  ('Interview Date', (c) => c.interviewDate),
  ('Mode', (c) => c.interviewMode),
  ('Interviewer', (c) => c.interviewer),
  ('Status', (c) => c.status),
];

// ─── Import (handleImportFile / handleDownloadTemplate) ─────────────────────

/// Headers and the sample row of the import template.
const interviewTemplateHeaders = [
  'First Name',
  'Last Name',
  'Mobile Number',
  'Email Address',
  'Designation',
  'Role', //
  'Experience (Yrs)', 'Interview Date', 'Mode', 'Interviewer', 'Status',
];

List<Object> interviewTemplateRow(DateTime today) => [
  'Arun',
  'Prakash',
  '9876543210',
  'arun.p@example.com',
  'Sales and Purchase',
  'Sales Executive',
  2,
  DateFormat('yyyy-MM-dd').format(today),
  'In-Person',
  'Meenakshi Sundaram',
  'Interview Started',
];

/// Maps spreadsheet rows (header → text) to interview payloads, keeping rows
/// with a first name or an email, exactly as the web import does.
List<Json> mapInterviewImportRows(List<Map<String, String>> rows, {DateTime? today}) {
  final todayKey = DateFormat('yyyy-MM-dd').format(today ?? DateTime.now());
  String pickOr(Map<String, String> r, List<String> keys, [String fallback = '']) {
    for (final k in keys) {
      final v = r[k];
      if (v != null && v.isNotEmpty) return v;
    }
    return fallback;
  }

  final out = <Json>[];
  for (final r in rows) {
    if (pickOr(r, const ['First Name', 'firstName', 'Email Address', 'emailAddress']).isEmpty) {
      continue;
    }
    final digits = pickOr(r, const ['Mobile Number', 'mobileNumber']).replaceAll(RegExp(r'\D'), '');
    // `r['Experience (Yrs)'] ?? r.experienceYears ?? 0`: a present (even
    // empty) column wins; Number('') is 0.
    final expText = r['Experience (Yrs)'] ?? r['experienceYears'] ?? '0';
    final status = r['Status'] ?? '';
    out.add({
      'firstName': pickOr(r, const ['First Name', 'firstName']).trim(),
      'lastName': pickOr(r, const ['Last Name', 'lastName']).trim(),
      'mobileNumber': digits.length > 10 ? digits.substring(digits.length - 10) : digits,
      'emailAddress': pickOr(r, const ['Email Address', 'emailAddress']).trim(),
      'appliedFor': pickOr(r, const ['Designation', 'appliedFor'], 'Sales and Purchase').trim(),
      'role': pickOr(r, const ['Role', 'role']).trim(),
      'experienceYears': num.tryParse(expText.trim().isEmpty ? '0' : expText.trim()) ?? 0,
      'interviewDate': pickOr(r, const ['Interview Date', 'interviewDate'], todayKey).trim(),
      'interviewMode': pickOr(r, const ['Mode', 'interviewMode'], 'In-Person').trim(),
      'interviewer': pickOr(r, const ['Interviewer', 'interviewer']).trim(),
      'status': interviewStatuses.contains(status) ? status : 'Interview Started',
    });
  }
  return out;
}
