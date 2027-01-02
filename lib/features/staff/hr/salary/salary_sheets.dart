import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../assets/assets_models.dart';
import '../assets/assets_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'salary_models.dart';

const _salaryOrange = Color(0xFFEA580C);
const _salaryGap = SizedBox(height: 12);

// ─── 1. Add Bonus / Salary Advance ────────────────────────────────────────────

class BonusAdvanceFormSheet extends StatefulWidget {
  const BonusAdvanceFormSheet({super.key, required this.repo, required this.employees});
  final HrRepository repo;
  final List<Employee> employees;

  @override
  State<BonusAdvanceFormSheet> createState() => _BonusAdvanceFormSheetState();
}

class _BonusAdvanceFormSheetState extends State<BonusAdvanceFormSheet> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _installment = TextEditingController();
  final _reason = TextEditingController();
  String _type = 'Advance';
  String? _employeeId;
  DateTime _month = DateTime.now();
  String _recoveryMode = 'Full';
  String _paymentMode = 'Bank Transfer';
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _installment.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.repo.createBonusAdvance(
        bonusAdvancePayload(
          recordType: _type,
          employeeId: _employeeId!,
          payrollMonth: monthKey(_month),
          amount: jsNumber(_amount.text),
          recoveryMode: _recoveryMode,
          monthlyInstallment: jsNumber(_installment.text),
          paymentMode: _paymentMode,
          reason: _reason.text,
        ),
      );
      if (!mounted) return;
      showSnack(context, '$_type saved successfully.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save record.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelDropdown<String>(
            label: 'Type',
            value: _type,
            required: true,
            items: [for (final t in bonusAdvanceTypes) t.$1],
            itemLabel: (v) => bonusAdvanceTypes.firstWhere((e) => e.$1 == v).$2,
            onChanged: (v) {
              if (v != null) setState(() => _type = v);
            },
          ),
          _salaryGap,
          SearchSelectField(
            label: 'Employee',
            title: 'Select Employee',
            hint: 'Select employee',
            value: _employeeId,
            required: true,
            requiredMessage: 'Select employee',
            options: [for (final e in widget.employees) (assetEmployeeLabel(e), e.employeeId)],
            onChanged: (v) => setState(() => _employeeId = v),
          ),
          _salaryGap,
          MonthField(
            label: 'Month',
            value: _month,
            required: true,
            onChanged: (m) {
              if (m != null) setState(() => _month = m);
            },
          ),
          _salaryGap,
          TextFormField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountInputFormatters,
            decoration: const InputDecoration(labelText: 'Amount (₹) *', hintText: 'Enter amount'),
            validator: (v) => jsNumber(v ?? '') <= 0 ? 'Enter amount greater than 0' : null,
          ),
          if (_type == 'Advance') ...[
            _salaryGap,
            PanelDropdown<String>(
              label: 'Recovery Mode',
              value: _recoveryMode,
              items: [for (final r in advanceRecoveryModes) r.$1],
              itemLabel: (v) => advanceRecoveryModes.firstWhere((e) => e.$1 == v).$2,
              onChanged: (v) {
                if (v != null) setState(() => _recoveryMode = v);
              },
            ),
            if (_recoveryMode == 'Installment') ...[
              _salaryGap,
              TextFormField(
                controller: _installment,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: amountInputFormatters,
                decoration: const InputDecoration(labelText: 'Installment / Month (₹)', hintText: 'Optional'),
              ),
            ],
          ],
          _salaryGap,
          PanelDropdown<String>(
            label: 'Payment Mode',
            value: _paymentMode,
            items: salaryPaymentModes,
            onChanged: (v) {
              if (v != null) setState(() => _paymentMode = v);
            },
          ),
          _salaryGap,
          TextFormField(
            controller: _reason,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Reason / Remarks', alignLabelWithHint: true),
          ),
          const SizedBox(height: 16),
          _SalaryFooter(label: 'Save', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── 2. Add / Edit Deduction ──────────────────────────────────────────────────

class DeductionFormSheet extends StatefulWidget {
  const DeductionFormSheet({
    super.key,
    required this.repo,
    required this.employees,
    required this.nextDeductionId,
    this.record,
  });

  final HrRepository repo;
  final List<Employee> employees;
  final String nextDeductionId;
  final SalaryDeductionRow? record;

  @override
  State<DeductionFormSheet> createState() => _DeductionFormSheetState();
}

class _DeductionFormSheetState extends State<DeductionFormSheet> {
  final _form = GlobalKey<FormState>();
  late final _r = widget.record;
  late final _amount = TextEditingController(text: _r == null ? '0' : '${_r.deductionAmount}');
  late final _reason = TextEditingController(text: _r?.reason ?? '');
  late final _remarks = TextEditingController(text: _r?.remarks ?? '');
  late final List<String> _types = [
    ...salaryDeductionTypes,
    if (_r != null && _r.deductionType.isNotEmpty && !salaryDeductionTypes.contains(_r.deductionType)) _r.deductionType,
  ];
  late String? _employeeId = _r?.employeeId.isEmpty == false ? _r!.employeeId : null;
  late String? _deductionType = _r?.deductionType.isEmpty == false ? _r!.deductionType : null;
  late DateTime _month = (_r != null ? parseMonthLabel(_r.deductionMonth) : null) ?? DateTime.now();
  late String _status = _r?.approvalStatus ?? 'Pending';
  bool _saving = false;

  String get _deductionId => _r?.deductionId.isNotEmpty == true ? _r!.deductionId : widget.nextDeductionId;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final body = salaryDeductionPayload(
        deductionId: _deductionId,
        employeeId: _employeeId!,
        deductionType: _deductionType!,
        deductionMonth: monthKey(_month),
        deductionAmount: jsNumber(_amount.text),
        approvalStatus: _status,
        reason: _reason.text,
        remarks: _remarks.text,
      );
      if (_r == null) {
        await widget.repo.createSalaryDeduction(body);
      } else {
        await widget.repo.updateSalaryDeduction(_r.id, body);
      }
      if (!mounted) return;
      showSnack(context, _r == null ? 'Deduction $_deductionId added.' : 'Deduction $_deductionId updated.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save deduction.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReadOnlyField(label: 'Deduction ID', value: _deductionId, required: true),
          _salaryGap,
          SearchSelectField(
            label: 'Employee',
            title: 'Select Employee',
            hint: 'Select employee',
            value: _employeeId,
            required: true,
            requiredMessage: 'Select employee',
            options: [for (final e in widget.employees) (assetEmployeeLabel(e), e.employeeId)],
            onChanged: (v) => setState(() => _employeeId = v),
          ),
          _salaryGap,
          SearchSelectField(
            label: 'Deduction Type',
            title: 'Select Deduction Type',
            hint: 'Select or add deduction type',
            value: _deductionType,
            required: true,
            requiredMessage: 'Select deduction type',
            options: [for (final t in _types) (t, t)],
            onChanged: (v) => setState(() => _deductionType = v),
            onAdd: (custom) {
              if (!_types.any((t) => t.toLowerCase() == custom.toLowerCase())) {
                setState(() => _types.add(custom));
              }
            },
          ),
          _salaryGap,
          MonthField(
            label: 'Deduction Month',
            value: _month,
            required: true,
            onChanged: (m) {
              if (m != null) setState(() => _month = m);
            },
          ),
          _salaryGap,
          TextFormField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountInputFormatters,
            decoration: const InputDecoration(labelText: 'Deduction Amount (₹) *'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Enter deduction amount' : null,
          ),
          _salaryGap,
          PanelDropdown<String>(
            label: 'Approval Status',
            value: _status,
            required: true,
            items: salaryApprovalStatuses,
            onChanged: (v) {
              if (v != null) setState(() => _status = v);
            },
          ),
          _salaryGap,
          TextFormField(
            controller: _reason,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Deduction Reason', alignLabelWithHint: true),
          ),
          _salaryGap,
          TextFormField(
            controller: _remarks,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Remarks', alignLabelWithHint: true),
          ),
          const SizedBox(height: 16),
          _SalaryFooter(label: 'Save Deduction', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── 3. Run / Edit Monthly Payroll ────────────────────────────────────────────

class PayrollFormSheet extends StatefulWidget {
  const PayrollFormSheet({
    super.key,
    required this.repo,
    required this.employees,
    required this.nextPayrollId,
    this.record,
  });

  final HrRepository repo;
  final List<Employee> employees;
  final String nextPayrollId;
  final MonthlyPayrollRow? record;

  @override
  State<PayrollFormSheet> createState() => _PayrollFormSheetState();
}

class _PayrollFormSheetState extends State<PayrollFormSheet> {
  final _form = GlobalKey<FormState>();
  late final _r = widget.record;
  late final _overtime = TextEditingController(text: '${_r?.overtimeAmount ?? 0}');
  late final _reference = TextEditingController(text: _r?.paymentReference ?? '');
  late final _remarks = TextEditingController(text: _r?.remarks ?? '');

  late String? _employeeId = _r?.employeeId.isEmpty == false ? _r!.employeeId : null;
  late DateTime _month = (_r != null ? parseMonthLabel(_r.payrollMonth) : null) ?? DateTime.now();
  late String _status = _r?.payrollStatus ?? 'Draft';
  late String _paymentMode = _r?.paymentMode ?? 'Bank Transfer';
  late DateTime? _paymentDate = _r != null && _r.paymentDate.isNotEmpty ? DateTime.tryParse(_r.paymentDate) : null;

  late int _workingDays = _r?.totalWorkingDays ?? 0;
  late int _presentDays = _r?.presentDays ?? 0;
  late int _paidLeaveDays = _r?.paidLeaveDays ?? 0;
  late int _unpaidLeaveDays = _r?.unpaidLeaveDays ?? 0;
  late int _absentDays = _r?.absentDays ?? 0;
  late num _basic = _r?.basicSalary ?? 0;
  late num _allowances = _r?.totalAllowances ?? 0;
  late num _gross = _r?.grossSalary ?? 0;
  late num _incentives = _r?.totalIncentives ?? 0;
  late num _deductions = _r?.totalDeductions ?? 0;

  bool _computing = false;
  bool _saving = false;

  String get _payrollId => _r?.payrollId.isNotEmpty == true ? _r!.payrollId : widget.nextPayrollId;

  num get _netSalary {
    final net = _gross + _incentives + jsNumber(_overtime.text) - _deductions;
    return net < 0 ? 0 : net;
  }

  @override
  void dispose() {
    _overtime.dispose();
    _reference.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _computeInputs() async {
    final empId = _employeeId;
    if (empId == null || empId.isEmpty) return;
    setState(() => _computing = true);
    try {
      final res = await widget.repo.computePayrollInputs(employeeId: empId, payrollMonth: monthKey(_month));
      if (!mounted) return;
      setState(() {
        _workingDays = numOr(res, const ['totalWorkingDays']).toInt();
        _presentDays = numOr(res, const ['presentDays']).toInt();
        _paidLeaveDays = numOr(res, const ['paidLeaveDays']).toInt();
        _unpaidLeaveDays = numOr(res, const ['unpaidLeaveDays']).toInt();
        _absentDays = numOr(res, const ['absentDays']).toInt();
        _basic = numOr(res, const ['basicSalary']);
        _allowances = numOr(res, const ['totalAllowances']);
        _gross = numOr(res, const ['grossSalary']);
        _incentives = numOr(res, const ['totalIncentives']);
        _deductions = numOr(res, const ['totalDeductions']);
      });
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to compute payroll inputs.');
    } finally {
      if (mounted) setState(() => _computing = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final body = payrollSavePayload(
        payrollId: _payrollId,
        employeeId: _employeeId!,
        payrollMonth: monthKey(_month),
        payrollStatus: _status,
        paymentMode: _paymentMode,
        paymentDate: _paymentDate == null ? '' : dateKey(_paymentDate!),
        paymentReference: _reference.text,
        overtimeAmount: jsNumber(_overtime.text),
        remarks: _remarks.text,
      );
      if (_r == null) {
        await widget.repo.createPayroll(body);
      } else {
        await widget.repo.updatePayroll(_r.id, body);
      }
      if (!mounted) return;
      showSnack(context, _r == null ? 'Payroll $_payrollId created.' : 'Payroll $_payrollId updated.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save payroll.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReadOnlyField(label: 'Payroll ID', value: _payrollId, required: true),
          _salaryGap,
          SearchSelectField(
            label: 'Employee',
            title: 'Select Employee',
            hint: 'Select employee',
            value: _employeeId,
            required: true,
            requiredMessage: 'Select employee',
            options: [for (final e in widget.employees) (assetEmployeeLabel(e), e.employeeId)],
            onChanged: (v) {
              setState(() => _employeeId = v);
              _computeInputs();
            },
          ),
          _salaryGap,
          MonthField(
            label: 'Payroll Month',
            value: _month,
            required: true,
            onChanged: (m) {
              if (m != null) {
                setState(() => _month = m);
                _computeInputs();
              }
            },
          ),
          if (_computing) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: 12),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Computed Salary Breakdown', style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary)),
                const SizedBox(height: 8),
                _KeyVal('Attendance (P/W)', '$_presentDays / $_workingDays days (Leave: $_paidLeaveDays paid, $_unpaidLeaveDays unpaid, Absent: $_absentDays)'),
                _KeyVal('Basic Salary', m1(_basic)),
                _KeyVal('Allowances', m1(_allowances)),
                _KeyVal('Gross Salary', m1(_gross)),
                _KeyVal('Incentives', m1(_incentives)),
                _KeyVal('Deductions', m1(_deductions), valueColor: tagError),
                const Divider(height: 14),
                _KeyVal('Net Salary (Auto)', m1(_netSalary), valueColor: tagSuccess, bold: true),
              ],
            ),
          ),
          _salaryGap,
          TextFormField(
            controller: _overtime,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountInputFormatters,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Overtime Amount (₹)', hintText: '0'),
          ),
          _salaryGap,
          PanelDropdown<String>(
            label: 'Payroll Status',
            value: _status,
            required: true,
            items: payrollStatuses,
            onChanged: (v) {
              if (v != null) setState(() => _status = v);
            },
          ),
          _salaryGap,
          PanelDropdown<String>(
            label: 'Payment Mode',
            value: _paymentMode,
            items: salaryPaymentModes,
            onChanged: (v) {
              if (v != null) setState(() => _paymentMode = v);
            },
          ),
          _salaryGap,
          PanelDateField(
            label: 'Payment Date',
            value: _paymentDate,
            onChanged: (d) => setState(() => _paymentDate = d),
          ),
          _salaryGap,
          TextFormField(
            controller: _reference,
            decoration: const InputDecoration(labelText: 'Transaction Reference', hintText: 'UTR / Ref No'),
          ),
          _salaryGap,
          TextFormField(
            controller: _remarks,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Remarks', alignLabelWithHint: true),
          ),
          const SizedBox(height: 16),
          _SalaryFooter(label: _r == null ? 'Save Payroll' : 'Update Payroll', saving: _saving, onSubmit: _save),
        ],
      ),
    );
  }
}

// ─── 4. Payslip / Salary Preview Sheet (Exact Web payslipPdf.js + Save PNG) ───

Color _hexOr(String hex, Color fallback) {
  final clean = hex.trim().replaceFirst('#', '');
  if (clean.length == 6) {
    final v = int.tryParse('ff$clean', radix: 16);
    if (v != null) return Color(v);
  }
  return fallback;
}

class PayslipPreviewSheet extends StatefulWidget {
  const PayslipPreviewSheet({super.key, required this.data});

  final PayslipDocumentData data;

  @override
  State<PayslipPreviewSheet> createState() => _PayslipPreviewSheetState();
}

class _PayslipPreviewSheetState extends State<PayslipPreviewSheet> {
  final _captureKey = GlobalKey();
  bool _exporting = false;

  Future<void> _downloadPdf() async {
    setState(() => _exporting = true);
    try {
      final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final pngBytes = data.buffer.asUint8List();
      final pdfBytes = buildSinglePageA4PdfFromPng(pngBytes);
      if (pdfBytes == null) {
        if (mounted) showWebError(context, 'Invalid payslip snapshot', 'Could not generate payslip PDF.');
        return;
      }
      final d = widget.data;
      final rawName = '${d.payslipId}-${d.employeeId}-${d.payrollMonth}'
          .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-')
          .replaceAll(RegExp(r'-+'), '-');
      final name = '${rawName.isEmpty ? 'payslip' : rawName}.pdf';
      final savedPath = await fp.FilePicker.saveFile(
        dialogTitle: 'Download Payslip PDF',
        fileName: name,
        bytes: pdfBytes,
        mimeType: 'application/pdf',
      );
      if (savedPath != null && mounted) showSnack(context, 'Downloaded $name');
    } catch (e) {
      if (mounted) showWebError(context, e, 'Could not generate payslip PDF.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final tpl = d.template;
    final navyDark = _hexOr(tpl.primaryColor, const Color(0xFF0B3B60));
    final bluePrimary = _hexOr(tpl.accentColor, const Color(0xFF084C8D));
    const border = Color(0xFFE2E8F0);
    const bgSoft = Color(0xFFF8FAFC);
    const bgSubtle = Color(0xFFF1F5F9);
    const textDark = Color(0xFF0F172A);
    const textMuted = Color(0xFF475569);
    const textLight = Color(0xFF64748B);

    final companyName = (tpl.companyName.isEmpty ? 'RPC BUILDERS SUPPLY' : tpl.companyName).toUpperCase();
    final payslipTitle = (tpl.payslipTitle.isEmpty ? 'SALARY PAYSLIP' : tpl.payslipTitle).toUpperCase();
    final tagline = tpl.tagline.isEmpty ? 'Premium Quality  |  Accurate Quantity  |  Trusted Supply' : tpl.tagline;
    final noteLines = tpl.notes.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final isPaid = d.status == 'PAID';

    Widget infoCard(String title, List<(String, String, bool)> rows) => Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: const BoxDecoration(
              color: bgSoft,
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Text(title, style: AppFonts.panel(size: 10, weight: FontWeight.w800, color: bluePrimary)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++)
                  Padding(
                    padding: EdgeInsets.only(bottom: i == rows.length - 1 ? 0 : 4.5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 98,
                          child: Text(rows[i].$1, style: AppFonts.panel(size: 9.5, color: textLight)),
                        ),
                        Expanded(
                          child: Text(
                            rows[i].$2,
                            style: AppFonts.panel(
                              size: 9.8,
                              weight: rows[i].$3 ? FontWeight.w700 : FontWeight.w500,
                              color: textDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    Widget ledgerCell(
      String label,
      num val, {
      required Color labelColor,
      required Color valueColor,
      required bool bold,
    }) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Text(
                label,
                style: AppFonts.panel(
                  size: bold ? 9.5 : 9,
                  weight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: labelColor,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatPdfCurrency(val),
                    style: AppFonts.panel(
                      size: bold ? 9.5 : 9,
                      weight: bold ? FontWeight.w700 : FontWeight.w500,
                      color: valueColor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    Widget ledgerHeaderHalf(String title) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(title, style: AppFonts.panel(size: 8.8, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text('AMOUNT', style: AppFonts.panel(size: 8.8, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );

    Widget ledgerRow(
      String earnLabel,
      num earnVal,
      String dedLabel,
      num dedVal, {
      bool shaded = false,
      bool boldEarn = false,
      bool mutedDed = false,
      bool isTotals = false,
    }) {
      final bgColor = isTotals ? bgSubtle : (shaded ? const Color(0xFFFAFBFD) : Colors.white);
      final labelColor = isTotals ? navyDark : textDark;
      final dedColor = isTotals ? navyDark : (mutedDed ? textLight : textDark);
      return Container(
        decoration: BoxDecoration(
          color: bgColor,
          border: const Border(top: BorderSide(color: border)),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ledgerCell(earnLabel, earnVal, labelColor: labelColor, valueColor: labelColor, bold: isTotals || boldEarn),
              Container(width: 1, color: border),
              ledgerCell(dedLabel, dedVal, labelColor: dedColor, valueColor: dedColor, bold: isTotals),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepaintBoundary(
          key: _captureKey,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── 1. Curved Two-Tone Navy/Blue Header Banner ──
                CustomPaint(
                  painter: _PayslipWavePainter(primary: navyDark, accent: bluePrimary),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: tpl.logoUrl.isNotEmpty
                              ? Image.network(
                                  tpl.logoUrl,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Image.asset(
                                    'assets/images/logo.png',
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => Center(
                                      child: Text('RPC', style: AppFonts.panel(size: 11, weight: FontWeight.w800, color: navyDark)),
                                    ),
                                  ),
                                )
                              : Image.asset(
                                  'assets/images/logo.png',
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Center(
                                    child: Text('RPC', style: AppFonts.panel(size: 11, weight: FontWeight.w800, color: navyDark)),
                                  ),
                                ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(payslipTitle, style: AppFonts.panel(size: 13.5, weight: FontWeight.w800, color: Colors.white)),
                              Text(companyName, style: AppFonts.panel(size: 9.5, weight: FontWeight.w700, color: const Color(0xFFDBEAFE))),
                              const SizedBox(height: 2),
                              Text(tagline, style: AppFonts.panel(size: 8.5, color: const Color(0xFFBFDBFE))),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('PAYSLIP NO', style: AppFonts.panel(size: 8, color: const Color(0xFFBFDBFE))),
                              Text(d.payslipId, style: AppFonts.panel(size: 12, weight: FontWeight.w800, color: Colors.white)),
                              Text(
                                'Pay Period: ${d.payrollMonth}',
                                textAlign: TextAlign.right,
                                style: AppFonts.panel(size: 8.5, color: const Color(0xFFDBEAFE)),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isPaid ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(d.status, style: AppFonts.panel(size: 8.5, weight: FontWeight.w800, color: Colors.white)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ── 2. Employee Details & Employer Details Cards ──
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final empCard = infoCard('EMPLOYEE DETAILS', [
                            ('Employee Name', d.employeeName, true),
                            ('Employee ID', d.employeeId, false),
                            ('Role / Designation', d.roleDesignation, false),
                            ('Location / Branch', d.locationBranch, false),
                            ('Date of Joining', d.dateOfJoining, false),
                            if (tpl.showBankDetails)
                              ('PAN / Bank A/C', '${d.panNumber}  |  ${d.bankAccountMasked}', false),
                          ]);
                          final employerCard = infoCard('EMPLOYER & PAYMENT DETAILS', [
                            ('Employer', companyName, true),
                            ('Office', 'RSF 114/4C, Ashokapuram, Erode - 638115', false),
                            ('Payroll ID', d.payrollId, false),
                            ('Payment Date', d.paymentDate, false),
                            ('Payment Mode', d.paymentMode, false),
                            ('Transaction Ref', d.transactionRef, false),
                          ]);
                          if (constraints.maxWidth >= 500) {
                            return IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: empCard),
                                  const SizedBox(width: 8),
                                  Expanded(child: employerCard),
                                ],
                              ),
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              empCard,
                              const SizedBox(height: 8),
                              employerCard,
                            ],
                          );
                        },
                      ),

                      // ── 3. Attendance Summary Bar (5 columns) ──
                      if (tpl.showAttendanceSummary) ...[
                        const SizedBox(height: 10),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: IntrinsicHeight(
                            child: Row(
                              children: [
                                for (final (idx, col) in [
                                  ('WORKING DAYS', d.totalWorkingDays),
                                  ('PRESENT DAYS', d.presentDays),
                                  ('PAID LEAVE', d.paidLeaveDays),
                                  ('UNPAID LEAVE', d.unpaidLeaveDays),
                                  ('ABSENT DAYS', d.absentDays),
                                ].indexed)
                                  Expanded(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        border: idx > 0 ? const Border(left: BorderSide(color: border)) : null,
                                      ),
                                      child: Column(
                                        children: [
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                                            decoration: const BoxDecoration(
                                              color: bgSoft,
                                              border: Border(bottom: BorderSide(color: border)),
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(
                                                col.$1,
                                                style: AppFonts.panel(size: 8.5, weight: FontWeight.w700, color: textMuted),
                                              ),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 7),
                                            child: Text(
                                              '${col.$2}',
                                              style: AppFonts.panel(size: 11.5, weight: FontWeight.w800, color: textDark),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      // ── 4. Earnings & Deductions Comparison Table ──
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            Container(
                              color: navyDark,
                              child: IntrinsicHeight(
                                child: Row(
                                  children: [
                                    ledgerHeaderHalf('EARNINGS'),
                                    Container(width: 1, color: Colors.white24),
                                    ledgerHeaderHalf('DEDUCTIONS'),
                                  ],
                                ),
                              ),
                            ),
                            ledgerRow('Basic Salary', d.basicSalary, 'PF / ESI / TDS / Manual', d.statutoryAndManualDeductions),
                            ledgerRow(
                              'Allowances (HRA / DA / Other)',
                              d.allowances,
                              'Attendance / LOP / Fines',
                              d.attendanceDeduction,
                              shaded: true,
                              mutedDed: true,
                            ),
                            ledgerRow(
                              'Gross Salary (Base + Allowances)',
                              d.grossSalary,
                              'Advance Recovered',
                              d.advanceRecovered,
                              boldEarn: true,
                            ),
                            ledgerRow(
                              'Incentives & Overtime',
                              d.incentivesAndOvertime,
                              'Bonus',
                              d.bonusAmount,
                              shaded: true,
                            ),
                            ledgerRow(
                              'Total Earnings',
                              d.totalEarnings,
                              'Total Deductions',
                              d.totalDeductions,
                              isTotals: true,
                            ),
                          ],
                        ),
                      ),

                      // ── 5. Net Pay Formula + Net Salary Payable Pill ──
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final formulaWidget = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Net Pay Formula:', style: AppFonts.panel(size: 9.5, color: textMuted)),
                              Text(
                                'Total Earnings - Total Deductions',
                                style: AppFonts.panel(size: 10, weight: FontWeight.w700, color: textDark),
                              ),
                            ],
                          );
                          final netPill = Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: bluePrimary,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    'NET SALARY PAYABLE',
                                    style: AppFonts.panel(size: 10, weight: FontWeight.w800, color: const Color(0xFFDBEAFE)),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  formatPdfCurrency(d.netSalary),
                                  style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: Colors.white),
                                ),
                              ],
                            ),
                          );
                          if (constraints.maxWidth >= 420) {
                            return Row(
                              children: [
                                Expanded(child: formulaWidget),
                                const SizedBox(width: 10),
                                netPill,
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              formulaWidget,
                              const SizedBox(height: 8),
                              netPill,
                            ],
                          );
                        },
                      ),

                      // ── 6. Amount in Words Box ──
                      if (tpl.showAmountInWords) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: bgSoft,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Amount in Words:', style: AppFonts.panel(size: 9.5, weight: FontWeight.w700, color: bluePrimary)),
                              const SizedBox(height: 2),
                              Text(d.amountInWords, style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: textDark)),
                            ],
                          ),
                        ),
                      ],

                      // ── 7. Notes & Declaration + Authorized Signatory ──
                      const SizedBox(height: 14),
                      const Divider(height: 1, color: border),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final notesCol = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Notes & Declaration', style: AppFonts.panel(size: 9.5, weight: FontWeight.w700, color: textDark)),
                              const SizedBox(height: 4),
                              for (final line in noteLines.take(3))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(line, style: AppFonts.panel(size: 8.8, height: 1.35, color: textMuted)),
                                ),
                              Text(
                                'Generated on: ${d.generatedDate}',
                                style: AppFonts.panel(size: 8.8, color: textMuted),
                              ),
                            ],
                          );
                          final sigCol = Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('For $companyName', style: AppFonts.panel(size: 9.8, weight: FontWeight.w700, color: bluePrimary)),
                              if (tpl.authorizedSignatureUrl.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Image.network(
                                    tpl.authorizedSignatureUrl,
                                    height: 28,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => const SizedBox(height: 18),
                                  ),
                                )
                              else
                                const SizedBox(height: 18),
                              Container(width: 120, height: 1, color: textLight),
                              const SizedBox(height: 3),
                              Text(
                                tpl.signatoryTitle.isEmpty ? 'Authorized Signatory' : tpl.signatoryTitle,
                                style: AppFonts.panel(size: 9.5, weight: FontWeight.w700, color: textDark),
                              ),
                              if (tpl.departmentEmail.isNotEmpty)
                                Text(
                                  tpl.departmentEmail,
                                  textAlign: TextAlign.right,
                                  style: AppFonts.panel(size: 8.2, color: textLight),
                                ),
                            ],
                          );
                          if (constraints.maxWidth >= 420) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 6, child: notesCol),
                                const SizedBox(width: 12),
                                Expanded(flex: 4, child: sigCol),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              notesCol,
                              const SizedBox(height: 10),
                              Align(alignment: Alignment.centerRight, child: sigCol),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),

                // ── 8. Bottom Navy Accent Strip ──
                Container(height: 5, color: navyDark),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _exporting ? null : () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: const Text('Close'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _exporting ? null : _downloadPdf,
                style: FilledButton.styleFrom(
                  backgroundColor: _salaryOrange,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: Text(_exporting ? 'Preparing PDF...' : 'Download PDF', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PayslipWavePainter extends CustomPainter {
  const _PayslipWavePainter({required this.primary, required this.accent});
  final Color primary;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bgLeft = Paint()..color = primary;
    final bgRight = Paint()..color = accent;
    final waveWhite = Paint()..color = Colors.white;

    canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.5, h), bgLeft);
    canvas.drawRect(Rect.fromLTWH(w * 0.5, 0, w * 0.5, h), bgRight);

    // Matching the curved white wave notch at bottom-right of payslipPdf.js
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.68, h + 1), width: w * 0.90, height: 22),
      waveWhite,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.28, h - 8), width: w * 0.76, height: 14),
      bgLeft,
    );
  }

  @override
  bool shouldRepaint(covariant _PayslipWavePainter oldDelegate) =>
      oldDelegate.primary != primary || oldDelegate.accent != accent;
}

class _KeyVal extends StatelessWidget {
  const _KeyVal(this.label, this.value, {this.valueColor, this.bold = false});
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: AppFonts.panel(size: 12, color: c.textMuted)),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppFonts.panel(
                size: bold ? 14 : 12.5,
                weight: bold ? FontWeight.w800 : FontWeight.w600,
                color: valueColor ?? c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SalaryFooter extends StatelessWidget {
  const _SalaryFooter({required this.label, required this.saving, required this.onSubmit});
  final String label;
  final bool saving;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton(
            onPressed: saving ? null : onSubmit,
            style: FilledButton.styleFrom(backgroundColor: _salaryOrange, foregroundColor: Colors.white),
            child: saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(label),
          ),
        ),
      ],
    );
  }
}
