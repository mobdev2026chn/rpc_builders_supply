import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/utils/json.dart';
import '../../../../core/utils/uploads.dart';
import '../../users/designation_scope.dart';
import '../hr_models.dart';
import '../hr_repository.dart';

// Employees (web: hrmanagement/Employees.jsx, AddEmployee.jsx,
// EmployeeDetail.jsx, utils/employeeReassign.jsx; backend:
// models/employee.model.js, services/employee.service.js,
// validators/employee.validator.js). Pure logic, kept apart from the screens
// so it can be tested.

// ─── Option lists (AddEmployee.jsx) ─────────────────────────────────────────

const employeeGenders = ['Male', 'Female', 'Other'];
const employeeBloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
const employeeMaritalStatuses = ['Single', 'Married'];
const employeeTypes = ['Full-Time', 'Part-Time', 'Contract', 'Intern', 'Probation'];
const employmentStatuses = ['Active', 'Inactive', 'Resigned', 'Terminated'];
const salaryDeductionModes = ['Percentage', 'Amount'];
const employeeQualifications = [
  '10th / SSLC',
  '12th / HSC',
  'Diploma',
  "Bachelor's Degree",
  "Master's Degree",
  'Ph.D.',
  'Certification',
];
const employeeSalaryTypes = ['Monthly', 'Weekly', 'Hourly'];
const employeeSources = ['Referral', 'Social Media'];
const employeeExperienceTypes = ['Fresher', 'Experienced'];

