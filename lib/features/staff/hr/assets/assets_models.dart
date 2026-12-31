import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../core/utils/json.dart';
import '../hr_models.dart';

// Asset Management (web: pages/panel/hrmanagement/Assets.jsx, data/assetdata.js)
// — the option lists, row wrappers and the page's useMemo logic, kept free of
// widgets so they can be tested.

// ─── Option lists (data/assetdata.js) ─────────────────────────────────────────

const assetCategories = [
  'Laptop',
  'Desktop',
  'Mobile Phone',
  'SIM Card',
  'Tablet',
  'Monitor',
  'Keyboard',
  'Mouse',
  'Headset',
  'ID Card',
  'Access Card',
  'Company Vehicle',
];

const assetStatuses = ['Available', 'Allocated', 'Return Pending', 'Under Maintenance', 'Retired', 'Lost'];

const assetConditions = ['New', 'Good', 'Fair', 'Damaged', 'Not Working'];

const returnConditions = ['Good', 'Fair', 'Damaged', 'Not Working', 'Missing'];

const damageTypes = [
  'Physical Damage',
  'Screen Broken',
  'Hardware Failure',
  'Water Damage',
  'Lost Asset',
  'Missing Accessories',
  'Other',
];

const employeeResponsibilities = [
  'Employee Responsible',
  'Company Responsible',
  'Shared Responsibility',
  'Under Investigation',
];

const recoveryMethods = ['Salary Deduction', 'Direct Payment', 'Installment Deduction', 'Waived'];

/// The verify modal's "Verification Action" select: (value, label).
const verificationActions = [('Verified', 'Verified (Accept Return)'), ('Rejected', 'Rejected')];

// ─── Tag colours (antd Tag presets the page uses) ────────────────────────────

const tagSuccess = Color(0xFF16A34A);
const tagProcessing = Color(0xFF2563EB);
const tagWarning = Color(0xFFD97706);
const tagOrange = Color(0xFFEA580C);
const tagError = Color(0xFFDC2626);
const tagDefault = Color(0xFF64748B);
const tagBlue = Color(0xFF2563EB);
const tagPurple = Color(0xFF7C3AED);

/// `ASSET_STATUS_COLOR`.
Color assetStatusColor(String s) => switch (s) {
  'Available' => tagSuccess,
  'Allocated' => tagProcessing,
  'Return Pending' => tagWarning,
  'Under Maintenance' => tagOrange,
  'Lost' => tagError,
  _ => tagDefault,
};

/// `VERIFICATION_COLOR`.
Color verificationColor(String s) => switch (s) {
  'Pending Verification' => tagWarning,
  'Verified' => tagSuccess,
  'Rejected' => tagError,
  _ => tagDefault,
};

/// `APPROVAL_COLOR`.
Color approvalColor(String s) => switch (s) {
  'Pending' => tagWarning,
  'Approved' => tagSuccess,
  'Rejected' => tagError,
  _ => tagDefault,
};

/// `RECOVERY_STATUS_COLOR`.
Color recoveryStatusColor(String s) => switch (s) {
  'Pending' => tagWarning,
  'Partially Recovered' => tagProcessing,
  'Fully Recovered' => tagSuccess,
  'Disputed' => tagError,
  _ => tagDefault,
};

/// Request status column: Approved / Issued green, Rejected red, else orange.
Color requestStatusColor(String s) => s == 'Approved' || s == 'Issued'
    ? tagSuccess
    : s == 'Rejected'
    ? tagError
    : tagOrange;

/// Allocation status column: Active processing, Returned success, else warning.
Color allocationStatusColor(String s) => s == 'Active'
    ? tagProcessing
    : s == 'Returned'
    ? tagSuccess
    : tagWarning;

/// Return condition column: Good / Fair green, anything else red.
Color returnConditionColor(String s) => s == 'Good' || s == 'Fair' ? tagSuccess : tagError;

// ─── Small JS helpers ─────────────────────────────────────────────────────────

String _s(Json raw, String key) => str(raw, [key]);

/// `String(v ?? '')` of a raw field, for search haystacks and exports.
String rawText(Json raw, String key) {
  final v = raw[key];
  if (v == null) return '';
  if (v is num) return v % 1 == 0 ? v.toInt().toString() : v.toString();
  return '$v';
}

num _n(Json raw, String key) => numOr(raw, [key]);

/// The day of a `YYYY-MM-DD` / ISO value, or null (dayjs invalid).
DateTime? dayOf(String v) {
  final d = DateTime.tryParse(v.trim());
  if (d == null) return null;
  final l = d.isUtc ? d.toLocal() : d;
  return DateTime(l.year, l.month, l.day);
}

