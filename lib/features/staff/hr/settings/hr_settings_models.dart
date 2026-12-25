import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/json.dart';

// HR Settings — branches, holidays and unified shift templates.
// Web spec: pages/panel/hrmanagement/HrSettings.jsx, AddShiftTemplate.jsx and
// data/hrsettingsdata.js (hydrated from GET /hr/settings); backend contract:
// services/hrSettings.service.js, validators/hrSettings.validator.js.
// Everything here is pure so it can be unit tested.

// ─── Option lists ────────────────────────────────────────────────────────────

/// `STATUS_OPTIONS`.
const hrSettingStatuses = ['Active', 'Inactive'];

/// `DEFAULT_HOLIDAY_TYPES` (the API's `holidayTypes` win when present).
const defaultHolidayTypes = ['National Holiday', 'Regional Holiday', 'Festival Holiday', 'Company Holiday'];

/// `DEFAULT_CALCULATION_METHODS`.
const defaultCalculationMethods = ['Fixed', 'Actual', 'Hybrid'];

/// `DEFAULT_MISSING_PUNCH_RULES`.
const defaultMissingPunchRules = ['Flag for Regularisation', 'Mark Absent', 'Mark Half Day', 'Hr Review'];

/// `WEEK_DAYS`.
const weekDays = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

/// `FINE_TYPES`.
const fineTypes = ['Fixed Amount', 'Percentage of Daily Salary', 'Half-Day Deduction'];

const unapprovedDeductionRules = ['Hourly Salary Deduction', 'Fixed Fine', 'No Deduction'];
const dailySalaryMethods = ['Monthly / Working Days', 'Monthly / 30 Calendar Days'];
const lateArrivalModes = ['Slab / Fixed Fine', 'Pro-rata Hourly', 'Half-Day After Threshold'];

// antd tag colours used by the page.
const tagPurple = Color(0xFF722ED1);
const tagCyan = Color(0xFF08979C);
const tagGold = Color(0xFFD48806);
const tagBlue = Color(0xFF1677FF);
const tagOrange = Color(0xFFD4380D);
const tagGreen = Color(0xFF389E0D);
const tagGrey = Color(0xFF8C8C8C);
const idOrange = Color(0xFFEA580C);
const applyGreen = Color(0xFF16A34A);

/// `HOLIDAY_TYPE_COLORS[v] || 'purple'`.
Color holidayTypeColor(String type) => switch (type) {
  'Regional Holiday' => tagCyan,
  'Festival Holiday' => tagGold,
  'Company Holiday' => tagBlue,
  _ => tagPurple,
};

/// `<Tag color={v === 'Active' ? 'success' : 'default'}>`.
Color settingStatusColor(String status) => status == 'Active' ? tagGreen : tagGrey;

// ─── JS helpers ──────────────────────────────────────────────────────────────

/// JS `String(v ?? '')` for a value rendered as is (`{r.graceTimeMinutes}`).
String jsText(Object? v) {
  if (v == null) return '';
  if (v is double && v % 1 == 0) return v.toInt().toString();
  return '$v';
}