/// `EMPLOYEE_FILE_ACCEPT`.
const employeeFileExtensions = [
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

/// The Designation select: `ALL_DESIGNATIONS` (FIXED_DESIGNATIONS +
/// SuperAdmin) without Agent, Vendor and SuperAdmin.
final List<String> employeeDesignations = [
  for (final d in webFixedDesignations)
    if (!const {'agent', 'vendor', 'superadmin'}.contains(d.toLowerCase())) d,
];

// ─── Formatting ───────────────────────────────────────────────────────────────

final _ymd = DateFormat('yyyy-MM-dd');

/// `d.format('YYYY-MM-DD')`, or '' for no date.
String ymdOrEmpty(DateTime? d) => d == null ? '' : _ymd.format(d);

/// JS `String(n)` of a number: no trailing `.0`.
String jsNum(num n) {
  if (n is int || n == n.roundToDouble()) return n.toInt().toString();
  return n.toString();
}

/// `dayjs(v)` for a stored date ("2026-01-15" or an ISO time), as a local
/// calendar day; null when missing or unparsable.
DateTime? parseWebDay(dynamic v) {
  if (v is! String || v.trim().isEmpty) return null;
  final d = DateTime.tryParse(v.trim());
  if (d == null) return null;
  final l = d.isUtc ? d.toLocal() : d;
  return DateTime(l.year, l.month, l.day);
}

/// `isDurableFileUrl` / `isViewableFileUrl`: an http(s) link.
bool isDurableFileUrl(String url) => RegExp(r'^https?://', caseSensitive: false).hasMatch(url);

/// `calculateAnnualSalaryLpa` (utils/salaryCalculations.js) as the form's
/// read-only "Annualized Salary (LPA)" text: '' without an amount.
String annualizedSalaryText(num? amount, String? salaryType) {
  if (amount == null) return '';
  const periods = {'Monthly': 12, 'Weekly': 52, 'Daily': 260};
  final p = periods[(salaryType ?? '').isEmpty ? 'Monthly' : salaryType];
  if (p == null) return '';
  final lpa = num.parse((amount * p / 100000).toStringAsFixed(2));
  return '${jsNum(lpa)} LPA';
}

// ─── Status colours (STATUS_COLOR) ──────────────────────────────────────────

const empGreen = Color(0xFF16A34A);
const empBlue = Color(0xFF2563EB);
const empAmber = Color(0xFFD97706);
const empRed = Color(0xFFDC2626);
const empSlate = Color(0xFF64748B);
const empOrange = Color(0xFFEA580C);
const empPurple = Color(0xFF7C3AED);
const empCyan = Color(0xFF0891B2);

/// antd tag colours of `STATUS_COLOR`: success, processing, warning,
/// default, error.
Color employeeStatusColor(String status) => switch (status) {
  'Active' => empGreen,
  'Probation' => empBlue,
  'On Leave' => empAmber,
  'Resigned' || 'Terminated' => empRed,
  _ => empSlate,
};

// ─── Employee fields ────────────────────────────────────────────────────────

/// The fields the employees screens read, by their web names.
extension EmployeeFields on Employee {
  String field(String key) => str(raw, [key]);

  String get firstName => field('firstName');
  String get lastName => field('lastName');

  /// `${firstName} ${lastName}`.trim() || name.
  String get fullName {
    final full = '$firstName $lastName'.trim();
    return full.isNotEmpty ? full : str(raw, const ['name']);
  }

  String get role => field('role');
  String get employeeType => field('employeeType');
  String get workLocation => field('workLocation');
  String get branch => field('branch');
  String get employmentStatus => field('employmentStatus');
  String get experienceType => field('experienceType');
  String get emailAddress => field('emailAddress');
  String get mobileNumber => field('mobileNumber');
  String get profilePhoto => field('profilePhoto');
  String get dateOfJoining => field('dateOfJoining');
}

// ─── Filters (FilterDataBar + search + joining range) ──────────────────────

/// One "Field IS Value" condition of the Filter Data modal.
class EmpCondition {
  EmpCondition(this.field, [this.value = '']);
  String field;
  String value;
  EmpCondition copy() => EmpCondition(field, value);
}

/// A field of `employeeFilterFields`.
class EmpFilterField {
  const EmpFilterField(this.key, this.label, {this.options, this.match});
  final String key;
  final String label;

  /// Non-null for a select field.
  final List<String>? options;

  /// A custom matcher (`match(e, v)`), else the generic one.
  final bool Function(Employee e, String value)? match;

  bool get isSelect => options != null;
}

List<String> _distinct(Iterable<String> values) {
  final seen = <String>{};
  return [
    for (final v in values)
      if (v.isNotEmpty && seen.add(v)) v,
  ];
}

/// `employeeFilterFields`: the select options of Employee Type and Work
/// Location are the distinct values of the loaded rows.
List<EmpFilterField> employeeFilterFields(List<Employee> all) => [
  const EmpFilterField('employeeId', 'Employee ID'),
  EmpFilterField(
    'firstName',
    'Employee Name',
    match: (e, v) => '${e.firstName} ${e.lastName}'.toLowerCase().contains(v.toLowerCase()),
  ),
  const EmpFilterField('mobileNumber', 'Mobile'),
  const EmpFilterField('emailAddress', 'Email'),
  EmpFilterField(
    'designation',
    'Designation / Role',
    match: (e, v) => '${e.field('designation')} ${e.role}'.toLowerCase().contains(v.toLowerCase()),
  ),
  const EmpFilterField(
    'employmentStatus',
    'Status',
    options: ['Active', 'Probation', 'On Leave', 'Inactive', 'Resigned'],
  ),
  EmpFilterField('employeeType', 'Employee Type', options: _distinct(all.map((e) => e.employeeType))),
  EmpFilterField('workLocation', 'Work Location', options: _distinct(all.map((e) => e.workLocation))),
];

/// `matchesFilterConditions`: every condition with a field and a value
/// must match (text: contains, select: equal, case-insensitive).
bool matchesEmployeeConditions(Employee e, List<EmpCondition> conditions, List<EmpFilterField> fields) {
  for (final cond in conditions) {
    final val = cond.value.trim().toLowerCase();
    if (cond.field.isEmpty || val.isEmpty) continue;
    final meta = fields.where((f) => f.key == cond.field).firstOrNull;
    if (meta?.match != null) {
      if (!meta!.match!(e, cond.value)) return false;
      continue;
    }
    final cell = e.field(cond.field).toLowerCase();
    final ok = meta?.isSelect == true ? cell == val : cell.contains(val);
    if (!ok) return false;
  }
  return true;
}

/// `filteredEmployees`: joining-date range (inclusive by day; rows without
/// a joining date drop out), the applied conditions, then the search over
/// name, ID, email, mobile, designation and role.
List<Employee> filterEmployees(
  List<Employee> rows, {
  String search = '',
  DateTimeRange? range,
  List<EmpCondition> conditions = const [],
  List<EmpFilterField> fields = const [],
}) {
  final q = search.trim().toLowerCase();
  final from = range == null ? null : DateTime(range.start.year, range.start.month, range.start.day);
  final to = range == null ? null : DateTime(range.end.year, range.end.month, range.end.day);
  return rows.where((e) {
    if (from != null && to != null) {
      final d = parseWebDay(e.dateOfJoining);
      if (d == null || d.isBefore(from) || d.isAfter(to)) return false;
    }
    if (conditions.isNotEmpty && !matchesEmployeeConditions(e, conditions, fields)) {
      return false;
    }
    if (q.isEmpty) return true;
    return '${e.firstName} ${e.lastName}'.toLowerCase().contains(q) ||
        e.employeeId.toLowerCase().contains(q) ||
        e.emailAddress.toLowerCase().contains(q) ||
        e.mobileNumber.toLowerCase().contains(q) ||
        e.field('designation').toLowerCase().contains(q) ||
        e.role.toLowerCase().contains(q);
  }).toList();
}

/// The four KPI cards, over the filtered rows.
class EmployeeKpis {
  EmployeeKpis(List<Employee> rows)
    : total = rows.length,
      active = rows.where((e) => e.employmentStatus == 'Active').length,
      probationOrLeave = rows
          .where((e) => e.employmentStatus == 'Probation' || e.employmentStatus == 'On Leave')
          .length,
      experienced = rows.where((e) => e.experienceType == 'Experienced').length;

  final int total;
  final int active;
  final int probationOrLeave;
  final int experienced;
}

// ─── Export (handleExport) ──────────────────────────────────────────────────

final employeeExportColumns = <(String, String Function(Employee))>[
  ('Employee ID', (e) => e.employeeId),
  ('Full Name', (e) => '${e.firstName} ${e.lastName}'.trim()),
  ('Gender', (e) => e.field('gender')),
  ('Mobile', (e) => e.mobileNumber),
  ('Email', (e) => e.emailAddress),
  ('Employee Type', (e) => e.employeeType),
  ('Role', (e) => e.role),
  ('Designation', (e) => e.field('designation')),
  ('Work Location', (e) => e.workLocation),
  ('Date of Joining', (e) => e.dateOfJoining),
  ('Status', (e) => e.employmentStatus),
  ('Experience Type', (e) => e.experienceType),
];

// ─── Import (handleDownloadTemplate / handleImportFile) ─────────────────────

const employeeImportTemplateHeaders = [
  'First Name',
  'Last Name',
  'Gender',
  'Date of Birth',
  'Mobile Number',
  'Email Address',
  'Employee Type',
  'Role',
  'Designation',
  'Date of Joining',
  'Employment Status',
  'Work Location',
  'City',
  'District',
  'State',
  'Country',
  'Pincode',
];

const employeeImportTemplateRow = [
  'Suresh',
  'Kumar',
  'Male',
  '1994-05-12',
  '9876543210',
  'suresh.k@rpcbuildersupply.in',
  'Full-Time',
  'Sales Executive',
  'Sales Executive',
  '2026-01-15',
  'Active',
  'Head Office - Chennai',
  'Chennai',
  'Chennai',
  'Tamil Nadu',
  'India',
  '600001',
];

/// `String(r[a] || r[b] || fallback).trim()`.
String _cell(Map<String, String> r, List<String> keys, [String fallback = '']) {
  for (final k in keys) {
    final v = r[k];
    if (v != null && v.isNotEmpty) return v.trim();
  }
  return fallback.trim();
}

/// One sheet row as the employee the import creates, or null when it has
/// neither a first name nor an email (the web skips such rows).
Json? employeeFromImportRow(Map<String, String> r, {DateTime? now}) {
  final keep = const ['First Name', 'firstName', 'Email Address', 'emailAddress'].any((k) => (r[k] ?? '').isNotEmpty);
  if (!keep) return null;
  final today = DateFormat('yyyy-MM-dd').format((now ?? DateTime.now()).toUtc());
  final digits = _cell(r, const ['Mobile Number', 'mobileNumber']).replaceAll(RegExp(r'\D'), '');
  return {
    'firstName': _cell(r, const ['First Name', 'firstName']),
    'lastName': _cell(r, const ['Last Name', 'lastName']),
    'gender': _cell(r, const ['Gender', 'gender'], 'Male'),
    'dateOfBirth': _cell(r, const ['Date of Birth', 'dateOfBirth'], '1995-01-01'),
    'mobileNumber': digits.length > 10 ? digits.substring(digits.length - 10) : digits,
    'emailAddress': _cell(r, const ['Email Address', 'emailAddress']),
    'employeeType': _cell(r, const ['Employee Type', 'employeeType'], 'Full-Time'),
    'role': _cell(r, const ['Role', 'role'], 'Sales Executive'),
    'designation': _cell(r, const ['Designation', 'designation'], 'Sales Executive'),
    'dateOfJoining': _cell(r, const ['Date of Joining', 'dateOfJoining'], today),
    'employmentStatus': _cell(r, const ['Employment Status', 'employmentStatus'], 'Active'),
    'workLocation': _cell(r, const ['Work Location', 'workLocation'], 'Head Office - Chennai'),
    'city': _cell(r, const ['City', 'city'], 'Chennai'),
    'district': _cell(r, const ['District', 'district'], 'Chennai'),
    'state': _cell(r, const ['State', 'state'], 'Tamil Nadu'),
    'country': _cell(r, const ['Country', 'country'], 'India'),
    'pincode': _cell(r, const ['Pincode', 'pincode'], '600001'),
    'experienceType': 'Fresher',
    'experiences': <Json>[],
    'educations': <Json>[],
  };
}

// ─── Files ({uid, name, url, key, mimeType, size}) ──────────────────────────

/// An employee document as stored and as `uploadEmployeeFile` returns it.
class EmpFile {
  const EmpFile({required this.uid, required this.name, this.url = '', this.key = '', this.mimeType = '', this.size});

  /// The upload response's `file`.
  factory EmpFile.fromMeta(Json m) => EmpFile(
    uid: str(m, const ['uid']),
    name: str(m, const ['name'], 'document'),
    url: str(m, const ['url']),
    key: str(m, const ['key']),
    mimeType: str(m, const ['mimeType', 'mimetype']),
    size: numOrNull(m, const ['size']),
  );

  final String uid;
  final String name;
  final String url;
  final String key;
  final String mimeType;
  final num? size;

  bool get isDurable => isDurableFileUrl(url);

  bool get isImage =>
      mimeType.startsWith('image/') ||
      RegExp(r'\.(jpe?g|png|webp|gif|avif|bmp|tiff?)$', caseSensitive: false).hasMatch(name);

  /// `extractFileMeta`: null unless the file has an http(s) link.
  Json? toMeta() => isDurable
      ? {
          'uid': uid,
          'name': name,
          'url': url,
          if (key.isNotEmpty) 'key': key,
          if (mimeType.isNotEmpty) 'mimeType': mimeType,
          'size': ?size,
        }
      : null;

  static EmpFile _fromStored(Json d, String uid, String name) => EmpFile(
    uid: str(d, const ['uid'], uid),
    name: str(d, const ['name'], name),
    url: isDurableFileUrl(str(d, const ['url'])) ? str(d, const ['url']) : '',
    key: str(d, const ['key']),
    mimeType: str(d, const ['mimeType', 'mimetype']),
    size: numOrNull(d, const ['size']),
  );

  /// `toUploadFileList(doc)[0]` — what the edit form shows for a stored
  /// document (the first of an array).
  static EmpFile? fromStored(dynamic doc) {
    if (doc is List) {
      final list = asJsonList(doc);
      if (list.isEmpty) return null;
      final d = list.first;
      return _fromStored(d, 'file-0-${str(d, const ['name'])}', 'document-1');
    }
    if (doc is! Map) return null;
    final d = asJson(doc);
    return _fromStored(d, 'file-${str(d, const ['name'])}', 'document');
  }

  /// `getDocumentFile` of the detail page: the first file of an array with
  /// a link (else the first), with its link only when it is http(s).
  static EmpFile? forView(dynamic doc) {
    if (doc is List) {
      final list = asJsonList(doc);
      if (list.isEmpty) return null;
      final d = list.firstWhere((x) => isDurableFileUrl(str(x, const ['url'])), orElse: () => list.first);
      return _fromStored(d, '', '');
    }
    if (doc is! Map) return null;
    return _fromStored(asJson(doc), '', '');
  }
}

// ─── Form values (AddEmployee.jsx) ──────────────────────────────────────────

/// `form.setFieldsValue` for a new employee: defaults, plus the candidate
/// of an interview conversion (`location.state.candidate`).
Json newEmployeeFormValues({String employeeId = '', Json? candidate, DateTime? today}) {
  final years = candidate == null ? 0 : numOrNull(candidate, const ['experienceYears']) ?? 0;
  final now = today ?? DateTime.now();
  final values = <String, dynamic>{
    'employeeId': employeeId,
    'country': 'India',
    'state': 'Tamil Nadu',
    'salaryType': 'Monthly',
    'providentFundMode': 'Percentage',
    'providentFund': 0,
    'employeeStateInsuranceMode': 'Percentage',
    'employeeStateInsurance': 0,
    'employmentStatus': 'Active',
    'experienceType': candidate != null && years > 0 ? 'Experienced' : 'Fresher',
    'totalExperienceYears': candidate != null && years > 0 ? years : 0,
    'totalExperienceMonths': 0,
    'dateOfJoining': DateTime(now.year, now.month, now.day),
    'educations': <Json>[<String, dynamic>{}],
  };
  if (candidate != null) {
    final applied = str(candidate, const ['appliedFor']);
    values.addAll({
      'firstName': str(candidate, const ['firstName']),
      'lastName': str(candidate, const ['lastName']),
      'mobileNumber': str(candidate, const ['mobileNumber']),
      'emailAddress': str(candidate, const ['emailAddress']),
      'designation': applied.isEmpty ? null : applied,
      'role': applied.isEmpty ? null : applied,
      'salaryType': str(candidate, const ['salaryType'], 'Monthly'),
      'salaryAmount': numOrNull(candidate, const ['salaryAmount']),
      'resume': EmpFile.fromStored(candidate['resume']),
    });
  }
  return values;
}

String? _opt(Json e, String key) {
  final v = str(e, [key]);
  return v.isEmpty ? null : v;
}

/// The edit form's `form.setFieldsValue(existingEmployee…)`.
Json employeeFormValues(Json e) {
  final educations = asJsonList(e['educations']);
  return {
    'employeeId': str(e, const ['employeeId']),
    'firstName': str(e, const ['firstName']),
    'lastName': str(e, const ['lastName']),
    'gender': _opt(e, 'gender'),
    'dateOfBirth': parseWebDay(e['dateOfBirth']),
    'bloodGroup': _opt(e, 'bloodGroup'),
    'mobileNumber': str(e, const ['mobileNumber']),
    'alternateMobileNumber': str(e, const ['alternateMobileNumber']),
    'emailAddress': str(e, const ['emailAddress']),
    'maritalStatus': _opt(e, 'maritalStatus'),
    'emergencyContactName': str(e, const ['emergencyContactName']),
    'emergencyContactNumber': str(e, const ['emergencyContactNumber']),
    'addressLine1': str(e, const ['addressLine1']),
    'addressLine2': str(e, const ['addressLine2']),
    'country': str(e, const ['country'], 'India'),
    'state': str(e, const ['state'], 'Tamil Nadu'),
    'district': _opt(e, 'district'),
    'city': str(e, const ['city']),
    'pincode': str(e, const ['pincode']),
    'employeeType': _opt(e, 'employeeType'),
    'role': _opt(e, 'role'),
    'designation': _opt(e, 'designation'),
    'salaryType': str(e, const ['salaryType'], 'Monthly'),
    'salaryAmount': numOrNull(e, const ['salaryAmount', 'basicSalary', 'salary']),
    'providentFundMode': salaryDeductionModes.contains(str(e, const ['providentFundMode']))
        ? str(e, const ['providentFundMode'])
        : 'Percentage',
    'providentFund': numOrNull(e, const ['providentFund']) ?? 0,
    'employeeStateInsuranceMode': salaryDeductionModes.contains(str(e, const ['employeeStateInsuranceMode']))
        ? str(e, const ['employeeStateInsuranceMode'])
        : 'Percentage',
    'employeeStateInsurance': numOrNull(e, const ['employeeStateInsurance']) ?? 0,
    'incentiveTemplateId': _opt(e, 'incentiveTemplateId'),
    'reportingManager': _opt(e, 'reportingManager'),
    'dateOfJoining': parseWebDay(e['dateOfJoining']),
    'employmentStatus': str(e, const ['employmentStatus'], 'Active'),
    'branch': _opt(e, 'branch'),
    'workShift': _opt(e, 'workShift'),
    'probationPeriod': numOrNull(e, const ['probationPeriod']),
    'confirmationDate': parseWebDay(e['confirmationDate']),
    'employeeSource': _opt(e, 'employeeSource'),
    'referralPersonName': str(e, const ['referralPersonName']),
    'referralPhoneNumber': str(e, const ['referralPhoneNumber']),
    'socialMediaPlatform': str(e, const ['socialMediaPlatform']),
    'experienceType': str(e, const ['experienceType'], 'Fresher'),
    'totalExperienceYears': numOrNull(e, const ['totalExperienceYears']) ?? 0,
    'totalExperienceMonths': numOrNull(e, const ['totalExperienceMonths']) ?? 0,
    'experiences': [
      for (final x in asJsonList(e['experiences']))
        {
          ...x,
          'employmentStartDate': parseWebDay(x['employmentStartDate']),
          'employmentEndDate': parseWebDay(x['employmentEndDate']),
          'experienceCertificate': EmpFile.fromStored(x['experienceCertificate']),
        },
    ],
    'educations': educations.isEmpty
        ? <Json>[<String, dynamic>{}]
        : [
            for (final x in educations)
              {
                ...x,
                'yearOfPassing': int.tryParse(str(x, const ['yearOfPassing'])),
                'certificate': EmpFile.fromStored(x['certificate']),
              },
          ],
    'accountHolderName': str(e, const ['accountHolderName']),
    'bankName': str(e, const ['bankName']),
    'accountNumber': str(e, const ['accountNumber']),
    'confirmAccountNumber': str(e, const ['confirmAccountNumber', 'accountNumber']),
    'ifscCode': str(e, const ['ifscCode']),
    'branchName': str(e, const ['branchName']),
    'upiId': str(e, const ['upiId']),
    'personalAccountHolderName': str(e, const ['personalAccountHolderName']),
    'personalBankName': str(e, const ['personalBankName']),
    'personalAccountNumber': str(e, const ['personalAccountNumber']),
    'personalConfirmAccountNumber': str(e, const ['personalConfirmAccountNumber', 'personalAccountNumber']),
    'personalIfscCode': str(e, const ['personalIfscCode']),
    'personalBranchName': str(e, const ['personalBranchName']),
    'personalUpiId': str(e, const ['personalUpiId']),
    'aadhaarNumber': str(e, const ['aadhaarNumber']),
    'panNumber': str(e, const ['panNumber']),
    'aadhaarDocument': EmpFile.fromStored(e['aadhaarDocument']),
    'panDocument': EmpFile.fromStored(e['panDocument']),
    'resume': EmpFile.fromStored(e['resume']),
    'offerLetter': EmpFile.fromStored(e['offerLetter']),
    'appointmentLetter': EmpFile.fromStored(e['appointmentLetter']),
    'insuranceDocument': EmpFile.fromStored(e['insuranceDocument']),
    'otherDocuments': [
      for (final d in asJsonList(e['otherDocuments']))
        str(d, const ['documentName']).isNotEmpty || d['documentFile'] != null
            ? {
                'documentName': str(d, const ['documentName']),
                'documentNumber': str(d, const ['documentNumber']),
                'documentFile': EmpFile.fromStored(d['documentFile']),
              }
            : {
                'documentName': str(d, const ['name'], 'Document'),
                'documentNumber': '',
                'documentFile': EmpFile.fromStored(d),
              },
    ],
  };
}

/// The six single-document fields of "Identification & Documents".
const employeeDocumentKeys = [
  'aadhaarDocument',
  'panDocument',
  'resume',
  'offerLetter',
  'appointmentLetter',
  'insuranceDocument',
];

/// `handleSubmit`'s check that Aadhaar, PAN, Resume, Offer Letter, every
/// education certificate, and (when Experienced) every experience certificate
/// have an uploaded http(s) file — matching Web `AddEmployee.jsx` & Backend
/// `employee.validator.js`.
bool hasRequiredEmployeeDocuments(Json values) {
  EmpFile? f(dynamic v) => v is EmpFile ? v : null;
  final required = <EmpFile?>[
    f(values['aadhaarDocument']),
    f(values['panDocument']),
    f(values['resume']),
    f(values['offerLetter']),
    for (final edu in asJsonList(values['educations'])) f(edu['certificate']),
    if (values['experienceType'] == 'Experienced')
      for (final exp in asJsonList(values['experiences'])) f(exp['experienceCertificate']),
  ];
  return required.every((x) => x?.toMeta() != null);
}

/// Web `completionPercent` from `AddEmployee.jsx` (`profileCompletion`).
int computeEmployeeCompletionPercent(Json values, {String photoUrl = ''}) {
  bool hasVal(dynamic v) {
    if (v == null) return false;
    if (v is String) return v.trim().isNotEmpty;
    if (v is num) return !v.isNaN;
    if (v is DateTime) return true;
    if (v is List) return v.isNotEmpty;
    if (v is Map) return v.isNotEmpty;
    if (v is EmpFile) return v.toMeta() != null || v.url.isNotEmpty;
    return true;
  }

  bool hasFile(dynamic v) {
    if (v is EmpFile) return v.toMeta() != null || v.url.isNotEmpty;
    if (v is List) return v.isNotEmpty;
    return false;
  }

  final checks = <bool>[
    hasVal(values['employeeId']),
    hasVal(photoUrl),
    hasVal(values['firstName']),
    hasVal(values['lastName']),
    hasVal(values['gender']),
    hasVal(values['dateOfBirth']),
    hasVal(values['bloodGroup']),
    hasVal(values['mobileNumber']),
    hasVal(values['alternateMobileNumber']),
    hasVal(values['emailAddress']),
    hasVal(values['maritalStatus']),
    hasVal(values['emergencyContactName']),
    hasVal(values['emergencyContactNumber']),
    hasVal(values['addressLine1']),
    hasVal(values['addressLine2']),
    hasVal(values['country']),
    hasVal(values['state']),
    hasVal(values['district']),
    hasVal(values['city']),
    hasVal(values['pincode']),
    hasVal(values['employeeType']),
    hasVal(values['designation']),
    hasVal(values['role']),
    hasVal(values['salaryType']),
    hasVal(values['salaryAmount']),
    hasVal(values['providentFund']),
    hasVal(values['employeeStateInsurance']),
    hasVal(values['incentiveTemplateId']),
    hasVal(values['dateOfJoining']),
    hasVal(values['employmentStatus']),
    hasVal(values['branch']),
    hasVal(values['workShift']),
    hasVal(values['probationPeriod']),
    hasVal(values['confirmationDate']),
    hasVal(values['employeeSource']),
    hasVal(values['experienceType']),
    hasVal(values['personalAccountHolderName']),
    hasVal(values['personalBankName']),
    hasVal(values['personalAccountNumber']),
    hasVal(values['personalConfirmAccountNumber']),
    hasVal(values['personalIfscCode']),
    hasVal(values['personalBranchName']),
    hasVal(values['personalUpiId']),
    hasVal(values['accountHolderName']),
    hasVal(values['bankName']),
    hasVal(values['accountNumber']),
    hasVal(values['confirmAccountNumber']),
    hasVal(values['ifscCode']),
    hasVal(values['branchName']),
    hasVal(values['upiId']),
    hasVal(values['aadhaarNumber']),
    hasVal(values['panNumber']),
    hasFile(values['insuranceDocument']),
    hasFile(values['aadhaarDocument']),
    hasFile(values['panDocument']),
    hasFile(values['resume']),
    hasFile(values['offerLetter']),
    hasFile(values['appointmentLetter']),
  ];

  final source = values['employeeSource'];
  if (source == 'Referral') {
    checks.addAll([hasVal(values['referralPersonName']), hasVal(values['referralPhoneNumber'])]);
  } else if (source == 'Social Media') {
    checks.add(hasVal(values['socialMediaPlatform']));
  }

  if (values['experienceType'] == 'Experienced') {
    final firstExp = asJsonList(values['experiences']).firstOrNull ?? const <String, dynamic>{};
    checks.addAll([
      hasVal(values['totalExperienceYears']),
      hasVal(values['totalExperienceMonths']),
      hasVal(firstExp['previousCompanyName'] ?? firstExp['companyName']),
      hasVal(firstExp['previousDesignation'] ?? firstExp['designation']),
      hasVal(firstExp['employmentStartDate']),
      hasVal(firstExp['employmentEndDate']),
    ]);
  }

  final firstEdu = asJsonList(values['educations']).firstOrNull ?? const <String, dynamic>{};
  checks.addAll([
    hasVal(firstEdu['qualification']),
    hasVal(firstEdu['courseName'] ?? firstEdu['courseOrDegree']),
    hasVal(firstEdu['institutionName'] ?? firstEdu['institution']),
    hasVal(firstEdu['yearOfPassing']),
  ]);

  final filled = checks.where((x) => x).length;
  return checks.isEmpty ? 0 : (filled * 100 / checks.length).round();
}

Json _withoutNulls(Json m) => {
  for (final e in m.entries)
    if (e.value != null) e.key: e.value,
};

/// `handleSubmit`'s payload: every form value (unset selects left out, as
/// antd leaves `undefined` out of the JSON) with the web's overrides.
Json buildEmployeePayload(
  Json values, {
  required List<Employee> employees,
  String existingWorkLocation = '',
  String photoUrl = '',
  String photoKey = '',
}) {
  final out = _withoutNulls(values);
  final amount = values['salaryAmount'];
  if (amount is num) {
    out['salaryAmount'] = amount;
    out['basicSalary'] = amount;
    out['salary'] = amount;
  }
  out['profileCompletion'] = values['profileCompletion'] ?? computeEmployeeCompletionPercent(values, photoUrl: photoUrl);
  if (values['salaryType'] == 'Hourly') {
    out['providentFund'] = 0;
    out['employeeStateInsurance'] = 0;
    out.remove('incentiveTemplateId');
  } else {
    out['providentFundMode'] = str(values, const ['providentFundMode'], 'Percentage');
    out['providentFund'] = values['providentFund'] is num ? values['providentFund'] : 0;
    out['employeeStateInsuranceMode'] = str(values, const ['employeeStateInsuranceMode'], 'Percentage');
    out['employeeStateInsurance'] = values['employeeStateInsurance'] is num ? values['employeeStateInsurance'] : 0;
  }
  final branch = '${values['branch'] ?? ''}';
  out['workLocation'] = branch.isNotEmpty ? branch : existingWorkLocation;
  out['profilePhoto'] = photoUrl;
  out['profilePhotoKey'] = photoKey;
  out['dateOfBirth'] = ymdOrEmpty(values['dateOfBirth'] as DateTime?);
  out['dateOfJoining'] = ymdOrEmpty(values['dateOfJoining'] as DateTime?);
  out['confirmationDate'] = ymdOrEmpty(values['confirmationDate'] as DateTime?);
  final mgrId = values['reportingManager'];
  final mgr = mgrId == null ? null : employees.where((e) => e.employeeId == mgrId).firstOrNull;
  out['reportingManagerName'] = mgr == null ? '' : '${mgr.firstName} ${mgr.lastName}';
  final experienced = values['experienceType'] == 'Experienced';
  num n(dynamic v) => v is num ? v : 0;
  out['totalExperienceYears'] = experienced ? n(values['totalExperienceYears']) : 0;
  out['totalExperienceMonths'] = experienced ? n(values['totalExperienceMonths']) : 0;
  out['experiences'] = experienced
      ? [
          for (final x in asJsonList(values['experiences']))
            {
              ..._withoutNulls(x),
              'employmentStartDate': ymdOrEmpty(x['employmentStartDate'] as DateTime?),
              'employmentEndDate': ymdOrEmpty(x['employmentEndDate'] as DateTime?),
              'experienceCertificate': (x['experienceCertificate'] as EmpFile?)?.toMeta(),
            },
        ]
      : <Json>[];
  out['educations'] = [
    for (final x in asJsonList(values['educations']))
      {
        ..._withoutNulls(x),
        'yearOfPassing': x['yearOfPassing'] == null ? '' : '${x['yearOfPassing']}',
        'certificate': (x['certificate'] as EmpFile?)?.toMeta(),
      },
  ];
  out['ifscCode'] = '${values['ifscCode'] ?? ''}'.toUpperCase();
  out['personalIfscCode'] = '${values['personalIfscCode'] ?? ''}'.toUpperCase();
  out['panNumber'] = '${values['panNumber'] ?? ''}'.toUpperCase();
  for (final k in employeeDocumentKeys) {
    out[k] = (values[k] as EmpFile?)?.toMeta();
  }
  out['otherDocuments'] = [
    for (final d in asJsonList(values['otherDocuments']))
      {
        'documentName': '${d['documentName'] ?? ''}',
        'documentNumber': '${d['documentNumber'] ?? ''}',
        'documentFile': (d['documentFile'] as EmpFile?)?.toMeta(),
      },
  ];
  return out;
}

// ─── Validation rules (AddEmployee.jsx) ─────────────────────────────────────

final mobilePattern = RegExp(r'^[6-9]\d{9}$');
final ifscPattern = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');
final panPattern = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]{1}$');
final aadhaarPattern = RegExp(r'^\d{12}$');
final pincodePattern = RegExp(r'^\d{6}$');
final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