/// `d.isBefore(from, 'day') || d.isAfter(to, 'day')` is false.
bool dayInRange(String value, DateTimeRange range) {
  final d = dayOf(value);
  if (d == null) return true; // dayjs(invalid).isBefore/isAfter are both false
  final from = DateTime(range.start.year, range.start.month, range.start.day);
  final to = DateTime(range.end.year, range.end.month, range.end.day);
  return !d.isBefore(from) && !d.isAfter(to);
}

/// `AST-` / `RET-` / `DMG-` / `FIN-` + max(digits) + 1, padded to 3.
String nextPrefixedCode(Iterable<String> codes, String prefix) {
  var max = 0;
  for (final c in codes) {
    final digits = c.replaceAll(RegExp(r'\D+'), '');
    final n = int.tryParse(digits) ?? 0;
    if (n > max) max = n;
  }
  return '$prefix-${'${max + 1}'.padLeft(3, '0')}';
}

// ─── Rows ─────────────────────────────────────────────────────────────────────

String _idOf(Json raw) => str(raw, const ['_id', 'id']);

/// A row of GET /hr/assets (models/hrAsset.model.js).
class HrAsset {
  HrAsset(this.raw);
  final Json raw;

  String get id => _idOf(raw);
  String get assetId => _s(raw, 'assetId');
  String get assetName => _s(raw, 'assetName');
  String get assetCategory => _s(raw, 'assetCategory');
  String get brand => _s(raw, 'brand');
  String get model => _s(raw, 'model');
  String get serialNumber => _s(raw, 'serialNumber');
  String get purchaseDate => _s(raw, 'purchaseDate');
  num get purchaseCost => _n(raw, 'purchaseCost');
  String get warrantyExpiryDate => _s(raw, 'warrantyExpiryDate');
  String get assetCondition => _s(raw, 'assetCondition');
  String get assetStatus => _s(raw, 'assetStatus');
  String get assetImage => _s(raw, 'assetImage');
  String get description => _s(raw, 'description');

  int get stockCount => (numOrNull(raw, const ['stockCount']) ?? 1).toInt();
  int get allocatedCount =>
      numOrNull(raw, const ['allocatedCount'])?.toInt() ??
      ((assetStatus == 'Allocated' || assetStatus == 'Return Pending') ? 1 : 0);
  int get availableCount =>
      numOrNull(raw, const ['availableCount'])?.toInt() ??
      (stockCount - allocatedCount).clamp(0, stockCount < 0 ? 0 : stockCount);
  bool get isAllocatable =>
      availableCount > 0 && !const ['Under Maintenance', 'Retired', 'Lost'].contains(assetStatus);

  /// The "Damage Status" filter: Damaged / Not Working condition or Lost.
  bool get isDamaged => assetCondition == 'Damaged' || assetCondition == 'Not Working' || assetStatus == 'Lost';
}

/// A row of GET /hr/assets/requests (models/assetRequest.model.js).
class AssetRequestRow {
  AssetRequestRow(this.raw);
  final Json raw;

  String get id => _idOf(raw);

  /// `r.assetRequestId || r.requestId || ''`.
  String get requestCode => str(raw, const ['assetRequestId', 'requestId']);
  String get employeeId => _s(raw, 'employeeId');
  String get employeeName => _s(raw, 'employeeName');

  /// `r.designation || r.role || 'Staff'`.
  String get roleLabel => str(raw, const ['designation', 'role'], 'Staff');
  String get assetName => _s(raw, 'assetName');
  String get reason => _s(raw, 'reason');

  /// `r.requestDate || r.createdAt`.
  String get requestDate => str(raw, const ['requestDate', 'createdAt']);
  String get status => _s(raw, 'status');
  String get reviewedBy => _s(raw, 'reviewedBy');
}

/// A row of GET /hr/assets/allocations (models/assetAllocation.model.js).
class AssetAllocationRow {
  AssetAllocationRow(this.raw);
  final Json raw;

  String get id => _idOf(raw);
  String get allocationId => _s(raw, 'allocationId');
  String get assetId => _s(raw, 'assetId');
  String get assetName => _s(raw, 'assetName');
  String get serialNumber => _s(raw, 'serialNumber');
  String get employeeId => _s(raw, 'employeeId');
  String get employeeName => _s(raw, 'employeeName');
  String get allocationDate => _s(raw, 'allocationDate');
  String get returnDate => _s(raw, 'returnDate');
  String get returnCondition => _s(raw, 'returnCondition');
  String get conditionAtAllocation => _s(raw, 'conditionAtAllocation');
  String get status => _s(raw, 'status');
}

/// A row of GET /hr/assets/returns (models/assetReturn.model.js).
class AssetReturnRow {
  AssetReturnRow(this.raw);
  final Json raw;

