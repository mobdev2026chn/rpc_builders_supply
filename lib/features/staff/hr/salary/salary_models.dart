import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../../../../core/utils/json.dart';
import '../assets/assets_models.dart';
import '../hr_models.dart';
import '../settings/hr_settings_models.dart';

// Salary Management (web: pages/panel/hrmanagement/Salary.jsx + utils/payslipPdf.js)

const salaryDeductionTypes = [
  'Provident Fund (PF)',
  'Employee State Insurance (ESI)',
  'Professional Tax',
  'TDS',
  'Loan Deduction',
  'Salary Advance',
  'Unpaid Leave Deduction',
];

const salaryPaymentModes = ['Bank Transfer', 'UPI', 'Cash', 'Cheque'];

const payrollStatuses = ['Draft', 'Pending Approval', 'Approved', 'Processing', 'Paid', 'Failed'];

const salaryApprovalStatuses = ['Pending', 'Approved', 'Rejected'];

const bonusAdvanceTypes = [('Advance', 'Salary Advance (Auto-Deduct Remaining)'), ('Bonus', 'Employee Bonus (Added to Salary)')];

const advanceRecoveryModes = [('Full', 'Full Recovery in Payroll'), ('Installment', 'Monthly Installment')];

Color payrollStatusColor(String s) => switch (s) {
  'Paid' || 'Approved' || 'Settled' => tagSuccess,
  'Processing' => tagProcessing,
  'Pending Approval' || 'Pending' => tagWarning,
  'Failed' || 'Rejected' => tagError,
  _ => tagDefault,
};