/// antd `type: 'email'`.
bool isValidEmail(String v) => _emailPattern.hasMatch(v.trim());

/// The confirm-account rule: both empty, or equal.
bool accountNumbersMatch(String account, String confirm) => (account.isEmpty && confirm.isEmpty) || account == confirm;

// ─── Form option lists ──────────────────────────────────────────────────────

/// `branchSelectOptions`: active branches as `(label, value)`, plus the
/// employee's own branch when it is not among them.
List<(String, String)> branchOptions(List<Json> branches, String? existing) {
  final out = <(String, String)>[
    for (final b in branches)
      if (str(b, const ['status']) == 'Active')
        ('${str(b, const ['branchName'])} (${str(b, const ['district'])})', str(b, const ['branchName'])),
  ];
  if (existing != null && existing.isNotEmpty && !out.any((o) => o.$2.toLowerCase() == existing.toLowerCase())) {
    out.add((existing, existing));
  }
  return out;
}

/// The shift list of the form: shiftTemplates when there are any, else
/// shiftSettings.
List<Json> formShifts(Json settings) {
  final templates = asJsonList(settings['shiftTemplates']);
  return templates.isNotEmpty ? templates : asJsonList(settings['shiftSettings']);
}

/// `shiftSelectOptions`.
List<(String, String)> shiftOptions(List<Json> shifts, String? existing) {
  final out = <(String, String)>[
    for (final s in shifts)
      if (str(s, const ['status']) == 'Active')
        (
          '${str(s, const ['shiftName'])} (${str(s, const ['startTime'])} - ${str(s, const ['endTime'])})',
          str(s, const ['shiftName']),
        ),
  ];
  if (existing != null && existing.isNotEmpty && !out.any((o) => o.$2.toLowerCase() == existing.toLowerCase())) {
    out.add((existing, existing));
  }
  return out;
}