  String get id => _idOf(raw);
  String get returnId => _s(raw, 'returnId');
  String get allocationId => _s(raw, 'allocationId');
  String get employeeId => _s(raw, 'employeeId');
  String get employeeName => _s(raw, 'employeeName');
  String get assetId => _s(raw, 'assetId');
  String get assetName => _s(raw, 'assetName');
  String get serialNumber => _s(raw, 'serialNumber');
  String get returnDate => _s(raw, 'returnDate');
  String get returnReason => _s(raw, 'returnReason');
  String get returnCondition => _s(raw, 'returnCondition');
  String get accessoriesReturned => _s(raw, 'accessoriesReturned');
  String get verificationStatus => _s(raw, 'verificationStatus');
  String get verifiedBy => _s(raw, 'verifiedBy');
  String get verificationRemarks => _s(raw, 'verificationRemarks');
}

/// A row of GET /hr/assets/damages-fines (models/assetDamageFine.model.js):
/// the damage report and its fine / recovery in one document.
class DamageFineRow {
  DamageFineRow(this.raw);
  final Json raw;

  String get id => _idOf(raw);
  String get damageId => _s(raw, 'damageId');
  String get fineId => _s(raw, 'fineId');
  String get recoveryId => _s(raw, 'recoveryId');
  String get employeeId => _s(raw, 'employeeId');
  String get employeeName => _s(raw, 'employeeName');
  String get allocationId => _s(raw, 'allocationId');
  String get assetId => _s(raw, 'assetId');
  String get assetName => _s(raw, 'assetName');
  String get serialNumber => _s(raw, 'serialNumber');
  String get damageType => _s(raw, 'damageType');
  String get damageDate => _s(raw, 'damageDate');
  String get damageAssessment => _s(raw, 'damageAssessment');
  String get employeeResponsibility => _s(raw, 'employeeResponsibility');
  String get assessmentRemarks => _s(raw, 'assessmentRemarks');
  String get assessedBy => _s(raw, 'assessedBy');
  String get assessmentDate => _s(raw, 'assessmentDate');
  num get repairCost => _n(raw, 'repairCost');
  num get replacementCost => _n(raw, 'replacementCost');
  num get estimatedRecoveryAmount => _n(raw, 'estimatedRecoveryAmount');
  num get approvedRecoveryAmount => _n(raw, 'approvedRecoveryAmount');
  num get amountRecovered => _n(raw, 'amountRecovered');
  num get remainingBalance => _n(raw, 'remainingBalance');
  num get currentMonthDeduction => _n(raw, 'currentMonthDeduction');
  String get recoveryMethod => _s(raw, 'recoveryMethod');
  String get approvalStatus => _s(raw, 'approvalStatus');
  String get recoveryStatus => _s(raw, 'recoveryStatus');
}

/// One "Asset History" row (the page's `history` memo).
class AssetHistoryRow {
  const AssetHistoryRow({
    required this.id,
    required this.assetId,
    required this.assetName,
    required this.employeeName,
    required this.allocationDate,
    required this.returnDate,
    required this.previousEmployee,
    required this.currentEmployee,
    required this.allocationCondition,
    required this.returnCondition,
    required this.damageHistory,
    required this.recoveryAmount,
    required this.assetStatus,
  });

  final String id;
  final String assetId;
  final String assetName;
  final String employeeName;
  final String allocationDate;
  final String returnDate;
  final String previousEmployee;
  final String currentEmployee;
  final String allocationCondition;
  final String returnCondition;
  final String damageHistory;
  final num recoveryAmount;
  final String assetStatus;

  bool get hasDamage => damageHistory.isNotEmpty && damageHistory != 'None';
}