class BonusAdvanceRow {
  BonusAdvanceRow(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get recordId => str(raw, const ['recordId', '_id', 'id']);
  String get recordType => str(raw, const ['recordType'], 'Advance');
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName'], 'Employee');
  String get payrollMonth => str(raw, const ['payrollMonth']);
  num get amount => numOr(raw, const ['amount']);
  num get recoveredAmount => numOr(raw, const ['recoveredAmount']);
  num get remainingBalance => numOr(raw, const ['remainingBalance']);
  String get recoveryMode => str(raw, const ['recoveryMode'], 'Full');
  num get monthlyInstallment => numOr(raw, const ['monthlyInstallment']);
  String get paymentMode => str(raw, const ['paymentMode'], 'Bank Transfer');
  String get reason => str(raw, const ['reason']);
  String get status => str(raw, const ['status'], 'Pending');
  String get paymentDate => str(raw, const ['paymentDate', 'createdAt']);
  String get role => str(raw, const ['role']);
  String get designation => str(raw, const ['designation']);
}

class SalaryDeductionRow {
  SalaryDeductionRow(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get deductionId => str(raw, const ['deductionId', '_id', 'id']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName'], 'Employee');
  String get deductionType => str(raw, const ['deductionType']);
  String get deductionMonth => str(raw, const ['deductionMonth']);
  num get deductionAmount => numOr(raw, const ['deductionAmount']);
  String get reason => str(raw, const ['deductionReason', 'reason']);
  String get remarks => str(raw, const ['remarks']);
  String get approvalStatus => str(raw, const ['approvalStatus'], 'Pending');
  String get role => str(raw, const ['role']);
  String get designation => str(raw, const ['designation']);
}

class MonthlyPayrollRow {
  MonthlyPayrollRow(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get payrollId => str(raw, const ['payrollId', '_id', 'id']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName'], 'Employee');
  String get role => str(raw, const ['role']);
  String get designation => str(raw, const ['designation']);
  String get payrollMonth => str(raw, const ['payrollMonth']);
  int get totalWorkingDays => numOr(raw, const ['totalWorkingDays']).toInt();
  int get presentDays => numOr(raw, const ['presentDays']).toInt();
  int get paidLeaveDays => numOr(raw, const ['paidLeaveDays']).toInt();
  int get unpaidLeaveDays => numOr(raw, const ['unpaidLeaveDays']).toInt();
  int get absentDays => numOr(raw, const ['absentDays']).toInt();
  num get basicSalary => numOr(raw, const ['basicSalary']);
  num get totalAllowances => numOr(raw, const ['totalAllowances']);
  num get grossSalary => numOr(raw, const ['grossSalary']);
  num get totalIncentives => numOr(raw, const ['totalIncentives']);
  num get bonusAmount => numOr(raw, const ['bonusAmount']);
  num get overtimeAmount => numOr(raw, const ['overtimeAmount']);
  num get pfDeduction => numOr(raw, const ['pfDeduction']);
  num get esiDeduction => numOr(raw, const ['esiDeduction']);
  num get tdsDeduction => numOr(raw, const ['tdsDeduction']);
  num get manualDeduction => numOr(raw, const ['manualDeduction']);
  num get assetFineDeduction => numOr(raw, const ['assetFineDeduction']);
  num get attendanceDeduction => numOr(raw, const ['attendanceDeduction']);
  num get advanceDeduction => numOr(raw, const ['advanceDeduction']);
  num get totalDeductions => numOr(raw, const ['totalDeductions']);
  num get netSalary => numOr(raw, const ['netSalary']);
  String get paymentMode => str(raw, const ['paymentMode'], 'Bank Transfer');
  String get paymentDate => str(raw, const ['paymentDate']);
  String get paymentReference => str(raw, const ['paymentReference', 'transactionReference']);
  String get payrollStatus => str(raw, const ['payrollStatus'], 'Draft');
  String get remarks => str(raw, const ['remarks']);
}

class PayslipRow {
  PayslipRow(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id', 'payslipId']);
  String get payslipId => str(raw, const ['payslipId', 'payrollId']);
  String get payrollId => str(raw, const ['payrollId']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName'], 'Employee');
  String get role => str(raw, const ['role']);
  String get designation => str(raw, const ['designation']);
  String get payrollMonth => str(raw, const ['payrollMonth']);
  num get basicSalary => numOr(raw, const ['basicSalary']);
  num get allowances => numOr(raw, const ['allowances', 'totalAllowances']);
  num get incentives => numOr(raw, const ['incentives', 'totalIncentives']);
  num get bonusAmount => numOr(raw, const ['bonusAmount']);
  num get overtimeAmount => numOr(raw, const ['overtimeAmount']);
  num get grossSalary => numOr(raw, const ['grossSalary']);
  num get deductions => numOr(raw, const ['deductions', 'totalDeductions']);
  num get advanceDeduction => numOr(raw, const ['advanceDeduction']);
  num get attendanceDeduction => numOr(raw, const ['attendanceDeduction']);
  num get netSalary => numOr(raw, const ['netSalary']);
  String get paymentMode => str(raw, const ['paymentMode'], 'Bank Transfer');
  String get paymentDate => str(raw, const ['paymentDate']);
  String get paymentStatus => str(raw, const ['paymentStatus', 'payrollStatus'], 'Paid');
  String get generatedDate => str(raw, const ['generatedDate', 'paymentDate', 'createdAt']);
}

/// Fallback `derivePayslipsFromPayrolls` when `/hr/salary/payslips` is empty.
List<PayslipRow> mergePayslips(List<PayslipRow> serverRows, List<MonthlyPayrollRow> payrolls) {
  if (serverRows.isNotEmpty) return serverRows;
  return payrolls
      .where((p) => p.payrollStatus == 'Approved' || p.payrollStatus == 'Paid')
      .map(
        (p) => PayslipRow({
          'payslipId': 'PS-${p.payrollId.replaceFirst(RegExp(r'^PAY-?', caseSensitive: false), '')}',
          'payrollId': p.payrollId,
          'employeeId': p.employeeId,
          'employeeName': p.employeeName,
          'role': p.role,
          'designation': p.designation,
          'payrollMonth': p.payrollMonth,
          'basicSalary': p.basicSalary,
          'allowances': p.totalAllowances,
          'incentives': p.totalIncentives + p.overtimeAmount,
          'bonusAmount': p.bonusAmount,
          'overtimeAmount': p.overtimeAmount,
          'grossSalary': p.grossSalary,
          'deductions': p.totalDeductions,
          'advanceDeduction': p.advanceDeduction,
          'attendanceDeduction': p.attendanceDeduction,
          'netSalary': p.netSalary,
          'paymentMode': p.paymentMode,
          'paymentDate': p.paymentDate,
          'paymentStatus': p.payrollStatus,
          'generatedDate': p.paymentDate.isNotEmpty ? p.paymentDate : str(p.raw, const ['updatedAt', 'createdAt']),
        }),
      )
      .toList();
}

class SalaryKpis {
  const SalaryKpis({
    required this.totalIncentives,
    required this.totalDeductions,
    required this.totalNetPayroll,
  });

  factory SalaryKpis.of({
    required List<Json> incentives,
    required List<SalaryDeductionRow> deductions,
    required List<MonthlyPayrollRow> payrolls,
  }) {
    num inc = 0;
    for (final i in incentives) {
      final st = str(i, const ['status', 'approvalStatus'], 'Approved');
      if (st == 'Approved' || st == 'Paid' || st == 'Active') {
        inc += numOr(i, const ['incentiveAmount', 'amount']);
      }
    }
    num ded = 0;
    for (final d in deductions) {
      if (d.approvalStatus == 'Approved') ded += d.deductionAmount;
    }
    num net = 0;
    for (final p in payrolls) {
      net += p.netSalary;
    }
    return SalaryKpis(totalIncentives: inc, totalDeductions: ded, totalNetPayroll: net);
  }

  final num totalIncentives;
  final num totalDeductions;
  final num totalNetPayroll;
}

bool _hitText(String haystack, String q) => q.isEmpty || haystack.toLowerCase().contains(q.trim().toLowerCase());

// ─── Web FilterDataBar & FromToDatePicker logic (Salary.jsx) ──────────────────

const bonusAdvanceFilterStatuses = ['Pending', 'Approved', 'Settled', 'Rejected'];

class SalaryFilterField {
  const SalaryFilterField(this.key, this.label, this.type, {this.options = const [], this.match});
  final String key;
  final String label;
  final FilterFieldType type;
  final List<(String, String)> options;
  final bool Function(Json raw, String value)? match;
}

String _salaryRowStatus(Json raw) => str(raw, const ['salaryStatus', 'approvalStatus', 'payrollStatus', 'paymentStatus', 'status']);

/// `salaryFilterFields` in `Salary.jsx`: Employee, Employee Name, Status.
List<SalaryFilterField> salaryFilterFields({
  required List<(String, String)> employeeOptions,
  required List<String> statusOptions,
}) => [
  SalaryFilterField('employeeId', 'Employee', FilterFieldType.select, options: employeeOptions),
  const SalaryFilterField('employeeName', 'Employee Name', FilterFieldType.text),
  SalaryFilterField(
    'status',
    'Status',
    FilterFieldType.select,
    options: [for (final s in statusOptions) (s, s)],
    match: (raw, v) => _salaryRowStatus(raw).toLowerCase() == v.trim().toLowerCase(),
  ),
];

bool matchesSalaryConditions(Json raw, List<FilterCondition> conditions, List<SalaryFilterField> fields) {
  for (final cond in conditions) {
    final val = cond.value.trim().toLowerCase();
    if (cond.field.isEmpty || val.isEmpty) continue;
    final meta = fields.where((f) => f.key == cond.field).firstOrNull;
    if (meta?.match != null) {
      if (!meta!.match!(raw, cond.value)) return false;
      continue;
    }
    final cell = str(raw, [cond.field]).trim().toLowerCase();
    final ok = meta?.type == FilterFieldType.select ? cell == val : cell.contains(val);
    if (!ok) return false;
  }
  return true;
}

/// Web `matchesDateRange(dateOrMonthStr, isMonth)`.
bool matchesSalaryDateRange({
  String dateStr = '',
  String monthStr = '',
  DateTimeRange? range,
}) {
  if (range == null) return true;
  final rStart = DateTime(range.start.year, range.start.month, range.start.day);
  final rEnd = DateTime(range.end.year, range.end.month, range.end.day);

  final cleanDate = dateStr.trim();
  if (cleanDate.isNotEmpty && cleanDate != '—') {
    final d = DateTime.tryParse(cleanDate);
    if (d != null) {
      final dl = d.isUtc ? d.toLocal() : d;
      final day = DateTime(dl.year, dl.month, dl.day);
      return !day.isBefore(rStart) && !day.isAfter(rEnd);
    }
  }

  final mMatch = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(monthStr.trim());
  if (mMatch != null) {
    final y = int.parse(mMatch[1]!);
    final m = int.parse(mMatch[2]!);
    final mStart = DateTime(y, m, 1);
    final mEnd = DateTime(y, m + 1, 0);
    return !mEnd.isBefore(rStart) && !mStart.isAfter(rEnd);
  }
  return false;
}

List<BonusAdvanceRow> filterBonusAdvances(
  List<BonusAdvanceRow> rows, {
  String search = '',
  String? monthKeyStr,
  String? status,
  DateTimeRange? dateRange,
  List<FilterCondition> conditions = const [],
  List<SalaryFilterField> fields = const [],
}) {
  return rows.where((r) {
    if (monthKeyStr != null && monthKeyStr.isNotEmpty && r.payrollMonth != monthKeyStr) return false;
    if (status != null && status.isNotEmpty && r.status != status) return false;
    if (!matchesSalaryDateRange(dateStr: r.paymentDate, monthStr: r.payrollMonth, range: dateRange)) return false;
    if (conditions.isNotEmpty && !matchesSalaryConditions(r.raw, conditions, fields)) return false;
    return _hitText('${r.recordId} ${r.recordType} ${r.employeeName} ${r.employeeId} ${r.status}', search);
  }).toList();
}

List<SalaryDeductionRow> filterSalaryDeductions(
  List<SalaryDeductionRow> rows, {
  String search = '',
  String? monthKeyStr,
  String? status,
  DateTimeRange? dateRange,
  List<FilterCondition> conditions = const [],
  List<SalaryFilterField> fields = const [],
}) {
  return rows.where((r) {
    if (monthKeyStr != null && monthKeyStr.isNotEmpty && r.deductionMonth != monthKeyStr) return false;
    if (status != null && status.isNotEmpty && r.approvalStatus != status) return false;
    if (!matchesSalaryDateRange(monthStr: r.deductionMonth, range: dateRange)) return false;
    if (conditions.isNotEmpty && !matchesSalaryConditions(r.raw, conditions, fields)) return false;
    return _hitText('${r.deductionId} ${r.employeeName} ${r.employeeId} ${r.deductionType} ${r.approvalStatus}', search);
  }).toList();
}

List<MonthlyPayrollRow> filterPayrolls(
  List<MonthlyPayrollRow> rows, {
  String search = '',
  String? monthKeyStr,
  String? status,
  DateTimeRange? dateRange,
  List<FilterCondition> conditions = const [],
  List<SalaryFilterField> fields = const [],
}) {
  return rows.where((r) {
    if (monthKeyStr != null && monthKeyStr.isNotEmpty && r.payrollMonth != monthKeyStr) return false;
    if (status != null && status.isNotEmpty && r.payrollStatus != status) return false;
    if (!matchesSalaryDateRange(dateStr: r.paymentDate, monthStr: r.payrollMonth, range: dateRange)) return false;
    if (conditions.isNotEmpty && !matchesSalaryConditions(r.raw, conditions, fields)) return false;
    return _hitText('${r.payrollId} ${r.employeeName} ${r.employeeId} ${r.designation} ${r.payrollStatus}', search);
  }).toList();
}

List<PayslipRow> filterPayslips(
  List<PayslipRow> rows, {
  String search = '',
  String? monthKeyStr,
  String? status,
  DateTimeRange? dateRange,
  List<FilterCondition> conditions = const [],
  List<SalaryFilterField> fields = const [],
}) {
  return rows.where((r) {
    if (monthKeyStr != null && monthKeyStr.isNotEmpty && r.payrollMonth != monthKeyStr) return false;
    if (status != null && status.isNotEmpty && r.paymentStatus != status) return false;
    if (!matchesSalaryDateRange(dateStr: r.generatedDate, monthStr: r.payrollMonth, range: dateRange)) return false;
    if (conditions.isNotEmpty && !matchesSalaryConditions(r.raw, conditions, fields)) return false;
    return _hitText('${r.payslipId} ${r.payrollId} ${r.employeeName} ${r.employeeId} ${r.paymentStatus}', search);
  }).toList();
}

// ─── Payslip PDF Document Model & Formatters (utils/payslipPdf.js) ─────────────

final _inrTwoDec = NumberFormat('#,##,##0.00', 'en_IN');
final _monthFullFmt = DateFormat('MMMM yyyy');
final _dmyFmt = DateFormat('dd MMM yyyy');

/// `Rs. 8,550.00` (matching `payslipPdf.js`).
String formatPdfCurrency(num amount) => 'Rs. ${_inrTwoDec.format(amount)}';

/// Indian numbering system in words matching `numberToWordsINR` in `payslipPdf.js`.
String numberToWordsINR(num amount) {
  final n = amount.round();
  if (n <= 0) return 'Zero Rupees Only';

  const singleDigits = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine'];
  const teens = [
    'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen',
    'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen',
  ];
  const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

  String twoDigits(int val) {
    if (val == 0) return '';
    if (val < 10) return singleDigits[val];
    if (val < 20) return teens[val - 10];
    final unit = val % 10;
    final ten = val ~/ 10;
    return tens[ten] + (unit != 0 ? ' ${singleDigits[unit]}' : '');
  }

  String threeDigits(int val) {
    final hundred = val ~/ 100;
    final rest = val % 100;
    final buf = StringBuffer();
    if (hundred > 0) {
      buf.write('${singleDigits[hundred]} Hundred');
      if (rest > 0) buf.write(' and ');
    }
    if (rest > 0) buf.write(twoDigits(rest));
    return buf.toString();
  }

  final crore = n ~/ 10000000;
  var rem = n % 10000000;
  final lakh = rem ~/ 100000;
  rem %= 100000;
  final thousand = rem ~/ 1000;
  final hundreds = rem % 1000;

  final parts = <String>[];
  if (crore > 0) parts.add('${threeDigits(crore)} Crore');
  if (lakh > 0) parts.add('${threeDigits(lakh)} Lakh');
  if (thousand > 0) parts.add('${threeDigits(thousand)} Thousand');
  if (hundreds > 0) parts.add(threeDigits(hundreds));

  return '${parts.join(' ').trim()} Rupees Only';
}

String maskAccountNumber(String acc) {
  final s = acc.trim();
  if (s.isEmpty) return '—';
  if (s.length <= 4) return s;
  return '${'X' * math.max(4, s.length - 4)}${s.substring(s.length - 4)}';
}

String formatPayrollMonthFull(String val) {
  final clean = val.trim();
  if (clean.isEmpty) return '—';
  final mMatch = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(clean);
  if (mMatch != null) {
    return _monthFullFmt.format(DateTime(int.parse(mMatch[1]!), int.parse(mMatch[2]!)));
  }
  return clean;
}

String formatPayslipDisplayDate(String val) {
  final clean = val.trim();
  if (clean.isEmpty || clean == '—') return '—';
  final d = DateTime.tryParse(clean);
  if (d == null) return clean;
  return _dmyFmt.format(d.isUtc ? d.toLocal() : d);
}

class PayslipDocumentData {
  const PayslipDocumentData({
    required this.payslipId,
    required this.payrollId,
    required this.payrollMonth,
    required this.status,
    required this.employeeName,
    required this.employeeId,
    required this.roleDesignation,
    required this.locationBranch,
    required this.dateOfJoining,
    required this.panNumber,
    required this.bankAccountMasked,
    required this.paymentDate,
    required this.paymentMode,
    required this.transactionRef,
    required this.totalWorkingDays,
    required this.presentDays,
    required this.paidLeaveDays,
    required this.unpaidLeaveDays,
    required this.absentDays,
    required this.basicSalary,
    required this.allowances,
    required this.grossSalary,
    required this.incentivesAndOvertime,
    required this.bonusAmount,
    required this.totalEarnings,
    required this.statutoryAndManualDeductions,
    required this.attendanceDeduction,
    required this.advanceRecovered,
    required this.totalDeductions,
    required this.netSalary,
    required this.generatedDate,
    this.template = PayslipTemplateConfig.defaults,
  });

  factory PayslipDocumentData.from({
    PayslipRow? slip,
    MonthlyPayrollRow? payroll,
    Employee? employee,
    PayslipTemplateConfig template = PayslipTemplateConfig.defaults,
  }) {
    final empRaw = employee?.raw ?? const <String, dynamic>{};
    final slipId = (slip?.payslipId.isNotEmpty == true)
        ? slip!.payslipId
        : (payroll != null
            ? 'PS-${payroll.payrollId.replaceFirst(RegExp(r'^PAY-?', caseSensitive: false), '')}'
            : 'PS-001');
    final payId = slip?.payrollId.isNotEmpty == true ? slip!.payrollId : (payroll?.payrollId ?? '—');
    final monthStr = slip?.payrollMonth.isNotEmpty == true ? slip!.payrollMonth : (payroll?.payrollMonth ?? '');
    final status = slip?.paymentStatus.isNotEmpty == true
        ? slip!.paymentStatus
        : (payroll?.payrollStatus ?? 'Approved');

    final empName = (slip?.employeeName.isNotEmpty == true && slip!.employeeName != 'Employee')
        ? slip.employeeName
        : (payroll?.employeeName.isNotEmpty == true && payroll!.employeeName != 'Employee')
            ? payroll.employeeName
            : (employee?.name ?? '—');
    final empId = slip?.employeeId.isNotEmpty == true
        ? slip!.employeeId
        : (payroll?.employeeId.isNotEmpty == true ? payroll!.employeeId : (employee?.employeeId ?? '—'));

    final roleVal = [
      slip?.role ?? '',
      payroll?.role ?? '',
      str(empRaw, const ['role']),
    ].firstWhere((s) => s.isNotEmpty, orElse: () => '—');
    final desigVal = [
      slip?.designation ?? '',
      payroll?.designation ?? '',
      employee?.designation ?? '',
    ].firstWhere((s) => s.isNotEmpty, orElse: () => '—');

    final branchVal = str(empRaw, const ['branch', 'workLocation'], 'Head Office');
    final dojRaw = str(empRaw, const ['dateOfJoining', 'joiningDate']);
    final pan = str(empRaw, const ['panNumber', 'bankDetails.panNumber'], '—');
    final accRaw = str(empRaw, const ['accountNumber', 'bankDetails.accountNumber']);

    final payDateRaw = slip?.paymentDate.isNotEmpty == true ? slip!.paymentDate : (payroll?.paymentDate ?? '');
    final genDateRaw = slip?.generatedDate.isNotEmpty == true ? slip!.generatedDate : payDateRaw;
    final payMode = payroll?.paymentMode.isNotEmpty == true
        ? payroll!.paymentMode
        : (slip?.paymentMode.isNotEmpty == true ? slip!.paymentMode : 'Bank Transfer');
    final txRef = payroll?.paymentReference.isNotEmpty == true ? payroll!.paymentReference : '—';

    final basic = (slip?.basicSalary ?? 0) != 0 ? slip!.basicSalary : (payroll?.basicSalary ?? 0);
    final allow = (slip?.allowances ?? 0) != 0 ? slip!.allowances : (payroll?.totalAllowances ?? 0);
    final grossVal = (slip?.grossSalary ?? 0) != 0 ? slip!.grossSalary : (payroll?.grossSalary ?? (basic + allow));
    final gross = grossVal != 0 ? grossVal : basic + allow;

    final inc = slip != null && slip.incentives != 0
        ? slip.incentives
        : (payroll?.totalIncentives ?? 0);
    final ot = (payroll?.overtimeAmount ?? 0) != 0 ? payroll!.overtimeAmount : (slip?.overtimeAmount ?? 0);
    // Avoid double-counting overtime if derived slip already packed overtime into incentives.
    final incentivesPlusOt = (payroll != null && slip != null && slip.incentives == payroll.totalIncentives + payroll.overtimeAmount)
        ? slip.incentives
        : (payroll != null ? payroll.totalIncentives + payroll.overtimeAmount : inc + ot);
    final bonusAmt = (payroll?.bonusAmount ?? 0) != 0 ? payroll!.bonusAmount : (slip?.bonusAmount ?? 0);
    final totalEarn = gross + incentivesPlusOt + bonusAmt;

    final totalDed = slip != null && slip.deductions != 0
        ? slip.deductions
        : (payroll?.totalDeductions ?? 0);
    final advDed = (payroll?.advanceDeduction ?? 0) != 0 ? payroll!.advanceDeduction : (slip?.advanceDeduction ?? 0);
    final attDed = (payroll?.attendanceDeduction ?? 0) != 0 ? payroll!.attendanceDeduction : (slip?.attendanceDeduction ?? 0);
    final statutoryDed = math.max(0, totalDed - advDed - attDed);

    final net = slip != null
        ? slip.netSalary
        : (payroll != null ? payroll.netSalary : math.max(0, totalEarn - totalDed));

    return PayslipDocumentData(
      payslipId: slipId,
      payrollId: payId,
      payrollMonth: formatPayrollMonthFull(monthStr),
      status: status.toUpperCase(),
      employeeName: empName,
      employeeId: empId,
      roleDesignation: '$roleVal / $desigVal',
      locationBranch: branchVal,
      dateOfJoining: formatPayslipDisplayDate(dojRaw),
      panNumber: pan,
      bankAccountMasked: maskAccountNumber(accRaw),
      paymentDate: formatPayslipDisplayDate(payDateRaw),
      paymentMode: payMode,
      transactionRef: txRef,
      totalWorkingDays: payroll != null && payroll.totalWorkingDays > 0 ? payroll.totalWorkingDays : 26,
      presentDays: payroll != null ? payroll.presentDays : 26,
      paidLeaveDays: payroll?.paidLeaveDays ?? 0,
      unpaidLeaveDays: payroll?.unpaidLeaveDays ?? 0,
      absentDays: payroll?.absentDays ?? 0,
      basicSalary: basic,
      allowances: allow,
      grossSalary: gross,
      incentivesAndOvertime: incentivesPlusOt,
      bonusAmount: bonusAmt,
      totalEarnings: totalEarn,
      statutoryAndManualDeductions: statutoryDed,
      attendanceDeduction: attDed,
      advanceRecovered: advDed,
      totalDeductions: totalDed,
      netSalary: net,
      generatedDate: formatPayslipDisplayDate(genDateRaw),
      template: template,
    );
  }

  final String payslipId;
  final String payrollId;
  final String payrollMonth;
  final String status;
  final String employeeName;
  final String employeeId;
  final String roleDesignation;
  final String locationBranch;
  final String dateOfJoining;
  final String panNumber;
  final String bankAccountMasked;
  final String paymentDate;
  final String paymentMode;
  final String transactionRef;
  final int totalWorkingDays;
  final int presentDays;
  final int paidLeaveDays;
  final int unpaidLeaveDays;
  final int absentDays;
  final num basicSalary;
  final num allowances;
  final num grossSalary;
  final num incentivesAndOvertime;
  final num bonusAmount;
  final num totalEarnings;
  final num statutoryAndManualDeductions;
  final num attendanceDeduction;
  final num advanceRecovered;
  final num totalDeductions;
  final num netSalary;
  final String generatedDate;
  final PayslipTemplateConfig template;

  String get amountInWords => numberToWordsINR(netSalary);
}

/// Builds a valid single-page A4 `%PDF-1.4` document embedding [pngBytes] as
/// a baseline JPEG XObject centered within A4 margins.
Uint8List? buildSinglePageA4PdfFromPng(Uint8List pngBytes) {
  final decoded = img.decodePng(pngBytes);
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) return null;

  // Flatten transparent rounded corners onto solid white before JPEG encoding.
  final rgb = img.Image(width: decoded.width, height: decoded.height);
  img.fill(rgb, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(rgb, decoded);
  final jpgBytes = Uint8List.fromList(img.encodeJpg(rgb, quality: 92));

  const pageW = 595.28;
  const pageH = 841.89;
  const margin = 20.0;
  final maxW = pageW - margin * 2;
  final maxH = pageH - margin * 2;
  final scale = math.min(maxW / decoded.width, maxH / decoded.height);
  final drawW = decoded.width * scale;
  final drawH = decoded.height * scale;
  final x = (pageW - drawW) / 2;
  final y = pageH - margin - drawH;

  final content = 'q\n'
      '${drawW.toStringAsFixed(2)} 0 0 ${drawH.toStringAsFixed(2)} '
      '${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} cm\n'
      '/Im0 Do\n'
      'Q\n';
  final contentBytes = latin1.encode(content);

  final buf = BytesBuilder(copy: false);
  void writeAscii(String s) => buf.add(latin1.encode(s));

  writeAscii('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

  final offsets = <int>[];
  void addObj(int id, String body) {
    offsets.add(buf.length);
    writeAscii('$id 0 obj\n$body\nendobj\n');
  }

  addObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  addObj(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  addObj(
    3,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.28 841.89] '
    '/Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>',
  );

  offsets.add(buf.length);
  writeAscii(
    '4 0 obj\n'
    '<< /Type /XObject /Subtype /Image /Width ${decoded.width} /Height ${decoded.height} '
    '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${jpgBytes.length} >>\n'
    'stream\n',
  );
  buf.add(jpgBytes);
  writeAscii('\nendstream\nendobj\n');

  offsets.add(buf.length);
  writeAscii('5 0 obj\n<< /Length ${contentBytes.length} >>\nstream\n');
  buf.add(contentBytes);
  writeAscii('endstream\nendobj\n');

  final xrefStart = buf.length;
  writeAscii('xref\n0 ${offsets.length + 1}\n');
  writeAscii('0000000000 65535 f \n');
  for (final off in offsets) {
    writeAscii('${off.toString().padLeft(10, '0')} 00000 n \n');
  }
  writeAscii(
    'trailer\n'
    '<< /Size ${offsets.length + 1} /Root 1 0 R >>\n'
    'startxref\n'
    '$xrefStart\n'
    '%%EOF\n',
  );

  return buf.takeBytes();
}

Json bonusAdvancePayload({
  required String recordType,
  required String employeeId,
  required String payrollMonth,
  required num amount,
  String recoveryMode = 'Full',
  num monthlyInstallment = 0,
  String paymentMode = 'Bank Transfer',
  String reason = '',
}) => {
  'recordType': recordType,
  'employeeId': employeeId,
  'payrollMonth': payrollMonth,
  'amount': amount,
  if (recordType == 'Advance') ...{
    'recoveryMode': recoveryMode,
    if (recoveryMode == 'Installment' && monthlyInstallment > 0) 'monthlyInstallment': monthlyInstallment,
  },
  'paymentMode': paymentMode,
  if (reason.trim().isNotEmpty) 'reason': reason.trim(),
};

Json salaryDeductionPayload({
  String? deductionId,
  required String employeeId,
  required String deductionType,
  required String deductionMonth,
  required num deductionAmount,
  required String approvalStatus,
  String reason = '',
  String remarks = '',
}) => {
  if (deductionId != null && deductionId.trim().isNotEmpty) 'deductionId': deductionId.trim(),
  'employeeId': employeeId,
  'deductionType': deductionType,
  'deductionMonth': deductionMonth,
  'deductionAmount': deductionAmount,
  'approvalStatus': approvalStatus,
  if (reason.trim().isNotEmpty) ...{'reason': reason.trim(), 'deductionReason': reason.trim()},
  if (remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
};

Json payrollSavePayload({
  String? payrollId,
  required String employeeId,
  required String payrollMonth,
  required String payrollStatus,
  required String paymentMode,
  String paymentDate = '',
  String paymentReference = '',
  num overtimeAmount = 0,
  String remarks = '',
}) => {
  if (payrollId != null && payrollId.trim().isNotEmpty) 'payrollId': payrollId.trim(),
  'employeeId': employeeId,
  'payrollMonth': payrollMonth,
  'payrollStatus': payrollStatus,
  'paymentMode': paymentMode,
  if (paymentDate.trim().isNotEmpty) 'paymentDate': paymentDate.trim(),
  if (paymentReference.trim().isNotEmpty) 'paymentReference': paymentReference.trim(),
  'overtimeAmount': overtimeAmount,
  if (remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
};