/// `roleOptions`: active roles of the chosen designation (not Customer or
/// SuperAdmin), plus the employee's own role. [roles] are `{name,
/// designation, isActive}` maps.
List<String> roleOptionsFor(List<Json> roles, String? designation, String? existingRole) {
  final norm = (designation ?? '').trim().toLowerCase();
  final names = <String>[];
  if (norm.isNotEmpty) {
    for (final r in roles) {
      if (r['isActive'] == false) continue;
      final name = str(r, const ['name', 'roleName']);
      final lower = name.toLowerCase();
      if (name.isEmpty || lower == 'customer' || lower == 'superadmin') {
        continue;
      }
      if (str(r, const ['designation']).toLowerCase() == norm && !names.contains(name)) {
        names.add(name);
      }
    }
  }
  if (existingRole != null && existingRole.isNotEmpty && !names.contains(existingRole)) {
    names.add(existingRole);
  }
  return names;
}

/// `incentiveTemplates` dropdown options:
/// `${incentiveId} — ${templateName || incentiveId} (${incentiveType || 'Incentive'} · ${calculationPeriod || '45 Days'})`.
List<(String, String)> incentiveTemplateOptions(List<Json> incentives, String? existingId) {
  final out = <(String, String)>[];
  final seen = <String>{};
  for (final inc in incentives) {
    final value = str(inc, const ['incentiveId', 'id', '_id']);
    if (value.isEmpty || !seen.add(value)) continue;
    final idPart = str(inc, const ['incentiveId'], value);
    final namePart = str(inc, const ['templateName'], idPart);
    final typePart = str(inc, const ['incentiveType'], 'Incentive');
    final periodPart = str(inc, const ['calculationPeriod'], '45 Days');
    out.add(('$idPart — $namePart ($typePart · $periodPart)', value));
  }
  if (existingId != null && existingId.isNotEmpty && !seen.contains(existingId)) {
    out.add((existingId, existingId));
  }
  return out;
}