/// `history`: one row per allocation, joined with its return (the last return
/// listed for the allocation wins, like `new Map(...)`), the asset's first
/// listed damage and the asset master's status.
List<AssetHistoryRow> buildAssetHistory({
  required List<AssetAllocationRow> allocations,
  required List<AssetReturnRow> returns,
  required List<DamageFineRow> damages,
  required List<HrAsset> assets,
}) {
  final returnByAlloc = <String, AssetReturnRow>{for (final r in returns) r.allocationId: r};
  final damageByAsset = <String, DamageFineRow>{};
  for (final d in damages) {
    damageByAsset.putIfAbsent(d.assetId, () => d);
  }
  final assetById = <String, HrAsset>{for (final a in assets) a.assetId: a};
  return [
    for (final (idx, alc) in allocations.indexed)
      () {
        final ret = returnByAlloc[alc.allocationId];
        final dmg = damageByAsset[alc.assetId];
        final asset = assetById[alc.assetId];
        String or(List<String> vs, String fallback) => vs.firstWhere((v) => v.isNotEmpty, orElse: () => fallback);
        final recovery = dmg?.approvedRecoveryAmount ?? 0;
        return AssetHistoryRow(
          id: or([alc.id, alc.allocationId], 'hist-$idx'),
          assetId: alc.assetId,
          assetName: alc.assetName,
          employeeName: alc.employeeName,
          allocationDate: alc.allocationDate,
          returnDate: or([ret?.returnDate ?? '', alc.returnDate], ''),
          previousEmployee: alc.status == 'Returned' ? alc.employeeName : '—',
          currentEmployee: alc.status == 'Active' ? alc.employeeName : '—',
          allocationCondition: or([alc.conditionAtAllocation], 'Good'),
          returnCondition: or([ret?.returnCondition ?? '', alc.returnCondition], '—'),
          damageHistory: dmg == null ? 'None' : '${dmg.damageType} (${dmg.damageId})',
          recoveryAmount: recovery,
          assetStatus: or([asset?.assetStatus ?? '', alc.status], 'Available'),
        );
      }(),
  ];
}

// ─── Employees ────────────────────────────────────────────────────────────────

/// `employeeOptions`: `${firstName} ${lastName} (${employeeId})` → employeeId.
String assetEmployeeLabel(Employee e) =>
    '${str(e.raw, const ['firstName'])} ${str(e.raw, const ['lastName'])} (${e.employeeId})';

/// `${emp.firstName} ${emp.lastName}` (the damage modal's auto-fill).
String assetEmployeeFullName(Employee e) => '${str(e.raw, const ['firstName'])} ${str(e.raw, const ['lastName'])}';

// ─── Asset categories ─────────────────────────────────────────────────────────

/// `assetCategoryOptions`: defaults, the database's custom categories, the ones
/// added this session and every category already on an asset (except
/// "other"), first occurrence kept.
List<String> mergeAssetCategories({
  required List<HrAsset> assets,
  required List<String> dbCategories,
  required List<String> sessionCategories,
}) {
  final existing = assets.map((a) => a.assetCategory.trim()).where((c) => c.isNotEmpty && c.toLowerCase() != 'other');
  final seen = <String>{};
  return [
    for (final c in [...assetCategories, ...dbCategories, ...sessionCategories, ...existing])
      if (seen.add(c)) c,
  ];
}

/// `canAddAssetCategory`: SuperAdmin, an HR designation or an "HR" role.
bool canAddAssetCategory({required bool isSuperAdmin, required String normDesignation, required String roleName}) =>
    isSuperAdmin || normDesignation == 'HR' || roleName.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '') == 'hr';

// ─── Advanced filter conditions (FilterDataBar) ──────────────────────────────

enum FilterFieldType { text, select }

class AssetFilterField {
  const AssetFilterField(this.key, this.label, this.type, {this.options = const [], this.match});
  final String key;
  final String label;
  final FilterFieldType type;

  /// (label, value) pairs of a select field.
  final List<(String, String)> options;
  final bool Function(HrAsset asset, String value)? match;
}

/// One applied "`field` IS `value`" condition.
class FilterCondition {
  const FilterCondition(this.field, this.value);
  final String field;
  final String value;

  @override
  bool operator ==(Object other) => other is FilterCondition && other.field == field && other.value == value;

  @override
  int get hashCode => Object.hash(field, value);
}

/// `assetFilterFields`.
List<AssetFilterField> assetFilterFields({
  required List<(String, String)> employeeOptions,
  required List<String> categoryOptions,
}) => [
  const AssetFilterField('assetId', 'Asset ID', FilterFieldType.text),
  const AssetFilterField('assetName', 'Asset Name', FilterFieldType.text),
  const AssetFilterField('brand', 'Brand', FilterFieldType.text),
  const AssetFilterField('serialNumber', 'Serial Number', FilterFieldType.text),
  AssetFilterField('employeeId', 'Employee', FilterFieldType.select, options: employeeOptions),
  AssetFilterField(
    'assetCategory',
    'Category',
    FilterFieldType.select,
    options: [for (final c in categoryOptions) (c, c)],
  ),
  AssetFilterField(
    'assetStatus',
    'Asset Status',
    FilterFieldType.select,
    options: [for (final s in assetStatuses) (s, s)],
  ),
  AssetFilterField(
    'damageStatus',
    'Damage Status',
    FilterFieldType.select,
    options: const [('Damaged', 'Damaged'), ('No Damage', 'No Damage')],
    match: (a, v) => v == 'Damaged' ? a.isDamaged : !a.isDamaged,
  ),
];