/// JS truthiness for the `a || b` fallbacks.
bool jsTruthy(Object? v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// `a || b`.
Object? jsOr(Object? a, Object? b) => jsTruthy(a) ? a : b;

/// JS `Number(v)`: null → 0, '' → 0, unparsable → NaN.
double jsNum(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  final s = '$v'.trim();
  if (s.isEmpty) return 0;
  return double.tryParse(s) ?? double.nan;
}

/// JS `Number(v).toFixed(digits)` (NaN stays "NaN").
String jsToFixed(Object? v, int digits) {
  final n = jsNum(v);
  return n.isNaN ? 'NaN' : n.toStringAsFixed(digits);
}

/// JS `Number(x.toFixed(digits))`.
double roundTo(double x, int digits) => double.parse(x.toStringAsFixed(digits));

/// A number for an input or a label: `9`, `4.5`, `8.75`.
String numText(num? v) {
  if (v == null) return '';
  if (v % 1 == 0) return v.toInt().toString();
  return v.toString();
}

/// `id || <field>`: the key the API routes and the web's `rowKey` use.
String recordKey(Json raw, String field) {
  final id = raw['id'];
  if (jsTruthy(id)) return '$id';
  final other = raw[field];
  return jsTruthy(other) ? '$other' : '';
}

final _ymd = DateFormat('yyyy-MM-dd');
final _dmy = DateFormat('dd MMM yyyy');
final _dm = DateFormat('dd MMM');

/// `YYYY-MM-DD` of a day.
String ymd(DateTime d) => _ymd.format(d);

/// `dayjs(v)` as a local calendar day (null when invalid or empty).
DateTime? parseDay(Object? v) {
  if (!jsTruthy(v)) return null;
  final d = DateTime.tryParse('$v'.trim());
  if (d == null) return null;
  final local = d.isUtc ? d.toLocal() : d;
  return DateTime(local.year, local.month, local.day);
}

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

// ─── Records ─────────────────────────────────────────────────────────────────

/// One `shiftTemplates[]` entry (models/hrSettings.model.js shiftTemplateSchema).
class ShiftTemplate {
  ShiftTemplate(this.raw);
  final Json raw;

  /// `r.id || r.templateId` — the edit / apply / delete id.
  String get key => recordKey(raw, 'templateId');
  String get templateId => jsText(raw['templateId']);
  String get templateName => jsText(raw['templateName']);
  String get shiftName => jsText(raw['shiftName']);
  String get shiftCode => jsText(raw['shiftCode']);
  String get startTime => jsText(raw['startTime']);
  String get endTime => jsText(raw['endTime']);
  String get status => jsText(raw['status']);
  bool get allowGeolocation => raw['allowGeolocation'] != false;
  bool get allowSelfie => raw['allowSelfie'] == true;
  List<Json> get leavePolicies => asJsonList(raw['leavePolicies']);
  List<Json> get fineSlabs => asJsonList(raw['fineSlabs']);
  Json get permissionPolicy => asJson(raw['permissionPolicy']);
  Json get deductionRules => asJson(raw['deductionRules']);

  /// `r.id === activeTemplateId || r.templateId === activeTemplateId`.
  bool isApplied(String activeTemplateId) =>
      (raw['id'] != null && '${raw['id']}' == activeTemplateId) ||
      (raw['templateId'] != null && '${raw['templateId']}' == activeTemplateId);

  /// "CL: 12d" tags.
  List<String> get leaveTags => [
    for (final lp in leavePolicies) '${jsText(lp['leaveCode'])}: ${jsText(lp['annualQuota'])}d',
  ];

  String get maxHoursPerPermission => jsText(jsOr(permissionPolicy['maxHoursPerPermission'], 2));
  String get maxHoursPerMonth => jsText(jsOr(permissionPolicy['maxHoursPerMonth'], 6));
  String get maxRequestsPerMonth => jsText(jsOr(permissionPolicy['maxRequestsPerMonth'], 3));
  String get lateArrivalDeductionMode => jsText(jsOr(deductionRules['lateArrivalDeductionMode'], 'Slab / Fixed Fine'));

  DateTime? get createdOrUpdated => parseDay(jsOr(raw['createdAt'], raw['updatedAt']));
}

/// One `branches[]` entry.
class HrBranch {
  HrBranch(this.raw);
  final Json raw;

  /// `r.id || r.branchId`.
  String get key => recordKey(raw, 'branchId');
  String get branchId => jsText(raw['branchId']);
  String get branchName => jsText(raw['branchName']);
  String get district => jsText(raw['district']);
  String get fullAddress => jsText(raw['fullAddress']);
  String get locationUrl => jsText(raw['locationUrl']);
  String get status => jsText(raw['status']);
  Object? get latitude => raw['latitude'];
  Object? get longitude => raw['longitude'];

  /// `(b.status || 'Active') === 'Active'`.
  bool get isActive => jsText(jsOr(raw['status'], 'Active')) == 'Active';

  /// `${Number(lat).toFixed(4)}, ${Number(lng).toFixed(4)}`.
  String get coordinatesText => '${jsToFixed(latitude, 4)}, ${jsToFixed(longitude, 4)}';

  /// `${v || 250} m`.
  String get radiusText => '${jsText(jsOr(raw['allowedRadiusMeters'], 250))} m';

  /// Holiday branch option: label `district || branchName || branchId`,
  /// value `branchId || id`.
  String get optionLabel => jsText(jsOr(jsOr(raw['district'], raw['branchName']), raw['branchId']));
  String get optionValue => jsText(jsOr(raw['branchId'], raw['id']));

  DateTime? get createdOrUpdated => parseDay(jsOr(raw['createdAt'], raw['updatedAt']));
}

/// One `holidays[]` entry.
class HrHoliday {
  HrHoliday(this.raw);
  final Json raw;

  /// `r.id || r.holidayId`.
  String get key => recordKey(raw, 'holidayId');
  String get holidayId => jsText(raw['holidayId']);
  String get holidayName => jsText(raw['holidayName']);
  String get holidayDate => jsText(raw['holidayDate']);
  String get holidayEndDate => jsText(raw['holidayEndDate']);
  String get holidayType => jsText(raw['holidayType']);
  String get branchId => jsText(raw['branchId']);
  String get branchName => jsText(raw['branchName']);
  String get district => jsText(raw['district']);
  String get description => jsText(raw['description']);
  String get status => jsText(raw['status']);

  /// `h.holidayEndDate || h.holidayDate`.
  String get endOrStart => holidayEndDate.isNotEmpty ? holidayEndDate : holidayDate;

  /// `r.district || r.branchName || '—'`.
  String get branchLabel => district.isNotEmpty ? district : (branchName.isNotEmpty ? branchName : '—');

  /// The Date column: `DD MMM YYYY`, or `DD MMM – DD MMM YYYY` with an
  /// "N Days" tag for a multi-day holiday.
  ({String text, int? days}) get dateCell {
    final start = parseDay(raw['holidayDate']);
    if (start == null) return (text: '—', days: null);
    final end = parseDay(raw['holidayEndDate']) ?? start;
    final total = raw['totalDays'];
    final days = jsTruthy(total) ? jsNum(total).round() : (end.difference(start).inDays + 1).clamp(1, 1 << 30);
    if (days <= 1 || end == start) {
      return (text: _dmy.format(start), days: null);
    }
    return (text: '${_dm.format(start)} – ${_dmy.format(end)}', days: days);
  }
}

/// `DEFAULT_PAYSLIP_TEMPLATE` of PayslipTemplatePreview.jsx.
class PayslipTemplateConfig {
  const PayslipTemplateConfig({
    this.payslipTitle = 'SALARY PAYSLIP',
    this.companyName = 'RPC BUILDERS SUPPLY',
    this.tagline = 'Premium Quality  |  Accurate Quantity  |  Trusted Supply',
    this.logoUrl = '',
    this.authorizedSignatureUrl = '',
    this.signatoryTitle = 'Authorized Signatory',
    this.departmentEmail = 'HR & Payroll Department  |  info@rpcbuildersupply.in',
    this.primaryColor = '#0b3b60',
    this.accentColor = '#084c8d',
    this.showAttendanceSummary = true,
    this.showAmountInWords = true,
    this.showBankDetails = true,
    this.notes = defaultNotes,
  });

  static const defaultNotes =
      '1. This is a computer-generated salary payslip and does not require a physical signature.\n'
      '2. Please report any discrepancy in earnings or deductions to HR within 7 working days.';

  static const defaults = PayslipTemplateConfig();

  final String payslipTitle;
  final String companyName;
  final String tagline;
  final String logoUrl;
  final String authorizedSignatureUrl;
  final String signatoryTitle;
  final String departmentEmail;
  final String primaryColor;
  final String accentColor;
  final bool showAttendanceSummary;
  final bool showAmountInWords;
  final bool showBankDetails;
  final String notes;

  factory PayslipTemplateConfig.from(Object? value, [PayslipTemplateConfig? fallback]) {
    final base = fallback ?? defaults;
    if (value is! Map) return base;
    final m = asJson(value);
    String pickStr(String key, String prev) {
      if (!m.containsKey(key) || m[key] == null) return prev;
      return '${m[key]}';
    }

    bool pickBool(String key, bool prev) {
      if (!m.containsKey(key) || m[key] == null) return prev;
      return m[key] == true;
    }

    return PayslipTemplateConfig(
      payslipTitle: pickStr('payslipTitle', base.payslipTitle),
      companyName: pickStr('companyName', base.companyName),
      tagline: pickStr('tagline', base.tagline),
      logoUrl: pickStr('logoUrl', base.logoUrl),
      authorizedSignatureUrl: pickStr('authorizedSignatureUrl', base.authorizedSignatureUrl),
      signatoryTitle: pickStr('signatoryTitle', base.signatoryTitle),
      departmentEmail: pickStr('departmentEmail', base.departmentEmail),
      primaryColor: pickStr('primaryColor', base.primaryColor),
      accentColor: pickStr('accentColor', base.accentColor),
      showAttendanceSummary: pickBool('showAttendanceSummary', base.showAttendanceSummary),
      showAmountInWords: pickBool('showAmountInWords', base.showAmountInWords),
      showBankDetails: pickBool('showBankDetails', base.showBankDetails),
      notes: pickStr('notes', base.notes),
    );
  }

  Json toJson() => {
    'payslipTitle': payslipTitle,
    'companyName': companyName,
    'tagline': tagline,
    'logoUrl': logoUrl,
    'authorizedSignatureUrl': authorizedSignatureUrl,
    'signatoryTitle': signatoryTitle,
    'departmentEmail': departmentEmail,
    'primaryColor': primaryColor,
    'accentColor': accentColor,
    'showAttendanceSummary': showAttendanceSummary,
    'showAmountInWords': showAmountInWords,
    'showBankDetails': showBankDetails,
    'notes': notes,
  };

  PayslipTemplateConfig copyWith({
    String? payslipTitle,
    String? companyName,
    String? tagline,
    String? logoUrl,
    String? authorizedSignatureUrl,
    String? signatoryTitle,
    String? departmentEmail,
    String? primaryColor,
    String? accentColor,
    bool? showAttendanceSummary,
    bool? showAmountInWords,
    bool? showBankDetails,
    String? notes,
  }) => PayslipTemplateConfig(
    payslipTitle: payslipTitle ?? this.payslipTitle,
    companyName: companyName ?? this.companyName,
    tagline: tagline ?? this.tagline,
    logoUrl: logoUrl ?? this.logoUrl,
    authorizedSignatureUrl: authorizedSignatureUrl ?? this.authorizedSignatureUrl,
    signatoryTitle: signatoryTitle ?? this.signatoryTitle,
    departmentEmail: departmentEmail ?? this.departmentEmail,
    primaryColor: primaryColor ?? this.primaryColor,
    accentColor: accentColor ?? this.accentColor,
    showAttendanceSummary: showAttendanceSummary ?? this.showAttendanceSummary,
    showAmountInWords: showAmountInWords ?? this.showAmountInWords,
    showBankDetails: showBankDetails ?? this.showBankDetails,
    notes: notes ?? this.notes,
  );
}

/// GET /hr/settings `data`, as `hydrateHrSettingsFromApi` keeps it.
class HrSettingsData {
  HrSettingsData({
    required this.templates,
    required this.branches,
    required this.holidays,
    required this.activeTemplateId,
    required this.holidayTypes,
    required this.calculationMethods,
    required this.missingPunchRules,
    this.payslipTemplate = PayslipTemplateConfig.defaults,
  });

  final List<ShiftTemplate> templates;
  final List<HrBranch> branches;
  final List<HrHoliday> holidays;
  final String activeTemplateId;
  final List<String> holidayTypes;
  final List<String> calculationMethods;
  final List<String> missingPunchRules;
  final PayslipTemplateConfig payslipTemplate;

  static final empty = HrSettingsData(
    templates: const [],
    branches: const [],
    holidays: const [],
    activeTemplateId: '',
    holidayTypes: defaultHolidayTypes,
    calculationMethods: defaultCalculationMethods,
    missingPunchRules: defaultMissingPunchRules,
    payslipTemplate: PayslipTemplateConfig.defaults,
  );

  /// Hydrates [data] over [previous]: arrays replace, an empty
  /// `activeTemplateId` keeps the old one (`if (data.activeTemplateId)`), and
  /// the option lists fall back to the web defaults.
  factory HrSettingsData.from(Json data, [HrSettingsData? previous]) {
    final prev = previous ?? empty;
    List<String> options(Object? v, List<String> fallback) {
      final list = v is List ? v.map((e) => '$e').toList() : const <String>[];
      return list.isNotEmpty ? list : fallback;
    }

    final active = jsText(data['activeTemplateId']);
    return HrSettingsData(
      templates: data['shiftTemplates'] is List
          ? asJsonList(data['shiftTemplates']).map(ShiftTemplate.new).toList()
          : prev.templates,
      branches: data['branches'] is List ? asJsonList(data['branches']).map(HrBranch.new).toList() : prev.branches,
      holidays: data['holidays'] is List ? asJsonList(data['holidays']).map(HrHoliday.new).toList() : prev.holidays,
      activeTemplateId: active.isNotEmpty ? active : prev.activeTemplateId,
      holidayTypes: options(data['holidayTypes'], prev.holidayTypes),
      calculationMethods: options(data['calculationMethods'], prev.calculationMethods),
      missingPunchRules: options(data['missingPunchRules'], prev.missingPunchRules),
      payslipTemplate: data['payslipTemplate'] is Map
          ? PayslipTemplateConfig.from(data['payslipTemplate'], PayslipTemplateConfig.defaults)
          : prev.payslipTemplate,
    );
  }

  /// The applied template, else the first one.
  ShiftTemplate? get activeTemplate {
    for (final t in templates) {
      if (t.isApplied(activeTemplateId)) return t;
    }
    return templates.isEmpty ? null : templates.first;
  }

  /// `holidays.filter((h) => h.status !== 'Inactive').length`.
  int get commonHolidayCount => holidays.where((h) => h.status != 'Inactive').length;

  /// Active branches, the holiday form's Branch options.
  List<HrBranch> get activeBranches => branches.where((b) => b.isActive).toList();

  HrBranch? branchFor(String value) {
    for (final b in branches) {
      if (b.branchId == value || jsText(b.raw['id']) == value) return b;
    }
    return null;
  }

  ShiftTemplate? templateFor(String id) {
    for (final t in templates) {
      if (jsText(t.raw['id']) == id || t.templateId == id) return t;
    }
    return null;
  }
}

/// `nextPrefixedId` of hrsettingsdata.js: the highest trailing number of
/// `r[field] || r.id`, plus one, as `PREFIX-001`.
String nextPrefixedId(List<Json> list, String field, String prefix) {
  var max = 0;
  for (final r in list) {
    final m = RegExp(r'(\d+)$').firstMatch(jsText(jsOr(r[field], r['id'])));
    final n = m == null ? 0 : int.parse(m[1]!);
    if (n > max) max = n;
  }
  return '$prefix-${'${max + 1}'.padLeft(3, '0')}';
}

// ─── Filters (FilterDataBar + FromToDatePicker) ──────────────────────────────

/// `hrSettingsFilterFields`.
const settingsFilterFields = [('templateName', 'Template / Branch Name'), ('status', 'Status')];

/// One applied "Field IS Value" condition.
class SettingsCondition {
  const SettingsCondition(this.field, this.value);
  final String field;
  final String value;
}

/// `matchesFilterConditions(row, conditions, hrSettingsFilterFields)`.
bool matchesSettingsConditions(Json row, List<SettingsCondition> conditions) {
  for (final c in conditions) {
    final val = c.value.trim().toLowerCase();
    if (c.field.isEmpty || val.isEmpty) continue;
    if (c.field == 'templateName') {
      final hay =
          '${jsText(row['templateName'])} ${jsText(row['branchName'])} '
                  '${jsText(row['shiftName'])} ${jsText(row['holidayName'])} '
                  '${jsText(row['title'])} ${jsText(row['employeeName'])}'
              .toLowerCase();
      if (!hay.contains(c.value.toLowerCase())) return false;
    } else {
      // A select field matches exactly (trimmed, case-insensitive).
      if (jsText(row[c.field]).trim().toLowerCase() != val) return false;
    }
  }
  return true;
}

/// The From–To date filter on a row's date: a row without a date passes
/// (templates / branches) unless [dropUndated] (holidays).
bool inDateRange(DateTime? day, DateTimeRange? range, {bool dropUndated = false}) {
  if (range == null) return true;
  if (day == null) return !dropUndated;
  return !day.isBefore(dayOnly(range.start)) && !day.isAfter(dayOnly(range.end));
}

bool _has(Object? v, String q) => jsText(v).toLowerCase().contains(q);

/// `filteredTemplates`.
List<ShiftTemplate> filterTemplates(
  List<ShiftTemplate> rows, {
  String search = '',
  DateTimeRange? range,
  List<SettingsCondition> conditions = const [],
}) {
  final q = search.trim().toLowerCase();
  return rows.where((t) {
    if (!inDateRange(t.createdOrUpdated, range)) return false;
    if (!matchesSettingsConditions(t.raw, conditions)) return false;
    if (q.isEmpty) return true;
    return _has(t.raw['templateName'], q) ||
        _has(t.raw['shiftName'], q) ||
        _has(t.raw['shiftCode'], q) ||
        _has(t.raw['templateId'], q);
  }).toList();
}

/// `filteredBranches`.
List<HrBranch> filterBranches(
  List<HrBranch> rows, {
  String search = '',
  DateTimeRange? range,
  List<SettingsCondition> conditions = const [],
}) {
  final q = search.trim().toLowerCase();
  return rows.where((b) {
    if (!inDateRange(b.createdOrUpdated, range)) return false;
    if (!matchesSettingsConditions(b.raw, conditions)) return false;
    if (q.isEmpty) return true;
    return _has(b.raw['branchName'], q) ||
        _has(b.raw['district'], q) ||
        _has(b.raw['fullAddress'], q) ||
        _has(b.raw['branchId'], q);
  }).toList();
}

/// `filteredHolidays` (the web applies no advanced conditions here).
List<HrHoliday> filterHolidays(List<HrHoliday> rows, {String search = '', DateTimeRange? range}) {
  final q = search.trim().toLowerCase();
  return rows.where((h) {
    if (!inDateRange(parseDay(jsOr(h.raw['holidayDate'], h.raw['createdAt'])), range, dropUndated: true)) {
      return false;
    }
    if (q.isEmpty) return true;
    return _has(h.raw['holidayName'], q) ||
        _has(h.raw['holidayType'], q) ||
        _has(h.raw['district'], q) ||
        _has(h.raw['branchName'], q) ||
        _has(h.raw['holidayId'], q) ||
        _has(h.raw['description'], q);
  }).toList();
}

// ─── Branch form ─────────────────────────────────────────────────────────────

/// `extractInfoFromGoogleMapsUrl` coordinates: `/@lat,lng`, else
/// `?q= / ll= / query=lat,lng`. Each is null when not found.
({double? lat, double? lng}) extractMapsCoordinates(String url) {
  final t = url.trim();
  if (t.isEmpty) return (lat: null, lng: null);
  double? lat, lng;
  final at = RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(t);
  if (at != null) {
    lat = double.parse(at[1]!);
    lng = double.parse(at[2]!);
  }
  if (lat == null || lat == 0 || lng == null || lng == 0) {
    final q = RegExp(r'[?&](?:q|ll|query)=(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch(t);
    if (q != null) {
      lat = double.parse(q[1]!);
      lng = double.parse(q[2]!);
    }
  }
  return (lat: lat, lng: lng);
}

/// The Google Maps URL rule: empty, or something `new URL()` accepts.
String? validateMapsUrl(String value) {
  final v = value.trim();
  if (v.isEmpty) return null;
  final uri = Uri.tryParse(v);
  return uri != null && uri.hasScheme && uri.scheme.isNotEmpty && (uri.hasAuthority || uri.path.isNotEmpty)
      ? null
      : 'Enter a valid Google Maps URL';
}

String? validateLatitude(String value) {
  final v = value.trim();
  if (v.isEmpty) return 'Enter latitude';
  final n = double.tryParse(v);
  if (n == null || n < -90 || n > 90) {
    return 'Latitude must be between -90 and 90';
  }
  return null;
}

String? validateLongitude(String value) {
  final v = value.trim();
  if (v.isEmpty) return 'Enter longitude';
  final n = double.tryParse(v);
  if (n == null || n < -180 || n > 180) {
    return 'Longitude must be between -180 and 180';
  }
  return null;
}

/// `Branch "<name>" already exists.` when another branch (by `id`) has the
/// same trimmed, case-insensitive name.
String? duplicateBranchMessage(List<HrBranch> branches, String name, {Json? editing}) {
  final lower = name.trim().toLowerCase();
  final editingId = editing?['id'];
  final dup = branches.any((b) => b.branchName.trim().toLowerCase() == lower && b.raw['id'] != editingId);
  return dup ? 'Branch "$name" already exists.' : null;
}

/// InputNumber min 50 / max 5000 for the allowed radius.
num clampRadius(num v) => v.clamp(50, 5000);

/// The body `handleSaveBranch` sends.
Json branchPayload({
  required String branchId,
  required String branchName,
  required String? district,
  required String status,
  required String fullAddress,
  required String locationUrl,
  required String latitude,
  required String longitude,
  required String allowedRadiusMeters,
}) {
  final radius = num.tryParse(allowedRadiusMeters.trim());
  return {
    'branchId': branchId,
    'branchName': branchName.trim(),
    'district': ?district,
    'status': status,
    'fullAddress': fullAddress.trim(),
    'locationUrl': locationUrl.trim(),
    'latitude': num.tryParse(latitude.trim()),
    'longitude': num.tryParse(longitude.trim()),
    'allowedRadiusMeters': radius == null ? 250 : clampRadius(radius),
  };
}

// ─── Holiday form ────────────────────────────────────────────────────────────

/// Every `YYYY-MM-DD` already covered by another holiday of [branchId]
/// (`usedHolidayDatesForBranch`, at most 366 days per holiday).
Set<String> usedHolidayDates(List<HrHoliday> holidays, String? branchId, {String? editingKey}) {
  final set = <String>{};
  if (branchId == null || branchId.isEmpty) return set;
  for (final h in holidays) {
    if (editingKey != null && editingKey.isNotEmpty && h.key == editingKey) {
      continue;
    }
    if (h.branchId != branchId || h.holidayDate.isEmpty) continue;
    var cursor = parseDay(h.holidayDate);
    final end = parseDay(h.endOrStart);
    if (cursor == null || end == null) continue;
    var guard = 0;
    while (!cursor!.isAfter(end) && guard < 366) {
      set.add(ymd(cursor));
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
      guard++;
    }
  }
  return set;
}

/// True when [start]..[end] (`YYYY-MM-DD`) overlaps another holiday of
/// [branchId] — string comparison, as the web and the backend do.
bool holidayOverlaps(List<HrHoliday> holidays, String branchId, String start, String end, {String? editingKey}) {
  for (final h in holidays) {
    if (editingKey != null && editingKey.isNotEmpty && h.key == editingKey) {
      continue;
    }
    if (h.branchId != branchId || h.holidayDate.isEmpty) continue;
    if (start.compareTo(h.endOrStart) <= 0 && end.compareTo(h.holidayDate) >= 0) {
      return true;
    }
  }
  return false;
}

/// Inclusive day count, at least one.
int holidayDays(DateTime start, DateTime end) {
  final d = dayOnly(end).difference(dayOnly(start)).inDays + 1;
  return d < 1 ? 1 : d;
}

/// `handleSaveHoliday` checks before the request; null when it may be sent.
String? holidaySaveError({
  required DateTime? start,
  required DateTime? end,
  required DateTime today,
  required List<HrHoliday> holidays,
  required String branchId,
  required String branchLabel,
  String? editingKey,
}) {
  final s = start == null ? null : dayOnly(start);
  final e = end == null ? s : dayOnly(end);
  if (s == null || e == null) return 'Please select holiday date(s).';
  final t = dayOnly(today);
  if (s.isBefore(t) || e.isBefore(t)) {
    return 'Past dates are not allowed for holidays.';
  }
  if (holidayOverlaps(holidays, branchId, ymd(s), ymd(e), editingKey: editingKey)) {
    return 'Selected date(s) overlap with an existing holiday for $branchLabel.';
  }
  return null;
}

/// The body `handleSaveHoliday` sends.
Json holidayPayload({
  required String holidayId,
  required String holidayName,
  required DateTime start,
  required DateTime end,
  required String? holidayType,
  required String branchValue,
  required HrBranch? branch,
  required String description,
  required String? status,
  required List<String> holidayTypes,
}) {
  final type = holidayType != null && holidayType.isNotEmpty
      ? holidayType
      : (holidayTypes.isNotEmpty ? holidayTypes.first : 'National Holiday');
  final branchId = branch == null
      ? branchValue
      : (branch.branchId.isNotEmpty ? branch.branchId : jsText(jsOr(branch.raw['id'], branchValue)));
  return {
    'holidayId': holidayId,
    'holidayName': holidayName.trim(),
    'holidayDate': ymd(start),
    'holidayEndDate': ymd(end),
    'totalDays': holidayDays(start, end),
    'holidayType': type,
    'branchId': branchId,
    'branchName': branch?.branchName ?? '',
    'district': branch == null ? '' : (branch.district.isNotEmpty ? branch.district : branch.branchName),
    'description': description.trim(),
    'status': status != null && status.isNotEmpty ? status : 'Active',
  };
}

// ─── Shift template form ─────────────────────────────────────────────────────

/// `computeShiftHours`: an overnight shift wraps past midnight; 9 / 4.5 when
/// a time is missing.
({double standard, double halfDay}) computeShiftHours(TimeOfDay? start, TimeOfDay? end) {
  if (start == null || end == null) return (standard: 9, halfDay: 4.5);
  final s = start.hour * 60 + start.minute;
  final e = end.hour * 60 + end.minute;
  final diff = e > s ? e - s : e + 1440 - s;
  final standard = roundTo(diff / 60, 2);
  return (standard: standard, halfDay: roundTo(standard / 2, 2));
}

/// `HH:mm`.
String hhmm(TimeOfDay t) => '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';

/// `dayjs(v, 'HH:mm')`; null when it does not parse.
TimeOfDay? parseHhmm(Object? v) {
  final m = RegExp(r'^\s*(\d{1,2}):(\d{2})').firstMatch(jsText(v));
  if (m == null) return null;
  final h = int.parse(m[1]!), min = int.parse(m[2]!);
  if (h > 23 || min > 59) return null;
  return TimeOfDay(hour: h, minute: min);
}

/// The new-template defaults of AddShiftTemplate.jsx.
Json newShiftTemplateDefaults(String templateId) => {
  'templateId': templateId,
  'shiftName': '',
  'shiftCode': '',
  'startTime': '09:00',
  'endTime': '18:00',
  'graceTimeMinutes': 15,
  'breakDurationMinutes': 45,
  'standardWorkingHours': 9,
  'halfDayThresholdHours': 4.5,
  'weekOffDays': ['Sunday'],
  'status': 'Active',
  'allowGeolocation': true,
  'allowSelfie': false,
  'calculationMethod': 'Fixed',
  'missingPunchRule': 'Flag for Regularisation',
  'leavePolicies': [
    {'leaveType': 'Casual Leave (CL)', 'leaveCode': 'CL', 'annualQuota': 12, 'paidLeave': true},
    {'leaveType': 'Sick Leave (SL)', 'leaveCode': 'SL', 'annualQuota': 10, 'paidLeave': true},
    {'leaveType': 'Earned Leave (EL)', 'leaveCode': 'EL', 'annualQuota': 15, 'paidLeave': true},
  ],
  'permissionPolicy': {
    'maxHoursPerPermission': 2,
    'maxHoursPerMonth': 6,
    'maxRequestsPerMonth': 3,
    'unapprovedDeductionRule': 'Hourly Salary Deduction',
  },
  'deductionRules': {
    'dailySalaryMethod': 'Monthly / Working Days',
    'lateArrivalDeductionMode': 'Slab / Fixed Fine',
    'freeLateArrivalsPerMonth': 2,
  },
  'fineSlabs': [
    {
      'ruleName': 'Late Arrival (16–30 mins)',
      'lateFromMinutes': 16,
      'lateToMinutes': 30,
      'fineType': 'Fixed Amount',
      'fineAmount': 100,
    },
    {
      'ruleName': 'Late Arrival (31–60 mins)',
      'lateFromMinutes': 31,
      'lateToMinutes': 60,
      'fineType': 'Fixed Amount',
      'fineAmount': 250,
    },
  ],
};

/// "Add Leave Type".
Json newLeavePolicy() => {'leaveType': '', 'leaveCode': '', 'annualQuota': 10, 'paidLeave': true};

/// "Add Fine Slab".
Json newFineSlab() => {
  'ruleName': '',
  'lateFromMinutes': 16,
  'lateToMinutes': 30,
  'fineType': 'Fixed Amount',
  'fineAmount': 100,
};

/// The slab after a Type change: Half-Day → amount 0; Percentage caps at 100.
Json slabWithType(Json slab, String type) {
  final next = {...slab, 'fineType': type};
  final amount = jsNum(slab['fineAmount']);
  if (type == 'Half-Day Deduction') {
    next['fineAmount'] = 0;
  } else if (type == 'Percentage of Daily Salary' && amount > 100) {
    next['fineAmount'] = 100;
  }
  return next;
}

/// `fineSlabs.map(...)` of handleSave: type defaults to Fixed Amount, amount
/// is ≥ 0, 0 for Half-Day and ≤ 100 for a percentage.
Json normalizeFineSlab(Json slab) {
  final type = jsTruthy(slab['fineType']) ? '${slab['fineType']}' : 'Fixed Amount';
  final raw = jsNum(jsOr(slab['fineAmount'], 0));
  num amount = raw.isNaN || raw < 0 ? 0 : raw;
  if (type == 'Half-Day Deduction') {
    amount = 0;
  } else if (type == 'Percentage of Daily Salary') {
    amount = amount > 100 ? 100 : amount;
  }
  if (amount % 1 == 0) amount = amount.toInt();
  return {...slab, 'fineType': type, 'fineAmount': amount};
}

/// `leavePolicies.map(...)` of handleSave: upper-cased code and the monthly
/// accrual (`annualQuota / 12`, two decimals).
Json normalizeLeavePolicy(Json lp) {
  final quota = jsNum(jsOr(lp['annualQuota'], 0));
  final accrual = quota.isNaN ? double.nan : roundTo(quota / 12, 2);
  return {
    ...lp,
    'leaveCode': jsText(lp['leaveCode']).toUpperCase().trim(),
    'monthlyAccrual': accrual % 1 == 0 ? accrual.toInt() : accrual,
  };
}

/// The body `handleSave` sends. [values] are the form's registered fields
/// (templateId, shiftName, shiftCode, times, grace, break, calculation
/// method, missing punch rule, week offs, status, leavePolicies, the four
/// permissionPolicy and three deductionRules fields, fineSlabs).
Json shiftTemplatePayload(
  Json values, {
  required TimeOfDay? start,
  required TimeOfDay? end,
  Json? existing,
  bool applyImmediately = false,
}) {
  final hours = computeShiftHours(start, end);
  final name = jsText(jsOr(values['shiftName'], existing?['templateName'])).trim();
  final existingId = existing?['id'];
  return {
    ...values,
    'id': jsTruthy(existingId) ? existingId : values['templateId'],
    'templateName': name,
    'shiftCode': jsText(values['shiftCode']).toUpperCase().trim(),
    'startTime': start == null ? '09:00' : hhmm(start),
    'endTime': end == null ? '18:00' : hhmm(end),
    'standardWorkingHours': _plain(hours.standard),
    'halfDayThresholdHours': _plain(hours.halfDay),
    'leavePolicies': [for (final lp in asJsonList(values['leavePolicies'])) normalizeLeavePolicy(lp)],
    'fineSlabs': [for (final s in asJsonList(values['fineSlabs'])) normalizeFineSlab(s)],
    'applyImmediately': applyImmediately,
  };
}

num _plain(double v) => v % 1 == 0 ? v.toInt() : v;

/// InputNumber `min` / `max`: a typed value outside the range snaps to it.
num clampInput(num v, {num? min, num? max}) {
  var out = v;
  if (min != null && out < min) out = min;
  if (max != null && out > max) out = max;
  return out;
}

// ─── Event Templates (hrCalendarApi / HrSettings.jsx) ────────────────────────

const hrEventTypes = ['Company Event', 'Meeting', 'Training', 'Celebration', 'Other'];

class HrEvent {
  const HrEvent(this.raw);
  final Json raw;

  String get key => jsText(jsOr(raw['_id'], raw['eventId']));
  String get eventId => jsText(raw['eventId']);
  String get title => jsText(raw['title']);
  String get eventType => jsTruthy(raw['eventType']) ? '${raw['eventType']}' : 'Company Event';
  String get eventDate => jsText(raw['eventDate']);
  String get eventEndDate => jsText(raw['eventEndDate']);
  String get branchId => jsText(raw['branchId']);
  String get branchName => jsTruthy(raw['branchName']) ? '${raw['branchName']}' : 'All Branches';
  String get status => jsTruthy(raw['status']) ? '${raw['status']}' : 'Active';
  String get description => jsText(raw['description']);

  String get dateRangeText {
    if (eventDate.isEmpty) return '—';
    if (eventEndDate.isNotEmpty && eventEndDate != eventDate) {
      return '$eventDate → $eventEndDate';
    }
    return eventDate;
  }

  DateTime? get startDay => parseDay(raw['eventDate']);
  DateTime? get endDay => parseDay(raw['eventEndDate']) ?? startDay;
}

List<HrEvent> filterEvents(
  List<HrEvent> rows, {
  String search = '',
  DateTimeRange? range,
  List<SettingsCondition> conditions = const [],
}) {
  final q = search.trim().toLowerCase();
  return rows.where((ev) {
    if (range != null) {
      final d = ev.startDay ?? parseDay(ev.raw['createdAt']);
      if (d != null && !inDateRange(d, range)) return false;
    }
    if (!matchesSettingsConditions(ev.raw, conditions)) return false;
    if (q.isEmpty) return true;
    return ev.eventId.toLowerCase().contains(q) ||
        ev.title.toLowerCase().contains(q) ||
        ev.eventType.toLowerCase().contains(q) ||
        ev.branchName.toLowerCase().contains(q);
  }).toList();
}

Json eventPayload({
  required String title,
  required String eventType,
  required DateTime? start,
  required DateTime? end,
  String branchId = '',
  HrBranch? branch,
  required String status,
  String description = '',
}) {
  final s = start ?? DateTime.now();
  final e = end ?? s;
  return {
    'title': title.trim(),
    'eventType': eventType.isEmpty ? 'Company Event' : eventType,
    'eventDate': ymd(s),
    'eventEndDate': ymd(e),
    'branchId': branchId,
    'branchName': branch != null && branch.branchName.isNotEmpty ? branch.branchName : 'All Branches',
    'status': status.isEmpty ? 'Active' : status,
    'description': description.trim(),
  };
}

// ─── Incentive Templates & Settings (salaryApi / hrConstants.js) ──────────────

class IncentiveSettingItem {
  const IncentiveSettingItem({
    required this.key,
    required this.type,
    required this.percentage,
    required this.enabled,
  });

  final String key;
  final String type;
  final num percentage;
  final bool enabled;

  factory IncentiveSettingItem.from(Json raw) => IncentiveSettingItem(
    key: jsText(raw['key']),
    type: jsText(raw['type']),
    percentage: jsOr(raw['percentage'], 0) is num ? jsOr(raw['percentage'], 0) as num : jsNum(raw['percentage']),
    enabled: raw['enabled'] != false,
  );

  IncentiveSettingItem copyWith({num? percentage, bool? enabled}) => IncentiveSettingItem(
    key: key,
    type: type,
    percentage: percentage ?? this.percentage,
    enabled: enabled ?? this.enabled,
  );

  Json toJson() => {
    'key': key,
    'type': type,
    'percentage': percentage % 1 == 0 ? percentage.toInt() : percentage,
    'enabled': enabled,
  };
}

const defaultIncentiveSettings = <IncentiveSettingItem>[
  IncentiveSettingItem(key: 'converted', type: 'Converted', percentage: 5, enabled: true),
  IncentiveSettingItem(key: 'followupdone', type: 'Followup Done', percentage: 3, enabled: true),
  IncentiveSettingItem(key: 'dispatched', type: 'Dispatched', percentage: 4, enabled: true),
  IncentiveSettingItem(key: 'payment_received', type: 'Payment Received', percentage: 5, enabled: true),
];

List<IncentiveSettingItem> normalizeIncentiveSettings(Object? apiResponse) {
  List<dynamic>? rawList;
  if (apiResponse is Map) {
    final data = apiResponse['data'];
    if (data is Map && data['settings'] is List) {
      rawList = data['settings'] as List;
    } else if (apiResponse['settings'] is List) {
      rawList = apiResponse['settings'] as List;
    }
  } else if (apiResponse is List) {
    rawList = apiResponse;
  }
  if (rawList == null || rawList.isEmpty) return defaultIncentiveSettings;
  final out = <IncentiveSettingItem>[];
  for (final item in rawList) {
    if (item is Map) out.add(IncentiveSettingItem.from(asJson(item)));
  }
  return out.isEmpty ? defaultIncentiveSettings : out;
}

class IncentiveTypeFieldSchema {
  const IncentiveTypeFieldSchema({
    required this.key,
    required this.type,
    required this.categoryLabel,
    required this.targetLabel,
    required this.achievedLabel,
    required this.rateLabel,
    required this.profitLabel,
    required this.defaultUnit,
  });

  final String key;
  final String type;
  final String categoryLabel;
  final String targetLabel;
  final String achievedLabel;
  final String rateLabel;
  final String profitLabel;
  final String defaultUnit;
}

IncentiveTypeFieldSchema incentiveTypeFieldSchema(String incentiveType) {
  final n = incentiveType.trim().toLowerCase();
  if (n == 'converted') {
    return const IncentiveTypeFieldSchema(
      key: 'converted',
      type: 'Converted',
      categoryLabel: 'Lead / Metric',
      targetLabel: 'Target Convert Lead',
      achievedLabel: 'Achieved Convert Lead',
      rateLabel: 'Rate / Lead (₹)',
      profitLabel: 'Profit / Lead',
      defaultUnit: 'Leads',
    );
  }
  if (n == 'followup done' || n == 'followupdone') {
    return const IncentiveTypeFieldSchema(
      key: 'followupdone',
      type: 'Followup Done',
      categoryLabel: 'Followup / Metric',
      targetLabel: 'Target Followup',
      achievedLabel: 'Achieved Followup',
      rateLabel: 'Rate / Followup (₹)',
      profitLabel: 'Profit / Followup',
      defaultUnit: 'Followups',
    );
  }
  if (n == 'dispatched') {
    return const IncentiveTypeFieldSchema(
      key: 'dispatched',
      type: 'Dispatched',
      categoryLabel: 'Metric',
      targetLabel: 'Target Dispatched',
      achievedLabel: 'Achieved Dispatched',
      rateLabel: 'Unit Rate (₹)',
      profitLabel: 'Profit / Unit',
      defaultUnit: 'Units',
    );
  }
  return const IncentiveTypeFieldSchema(
    key: 'payment_received',
    type: 'Payment Received',
    categoryLabel: 'Metric',
    targetLabel: 'Target Units',
    achievedLabel: 'Achieved Units',
    rateLabel: 'Unit Rate (₹)',
    profitLabel: 'Profit / Unit',
    defaultUnit: 'Units',
  );
}

const defaultIncentiveCategories = <Json>[
  {'key': 'blue_metal', 'category': 'Blue Metal', 'unit': 'Units', 'unitRate': 4000, 'profitPerUnit': 300, 'incentivePercent': 5},
  {'key': 'cement', 'category': 'Cement', 'unit': 'Bags', 'unitRate': 300, 'profitPerUnit': 5, 'incentivePercent': 5},
  {'key': 'bricks_blocks', 'category': 'Bricks & Blocks', 'unit': "No's", 'unitRate': 8, 'profitPerUnit': 0.3, 'incentivePercent': 5},
  {'key': 'steel', 'category': 'Steel', 'unit': 'Tonne', 'unitRate': 70000, 'profitPerUnit': 500, 'incentivePercent': 5},
  {'key': 'rmc', 'category': 'RMC', 'unit': 'm3', 'unitRate': 5000, 'profitPerUnit': 100, 'incentivePercent': 5},
];

double _finite(Object? v) {
  if (v == null || '$v'.trim().isEmpty) return 0;
  final n = num.tryParse('$v'.trim());
  return n == null || !n.isFinite ? 0 : n.toDouble();
}

/// `calculateCategoryRow` of salaryCalculations.js.
Json calculateCategoryRow(Json row) {
  num? parseOpt(Object? v) {
    if (v == null || '$v'.trim().isEmpty) return null;
    final n = _finite(v);
    final c = n < 0 ? 0.0 : n;
    return c % 1 == 0 ? c.toInt() : c;
  }

  final rawTarget = parseOpt(row['targetUnits']);
  final rawAchievedSource = row.containsKey('achievedUnits') ? row['achievedUnits'] : row['units'];
  final rawAchieved = parseOpt(rawAchievedSource);
  final rawSettled = parseOpt(row['settledUnits']) ?? rawAchieved;
  final rawUnitRate = parseOpt(row['unitRate']);
  final rawProfitPerUnit = parseOpt(row['profitPerUnit']);
  final rawPct = parseOpt(row['incentivePercent']);

  final targetUnits = (rawTarget ?? 0).toDouble();
  final achievedUnits = (rawAchieved ?? 0).toDouble();
  final settledUnits = (rawSettled ?? 0).toDouble();
  final unitRate = (rawUnitRate ?? 0).toDouble();
  final profitPerUnit = (rawProfitPerUnit ?? 0).toDouble();
  final incentivePercent = (rawPct ?? 0).toDouble();

  final targetApproxValue = roundTo(targetUnits * unitRate, 2);
  final approxValue = roundTo(achievedUnits * unitRate, 2);
  final targetProfit = roundTo(targetUnits * profitPerUnit, 2);
  final targetBase = profitPerUnit > 0 ? targetProfit : targetApproxValue;
  final targetIncentive = roundTo((targetBase * incentivePercent) / 100, 2);
  final totalProfit = roundTo(achievedUnits * profitPerUnit, 2);
  final achievedBase = profitPerUnit > 0 ? totalProfit : approxValue;
  final isQualified = targetUnits > 0 && achievedUnits >= targetUnits && settledUnits >= targetUnits;
  final inValue = isQualified ? roundTo((achievedBase * incentivePercent) / 100, 2) : 0.0;

  return {
    ...row,
    'targetUnits': rawTarget,
    'achievedUnits': rawAchieved,
    'settledUnits': rawSettled,
    'isQualified': isQualified,
    'unitRate': rawUnitRate,
    'profitPerUnit': rawProfitPerUnit,
    'incentivePercent': rawPct,
    'targetApproxValue': targetApproxValue,
    'approxValue': approxValue,
    'targetProfit': targetProfit,
    'targetIncentive': targetIncentive,
    'totalProfit': totalProfit,
    'inValue': inValue,
  };
}

/// `calculateIncentiveTotals` of salaryCalculations.js.
Json calculateIncentiveTotals(List<Json> categoryItems, {bool attendanceBonusEligible = false, num attendanceBonusAmount = 0, bool involvementAwardEligible = false}) {
  final rows = categoryItems.map(calculateCategoryRow).toList();
  double sumOf(String key) => rows.fold<double>(0, (s, r) => s + _finite(r[key]));

  final totalTargetQuantity = sumOf('targetUnits');
  final totalAchievedQuantity = sumOf('achievedUnits');
  final totalTargetValue = roundTo(sumOf('targetApproxValue'), 2);
  final totalAchievedValue = roundTo(sumOf('approxValue'), 2);
  final totalTargetProfit = roundTo(sumOf('targetProfit'), 2);
  final targetIncentiveAmount = roundTo(sumOf('targetIncentive'), 2);
  final totalProfit = roundTo(sumOf('totalProfit'), 2);
  final productIncentiveAmount = roundTo(sumOf('inValue'), 2);

  final attBonus = attendanceBonusEligible ? (attendanceBonusAmount < 0 ? 0.0 : attendanceBonusAmount.toDouble()) : 0.0;
  final invBonus = involvementAwardEligible ? 1000.0 : 0.0;
  final bonusAmount = roundTo(attBonus + invBonus, 2);
  final incentiveAmount = roundTo(productIncentiveAmount + bonusAmount, 2);

  return {
    'categoryItems': rows,
    'totalTargetQuantity': totalTargetQuantity % 1 == 0 ? totalTargetQuantity.toInt() : totalTargetQuantity,
    'totalAchievedQuantity': totalAchievedQuantity % 1 == 0 ? totalAchievedQuantity.toInt() : totalAchievedQuantity,
    'totalTargetValue': totalTargetValue,
    'totalAchievedValue': totalAchievedValue,
    'totalTargetProfit': totalTargetProfit,
    'targetIncentiveAmount': targetIncentiveAmount,
    'totalProfit': totalProfit,
    'productIncentiveAmount': productIncentiveAmount,
    'attendanceBonusAmount': attBonus,
    'involvementAwardAmount': invBonus,
    'bonusAmount': bonusAmount,
    'incentiveAmount': incentiveAmount,
  };
}

class HrIncentive {
  const HrIncentive(this.raw);
  final Json raw;

  String get key => jsText(jsOr(raw['_id'], jsOr(raw['id'], raw['incentiveId'])));
  String get routeKey => jsText(jsOr(raw['id'], jsOr(raw['_id'], raw['incentiveId'])));
  String get incentiveId => jsText(raw['incentiveId']);
  String get templateName => jsText(raw['templateName']);
  String get employeeName => jsText(raw['employeeName']);
  String get employeeId => jsText(raw['employeeId']);

  String get displayTitle {
    if (templateName.isNotEmpty) return templateName;
    if (employeeName.isNotEmpty) return employeeName;
    return 'Common Template';
  }

  List<String> get assignedEmployees => [
    for (final e in (raw['assignedEmployees'] is List ? raw['assignedEmployees'] as List : const [])) '$e',
  ];

  String get subtitle {
    if (assignedEmployees.isNotEmpty) {
      return 'Applied to ${assignedEmployees.length} employee(s)';
    }
    if (employeeId.isNotEmpty) {
      final extra = jsTruthy(raw['designation']) ? '${raw['designation']}' : jsText(raw['role']);
      return extra.isNotEmpty ? '$employeeId · $extra' : employeeId;
    }
    return 'Common Incentive Template';
  }

  String get incentiveMonth => jsTruthy(raw['incentiveMonth']) ? '${raw['incentiveMonth']}' : '—';

  List<String> get incentiveTypes {
    if (raw['incentiveTypes'] is List && (raw['incentiveTypes'] as List).isNotEmpty) {
      return [for (final t in raw['incentiveTypes'] as List) '$t'.trim()].where((e) => e.isNotEmpty).toList();
    }
    return jsText(raw['incentiveType']).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }

  List<Json> get _allBreakdownRows {
    final out = <Json>[];
    final byType = raw['rowsByType'];
    if (byType is Map) {
      for (final v in byType.values) {
        if (v is List) out.addAll(asJsonList(v));
      }
    }
    if (raw['categoryItems'] is List) out.addAll(asJsonList(raw['categoryItems']));
    if (raw['productBreakdown'] is List) out.addAll(asJsonList(raw['productBreakdown']));
    return out;
  }

  num get targetQty {
    if (raw['totalTargetQuantity'] != null) {
      final v = _finite(raw['totalTargetQuantity']);
      return v % 1 == 0 ? v.toInt() : v;
    }
    final v = _allBreakdownRows.fold<double>(
      0,
      (s, r) => s + _finite(jsOr(r['targetUnits'], jsOr(r['targetCount'], r['target']))),
    );
    return v % 1 == 0 ? v.toInt() : v;
  }

  double get targetValue {
    final stored = _finite(raw['totalTargetValue']);
    if (stored > 0) return stored;
    return _allBreakdownRows.fold<double>(0, (s, r) {
      final q = _finite(jsOr(r['targetUnits'], jsOr(r['targetCount'], r['target'])));
      final rate = _finite(jsOr(r['unitRate'], jsOr(r['ratePerLead'], r['rate'])));
      return s + q * rate;
    });
  }

  double get incentiveAmount => _finite(raw['incentiveAmount']);
  String get verificationStatus => jsTruthy(raw['verificationStatus']) ? '${raw['verificationStatus']}' : 'Pending';
}

List<HrIncentive> filterIncentives(
  List<HrIncentive> rows, {
  String search = '',
  DateTimeRange? range,
  List<SettingsCondition> conditions = const [],
}) {
  final q = search.trim().toLowerCase();
  return rows.where((item) {
    if (range != null) {
      final d = parseDay(jsOr(item.raw['createdAt'], item.raw['updatedAt']));
      if (d != null && !inDateRange(d, range)) return false;
    }
    if (!matchesSettingsConditions(item.raw, conditions)) return false;
    if (q.isEmpty) return true;
    return item.incentiveId.toLowerCase().contains(q) ||
        item.templateName.toLowerCase().contains(q) ||
        item.employeeName.toLowerCase().contains(q) ||
        item.employeeId.toLowerCase().contains(q) ||
        jsText(item.raw['incentiveType']).toLowerCase().contains(q) ||
        item.incentiveTypes.any((t) => t.toLowerCase().contains(q));
  }).toList();
}