/// `reportingManagerOptions`: every other employee as
/// `${firstName} ${lastName} (${employeeId})` → employeeId.
List<(String, String)> reportingManagerOptions(List<Employee> all, String? currentId) => [
  for (final e in all)
    if (currentId == null || (e.id != currentId && e.employeeId != currentId))
      ('${e.firstName} ${e.lastName} (${e.employeeId})', e.employeeId),
];

// ─── Delete (utils/employeeReassign.jsx) ────────────────────────────────────

/// `requiresReassign`.
bool deleteRequiresReassign(Json deps) =>
    deps['requiresReassign'] == true ||
    numOr(deps, const ['assignedLeadsCount']) > 0 ||
    numOr(deps, const ['reportingCount']) > 0;

/// "N assigned lead(s) and M reporting subordinate(s)".
String reassignCountsText(Json deps) {
  final leads = numOr(deps, const ['assignedLeadsCount']).toInt();
  final reporting = numOr(deps, const ['reportingCount']).toInt();
  return [
    if (leads > 0) '$leads assigned lead${leads == 1 ? '' : 's'}',
    if (reporting > 0) '$reporting reporting subordinate${reporting == 1 ? '' : 's'}',
  ].join(' and ');
}

/// The target select's option label.
String reassignOptionLabel(Employee e) {
  final full = '${e.firstName} ${e.lastName}'.trim();
  final name = full.isNotEmpty
      ? full
      : (str(e.raw, const ['name']).isNotEmpty ? str(e.raw, const ['name']) : e.employeeId);
  final d = e.field('designation');
  return '${e.employeeId} — $name${d.isNotEmpty ? ' ($d)' : ''}';
}