/// `matchesFilterConditions`: every condition must hold; select fields match
/// exactly (case-insensitive), text fields by "contains".
bool matchesAssetConditions(HrAsset asset, List<FilterCondition> conditions, List<AssetFilterField> fields) {
  for (final cond in conditions) {
    final val = cond.value.trim().toLowerCase();
    if (cond.field.isEmpty || val.isEmpty) continue;
    final meta = fields.where((f) => f.key == cond.field).firstOrNull;
    if (meta?.match != null) {
      if (!meta!.match!(asset, cond.value)) return false;
      continue;
    }
    final cell = rawText(asset.raw, cond.field).trim().toLowerCase();
    final ok = meta?.type == FilterFieldType.select ? cell == val : cell.contains(val);
    if (!ok) return false;
  }
  return true;
}

// ─── Filtered datasets ────────────────────────────────────────────────────────

bool _hit(String haystack, String q) => q.isEmpty || haystack.toLowerCase().contains(q);

/// `filteredAssets`: conditions + search on id, name, brand, model, serial.
List<HrAsset> filterAssets(
  List<HrAsset> assets, {
  required String search,
  required List<FilterCondition> conditions,
  required List<AssetFilterField> fields,
}) {
  final q = search.trim().toLowerCase();
  return assets.where((a) {
    if (conditions.isNotEmpty && !matchesAssetConditions(a, conditions, fields)) {
      return false;
    }
    return _hit('${a.assetId} ${a.assetName} ${a.brand} ${a.model} ${a.serialNumber}', q);
  }).toList();
}

/// `filteredRequests`.
List<AssetRequestRow> filterRequests(List<AssetRequestRow> rows, String search) {
  final q = search.trim().toLowerCase();
  return rows
      .where((r) => _hit('${r.requestCode} ${r.employeeName} ${r.employeeId} ${r.assetName} ${r.reason}', q))
      .toList();
}

/// `filteredReturns`.
List<AssetReturnRow> filterReturns(List<AssetReturnRow> rows, String search) {
  final q = search.trim().toLowerCase();
  return rows
      .where((r) => _hit('${r.returnId} ${r.allocationId} ${r.employeeName} ${r.assetName} ${r.serialNumber}', q))
      .toList();
}

/// `filteredDamages`.
List<DamageFineRow> filterDamages(List<DamageFineRow> rows, String search) {
  final q = search.trim().toLowerCase();
  return rows.where((d) => _hit('${d.damageId} ${d.employeeName} ${d.assetName} ${d.damageType}', q)).toList();
}

/// `fines` (records with a fine ID) then `filteredFines`.
List<DamageFineRow> filterFines(List<DamageFineRow> damages, String search) {
  final q = search.trim().toLowerCase();
  return damages
      .where((f) => f.fineId.isNotEmpty)
      .where((f) => _hit('${f.fineId} ${f.recoveryId} ${f.employeeName} ${f.assetName} ${f.damageId}', q))
      .toList();
}

/// `filteredHistory`: allocation-date range (rows without a date pass) + search.
List<AssetHistoryRow> filterHistory(
  List<AssetHistoryRow> rows, {
  required String search,
  DateTimeRange? allocationRange,
}) {
  final q = search.trim().toLowerCase();
  return rows.where((h) {
    if (allocationRange != null && h.allocationDate.isNotEmpty && !dayInRange(h.allocationDate, allocationRange)) {
      return false;
    }
    return _hit('${h.assetId} ${h.assetName} ${h.employeeName} ${h.damageHistory}', q);
  }).toList();
}

// ─── KPIs ─────────────────────────────────────────────────────────────────────

class AssetKpis {
  const AssetKpis({
    required this.totalAssets,
    required this.availableCount,
    required this.allocatedCount,
    required this.maintenanceCount,
    required this.pendingRecoveryAmount,
  });

  /// `kpis`, over the filtered assets and fines.
  factory AssetKpis.of(List<HrAsset> assets, List<DamageFineRow> fines) {
    num pending = 0;
    for (final f in fines) {
      if (f.approvalStatus == 'Approved' && f.recoveryStatus != 'Fully Recovered' && f.recoveryStatus != 'Waived') {
        pending += f.remainingBalance;
      }
    }
    return AssetKpis(
      totalAssets: assets.length,
      availableCount: assets.where((a) => a.assetStatus == 'Available').length,
      allocatedCount: assets.where((a) => a.assetStatus == 'Allocated').length,
      maintenanceCount: assets.where((a) => a.assetStatus == 'Under Maintenance').length,
      pendingRecoveryAmount: pending,
    );
  }

  final int totalAssets;
  final int availableCount;
  final int allocatedCount;
  final int maintenanceCount;
  final num pendingRecoveryAmount;
}

// ─── Recent activities ────────────────────────────────────────────────────────

class AssetActivity {
  const AssetActivity({
    required this.key,
    required this.type,
    required this.color,
    required this.text,
    required this.date,
  });
  final String key;
  final String type;
  final Color color;
  final String text;
  final String date;
}

/// `recentActivities`: the first four allocations, returns and damages, newest
/// date first (stable, like Array.sort), at most ten.
List<AssetActivity> recentAssetActivities({
  required List<AssetAllocationRow> allocations,
  required List<AssetReturnRow> returns,
  required List<DamageFineRow> damages,
}) {
  final events = [
    for (final a in allocations.take(4))
      AssetActivity(
        key: 'alc-${a.allocationId}',
        type: 'Allocation',
        color: tagBlue,
        text: '${a.assetName} (${a.assetId}) allocated to ${a.employeeName}',
        date: a.allocationDate,
      ),
    for (final r in returns.take(4))
      AssetActivity(
        key: 'ret-${r.returnId}',
        type: 'Return',
        color: r.verificationStatus == 'Verified' ? tagSuccess : tagOrange,
        text: '${r.assetName} returned by ${r.employeeName} (${r.verificationStatus})',
        date: r.returnDate,
      ),
    for (final d in damages.take(4))
      AssetActivity(
        key: 'dmg-${d.damageId}',
        type: 'Damage',
        color: tagError,
        text: '${d.damageId}: ${d.assetName} — ${d.damageType} (${d.employeeName})',
        date: d.damageDate,
      ),
  ];
  final indexed = events.indexed.toList()
    ..sort((a, b) {
      final c = b.$2.date.compareTo(a.$2.date);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return indexed.map((e) => e.$2).take(10).toList();
}

// ─── Payloads ─────────────────────────────────────────────────────────────────

/// `handleSaveAsset`'s payload.
Json assetSavePayload({
  required String assetId,
  required String assetName,
  required String? assetCategory,
  required String brand,
  required String model,
  required String serialNumber,
  required DateTime? purchaseDate,
  required String purchaseCost,
  required DateTime? warrantyExpiryDate,
  required String? assetCondition,
  required String? assetStatus,
  int stockCount = 1,
  required String imageName,
  required String description,
}) => {
  'assetId': assetId,
  'assetName': assetName,
  'assetCategory': ?assetCategory,
  'brand': brand,
  'model': model,
  'serialNumber': serialNumber,
  'purchaseDate': purchaseDate == null ? '' : dateKey(purchaseDate),
  'purchaseCost': jsNumber(purchaseCost),
  'warrantyExpiryDate': warrantyExpiryDate == null ? '' : dateKey(warrantyExpiryDate),
  'assetCondition': ?assetCondition,
  'assetStatus': ?assetStatus,
  'stockCount': stockCount,
  'assetImage': imageName,
  'description': description,
};

/// `handleCommonActionSubmit` ('allocate_request').
Json approveAllocatePayload({
  required String assetId,
  required String conditionAtAllocation,
  required String accessoriesProvided,
  required String remarks,
}) => {
  'assetId': assetId,
  'conditionAtAllocation': conditionAtAllocation,
  'accessoriesProvided': accessoriesProvided,
  'remarks': remarks,
};

/// `handleCommonActionSubmit` ('verify_return').
Json verifyReturnPayload({required String status, required String condition, required String remarks}) => {
  'verificationStatus': status,
  'returnCondition': condition,
  'verificationRemarks': remarks,
};

/// `handleSaveDamage`.
Json damagePayload({
  required String assetId,
  required String employeeId,
  required String damageType,
  required DateTime? damageDate,
  required String assetCondition,
  required String description,
}) => {
  'assetId': assetId,
  'employeeId': employeeId,
  'damageType': damageType,
  'damageDate': dateKey(damageDate ?? DateTime.now()),
  'assetCondition': assetCondition,
  'damageDescription': description,
};

/// `handleSaveAssessment`.
Json assessmentPayload({
  required String repairCost,
  required String replacementCost,
  required String estimatedRecoveryAmount,
  required String responsibility,
  required String remarks,
}) => {
  'repairCost': jsNumber(repairCost),
  'replacementCost': jsNumber(replacementCost),
  'estimatedRecoveryAmount': jsNumber(estimatedRecoveryAmount),
  'employeeResponsibility': responsibility,
  'assessmentRemarks': remarks,
};

/// `handleSaveFine` (PATCH …/:damageId/assess): remarks, else the fine reason.
Json finePayload({
  required String approvedRecoveryAmount,
  required String currentMonthDeduction,
  required String recoveryMethod,
  required String remarks,
  required String fineReason,
}) => {
  'approvedRecoveryAmount': jsNumber(approvedRecoveryAmount),
  'currentMonthDeduction': jsNumber(currentMonthDeduction),
  'recoveryMethod': recoveryMethod,
  'assessmentRemarks': remarks.isNotEmpty ? remarks : fineReason,
};

/// The "Approve" Popconfirm's payload.
Json approveFinePayload(DamageFineRow r) => {
  'approvalStatus': 'Approved',
  'approvedRecoveryAmount': r.approvedRecoveryAmount,
  if (r.recoveryMethod.isNotEmpty) 'recoveryMethod': r.recoveryMethod,
};

/// `openInstallmentModal`: min(currentMonthDeduction || balance, balance).
num defaultInstallment(DamageFineRow r) {
  final monthly = r.currentMonthDeduction != 0 ? r.currentMonthDeduction : r.remainingBalance;
  return monthly < r.remainingBalance ? monthly : r.remainingBalance;
}

/// The InputNumber's `min={1} max={balance || 999999}` clamp.
num clampInstallment(num amount, DamageFineRow r) {
  final max = r.remainingBalance != 0 ? r.remainingBalance : 999999;
  if (amount < 1) return 1;
  return amount > max ? max : amount;
}

/// `YYYY-MM` month key of the recovery.
String monthKey(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}';

// ─── Employee ID Cards (EmployeeIdCardsTab.jsx / EmployeeIdCardModal.jsx) ────

const idCardStatuses = ['Active', 'Returned', 'Damaged', 'Lost', 'Deactivated'];
const idCardReturnConditions = ['Good', 'Damaged', 'Lost'];
const idCardReissueReasons = ['Lost', 'Damaged', 'Replacement'];
const idCardRecoveryMethods = ['Salary Deduction', 'Direct Payment', 'Waived'];

Color idCardStatusColor(String s) => switch (s) {
  'Active' => tagSuccess,
  'Returned' => tagProcessing,
  'Damaged' => tagWarning,
  'Lost' => tagError,
  'Deactivated' => tagDefault,
  _ => tagDefault,
};

class CompanyBrandInfo {
  const CompanyBrandInfo({
    this.companyName = 'RPC BUILDER SUPPLY',
    this.tagline = 'Build Your Constructions',
    this.address = '',
    this.phone = '',
    this.email = '',
    this.website = '',
    this.logoUrl = '',
  });

  final String companyName;
  final String tagline;
  final String address;
  final String phone;
  final String email;
  final String website;
  final String logoUrl;
}

/// Parses `GET /settings/invoice` (`data.data || data.settings || data`) into branding info.
CompanyBrandInfo parseCompanyBrandInfo(Json raw) {
  final m = asJson(raw['data']).isNotEmpty
      ? asJson(raw['data'])
      : (asJson(raw['settings']).isNotEmpty ? asJson(raw['settings']) : raw);
  final parts = [
    str(m, const ['addressLine1', 'address']),
    str(m, const ['city']),
    str(m, const ['state']),
    str(m, const ['pincode']),
  ].where((e) => e.trim().isNotEmpty).toList();

  return CompanyBrandInfo(
    companyName: str(m, const ['companyName', 'name'], 'RPC BUILDER SUPPLY'),
    tagline: str(m, const ['tagline', 'companyTagline'], 'Build Your Constructions'),
    address: parts.join(', '),
    phone: str(m, const ['phone', 'contactNumber', 'mobile']),
    email: str(m, const ['email']),
    website: str(m, const ['website']),
    logoUrl: str(m, const ['logoUrl', 'logo']),
  );
}

class EmployeeIdCardHistoryEntry {
  EmployeeIdCardHistoryEntry(this.raw);
  final Json raw;

  String get action => str(raw, const ['action'], 'Updated');
  DateTime? get date => dateOrNull(raw, const ['date', 'createdAt']);
  String get remarks => str(raw, const ['remarks']);
  String get performedByName => str(raw, const ['performedByName', 'by']);
}

class EmployeeIdCardRow {
  EmployeeIdCardRow(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get cardNumber => str(raw, const ['cardNumber']);

  String get employeeRefId {
    final v = raw['employeeRef'];
    if (v is Map) return str(asJson(v), const ['_id', 'id']);
    return str(raw, const ['employeeRef', 'employeeRefId']);
  }

  Json get _emp => asJson(raw['employeeRef']);

  String get employeeId => str(raw, const ['employeeId'], str(_emp, const ['employeeId']));
  String get employeeName => str(raw, const ['employeeName'], str(_emp, const ['name', 'fullName']));
  String get designation => str(raw, const ['designation'], str(_emp, const ['designation']));
  String get department => str(raw, const ['department'], str(_emp, const ['department']));
  String get branch => str(raw, const ['branch'], str(_emp, const ['branch', 'workLocation', 'branchName']));
  String get employeePhoto =>
      str(raw, const ['employeePhoto', 'employeephoto'], str(_emp, const ['employeephoto', 'employeePhoto', 'image']));
  String get bloodGroup => str(raw, const ['bloodGroup'], str(_emp, const ['bloodGroup']));
  String get mobileNumber => str(raw, const ['mobileNumber'], str(_emp, const ['mobileNumber', 'mobile']));
  String get emergencyContactName =>
      str(raw, const ['emergencyContactName'], str(_emp, const ['emergencyContactName']));
  String get emergencyContactNumber =>
      str(raw, const ['emergencyContactNumber'], str(_emp, const ['emergencyContactNumber']));

  DateTime? get issueDate => dateOrNull(raw, const ['issueDate']);
  DateTime? get expiryDate => dateOrNull(raw, const ['expiryDate']);
  String get cardStatus => str(raw, const ['cardStatus', 'status'], 'Active');
  String get issueType => str(raw, const ['issueType'], 'First Issue');
  String get previousCardNumber => str(raw, const ['previousCardNumber']);
  String get remarks => str(raw, const ['remarks']);
  DateTime? get returnDate => dateOrNull(raw, const ['returnDate']);
  String get cardCondition => str(raw, const ['cardCondition']);
  String get returnReason => str(raw, const ['returnReason']);
  num get fineAmount => numOr(raw, const ['fineAmount']);
  String get recoveryMethod => str(raw, const ['recoveryMethod']);
  String get reissueReason => str(raw, const ['reissueReason']);

  List<EmployeeIdCardHistoryEntry> get history =>
      asJsonList(raw['history']).map(EmployeeIdCardHistoryEntry.new).toList();

  String get qrPayloadJson {
    final qr = raw['qrCodeData'];
    if (qr is String && qr.trim().isNotEmpty) return qr;
    if (qr is Map && qr.isNotEmpty) return jsonEncode(qr);
    return jsonEncode({
      'cardNumber': cardNumber,
      'employeeId': employeeId,
      'employeeName': employeeName,
      'branch': branch,
      'issueDate': issueDate == null ? '' : dateKey(issueDate!),
      'issuer': 'RPC Builder Supply',
    });
  }
}

/// `filteredCards` in `EmployeeIdCardsTab.jsx`.
List<EmployeeIdCardRow> filterEmployeeIdCards(
  List<EmployeeIdCardRow> rows, {
  String search = '',
  String? status,
}) {
  final q = search.trim().toLowerCase();
  final st = status?.trim() ?? '';
  return rows.where((c) {
    if (st.isNotEmpty && c.cardStatus != st) return false;
    return _hit(
      '${c.cardNumber} ${c.employeeId} ${c.employeeName} ${c.branch} ${c.designation} ${c.department}',
      q,
    );
  }).toList();
}

Json allocateIdCardPayload({
  required String employeeRefId,
  required DateTime issueDate,
  DateTime? expiryDate,
  String remarks = '',
}) => {
  'employeeRefId': employeeRefId,
  'issueDate': dateKey(issueDate),
  if (expiryDate != null) 'expiryDate': dateKey(expiryDate),
  if (remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
};

Json updateIdCardPayload({
  DateTime? expiryDate,
  String remarks = '',
}) => {
  'expiryDate': expiryDate == null ? null : dateKey(expiryDate),
  'remarks': remarks.trim(),
};

Json returnIdCardPayload({
  required DateTime returnDate,
  required String cardCondition,
  required String returnReason,
  num fineAmount = 0,
  String recoveryMethod = 'Salary Deduction',
  String remarks = '',
}) {
  final needsRecovery = cardCondition == 'Damaged' || cardCondition == 'Lost';
  return {
    'returnDate': dateKey(returnDate),
    'cardCondition': cardCondition,
    'returnReason': returnReason.trim(),
    if (needsRecovery) ...{
      'fineAmount': fineAmount,
      'recoveryMethod': recoveryMethod,
    },
    if (remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
  };
}

Json reissueIdCardPayload({
  required String reissueReason,
  required DateTime reissueDate,
  DateTime? newExpiryDate,
  num fineAmount = 0,
  String recoveryMethod = 'Salary Deduction',
  String remarks = '',
}) {
  final needsRecovery = reissueReason == 'Lost' || reissueReason == 'Damaged';
  return {
    'reissueReason': reissueReason,
    'reissueDate': dateKey(reissueDate),
    if (newExpiryDate != null) 'newExpiryDate': dateKey(newExpiryDate),
    if (needsRecovery) ...{
      'fineAmount': fineAmount,
      'recoveryMethod': recoveryMethod,
    },
    if (remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
  };
}