/// The success toast after a delete.
String employeeDeletedMessage(String fromEmpId, Employee? target, Json res) {
  if (target == null) return 'Employee $fromEmpId deleted.';
  final full = '${target.firstName} ${target.lastName}'.trim();
  final name = full.isNotEmpty
      ? full
      : (str(target.raw, const ['name']).isNotEmpty ? str(target.raw, const ['name']) : target.employeeId);
  final leads = numOr(res, const ['reassignedLeadsCount']).toInt();
  final leadsMsg = leads > 0 ? ' ($leads lead${leads == 1 ? '' : 's'} reassigned)' : '';
  return 'Employee $fromEmpId deleted and data merged into $name (${target.employeeId})$leadsMsg.';
}

// ─── Assets tab (EmployeeDetail.jsx) ────────────────────────────────────────

/// The Assets tab's figures for one employee, over GET /hr/assets/
/// allocations, /returns and /damages-fines (one record holds a damage and
/// its fine).
class AssetClearance {
  factory AssetClearance(String empId, List<Json> allocations, List<Json> returns, List<Json> damagesFines) {
    bool mine(Json r) => str(r, const ['employeeId']) == empId;
    final current = allocations.where((a) => mine(a) && str(a, const ['status']) == 'Active').toList();
    final previous = allocations.where((a) => mine(a) && str(a, const ['status']) != 'Active').toList();
    final pendingReturns = returns
        .where((r) => mine(r) && str(r, const ['verificationStatus']) == 'Pending Verification')
        .toList();
    final returned = returns.where((r) => mine(r) && str(r, const ['verificationStatus']) == 'Verified').toList();
    final damaged = damagesFines.where(mine).toList();
    final fines = damagesFines.where((f) => mine(f) && str(f, const ['approvalStatus']) == 'Approved').toList();
    final pendingRecovery = fines
        .where((f) {
          final s = str(f, const ['recoveryStatus']);
          return s != 'Fully Recovered' && s != 'Waived';
        })
        .fold<num>(0, (s, f) => s + numOr(f, const ['remainingBalance']));
    final completed = fines
        .where((f) => str(f, const ['recoveryStatus']) == 'Fully Recovered' || numOr(f, const ['amountRecovered']) > 0)
        .length;
    return AssetClearance._(current, previous, pendingReturns, returned, damaged, fines, pendingRecovery, completed);
  }

  AssetClearance._(
    this.current,
    this.previous,
    this.pendingReturns,
    this.returned,
    this.damaged,
    this.fines,
    this.pendingRecovery,
    this.completedRecoveries,
  );

  final List<Json> current;
  final List<Json> previous;
  final List<Json> pendingReturns;
  final List<Json> returned;
  final List<Json> damaged;
  final List<Json> fines;
  final num pendingRecovery;
  final int completedRecoveries;

  bool get isCleared => current.isEmpty && pendingReturns.isEmpty && pendingRecovery == 0;

  /// The "Previously Allocated & Returned" rows: verified returns, then
  /// the other allocations without a verified return.
  List<Json> get previousRows => [
    ...returned,
    ...previous.where((p) => !returned.any((r) => str(r, const ['allocationId']) == str(p, const ['allocationId']))),
  ];

  /// The approved fine of a damage record.
  Json? fineOf(Json damage) =>
      fines.where((f) => str(f, const ['damageId']) == str(damage, const ['damageId'])).firstOrNull;
}

// ─── API ───────────────────────────────────────────────────────────────────

extension EmployeeApi on HrRepository {
  /// DELETE /employees/:id — `targetEmployeeId` left out when there is no
  /// target (the validator's optional string rejects `null`).
  Future<Json> deleteEmployeeMerging(String id, String? targetEmployeeId) async => asJson(
    await api.delete(
      '/employees/$id',
      body: {if (targetEmployeeId != null && targetEmployeeId.isNotEmpty) 'targetEmployeeId': targetEmployeeId},
    ),
  );

  /// POST /employees/upload → the stored file.
  Future<EmpFile> uploadEmployeeDocument(PickedUpload file) async => EmpFile.fromMeta(await uploadEmployeeFile(file));
}
