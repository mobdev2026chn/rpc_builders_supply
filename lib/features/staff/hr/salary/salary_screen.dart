import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../staff_nav.dart';
import '../../users/users_export.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../assets/asset_forms.dart';
import '../assets/assets_models.dart';
import '../assets/assets_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import '../settings/hr_settings_models.dart' show PayslipTemplateConfig;
import 'salary_filter_bar.dart';
import 'salary_models.dart';
import 'salary_sheets.dart';

const _orange = Color(0xFFEA580C);

/// Salary Management (web: pages/panel/hrmanagement/Salary.jsx) — Bonus &
/// Advance, Deductions (+ Approved Asset Recovery Deductions), Monthly
/// Payroll (compute / bulk-generate / mark paid) and Payslips.
class SalaryScreen extends StatefulWidget {
  const SalaryScreen({super.key, this.initialTab});

  final String? initialTab;

  @override
  State<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends State<SalaryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 4,
    vsync: this,
    initialIndex: switch (widget.initialTab) {
      'deductions' => 1,
      'payroll' => 2,
      'payslips' => 3,
      _ => 0,
    },
  )..addListener(_onTab);

  final _search = TextEditingController();
  String _query = '';
  DateTimeRange? _dateRange;
  List<FilterCondition> _conditions = const [];
  final Set<String> _selectedPayrolls = <String>{};
  bool _tableView = false;

  bool _loading = true;
  bool _bulkRunning = false;
  List<BonusAdvanceRow> _bonusAdvances = const [];
  List<SalaryDeductionRow> _deductions = const [];
  List<DamageFineRow> _assetRecoveries = const [];
  List<MonthlyPayrollRow> _payrolls = const [];
  List<PayslipRow> _payslips = const [];
  List<Json> _incentives = const [];
  List<Employee> _employees = const [];
  PayslipTemplateConfig _payslipTemplate = PayslipTemplateConfig.defaults;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs
      ..removeListener(_onTab)
      ..dispose();
    _search.dispose();
    super.dispose();
  }

  void _onTab() {
    if (!_tabs.indexIsChanging && mounted) {
      setState(() => _selectedPayrolls.clear());
    }
  }

  Future<void> _load() async {
    final repo = HrRepository.of(context);
    Future<List<Json>> safeList(Future<List<Json>> Function() fn) async {
      try {
        return await fn();
      } catch (_) {
        return const [];
      }
    }

    final res = await Future.wait([
      safeList(repo.bonusAdvances),
      safeList(repo.salaryDeductions),
      safeList(repo.assetDamagesFines),
      safeList(repo.payrolls),
      safeList(repo.payslips),
      safeList(repo.incentives),
      () async {
        try {
          return await repo.employees();
        } catch (_) {
          return const <Employee>[];
        }
      }(),
      () async {
        try {
          return await repo.hrSettings();
        } catch (_) {
          return const <String, dynamic>{};
        }
      }(),
    ]);

    if (!mounted) return;
    final settings = res[7] as Json;
    setState(() {
      _loading = false;
      _bonusAdvances = (res[0] as List<Json>).map(BonusAdvanceRow.new).toList();
      _deductions = (res[1] as List<Json>).map(SalaryDeductionRow.new).toList();
      _assetRecoveries = (res[2] as List<Json>)
          .map(DamageFineRow.new)
          .where((f) => f.approvalStatus == 'Approved')
          .toList();
      _payrolls = (res[3] as List<Json>).map(MonthlyPayrollRow.new).toList();
      _payslips = (res[4] as List<Json>).map(PayslipRow.new).toList();
      _incentives = res[5] as List<Json>;
      _employees = res[6] as List<Employee>;
      _payslipTemplate = PayslipTemplateConfig.from(asJson(settings['payslipTemplate']));
    });
  }

  String get _activeMonthKey {
    final r = _dateRange;
    if (r != null) return monthKey(r.start);
    return monthKey(DateTime.now());
  }

  List<(String, String)> get _employeeOptions =>
      [for (final e in _employees) ('${e.employeeId} — ${e.name}', e.employeeId)];

  List<String> get _tabStatuses => switch (_tabs.index) {
    0 => bonusAdvanceFilterStatuses,
    1 => salaryApprovalStatuses,
    _ => payrollStatuses,
  };

  List<SalaryFilterField> _fieldsForTab(List<String> statuses) =>
      salaryFilterFields(employeeOptions: _employeeOptions, statusOptions: statuses);

  Employee? _findEmployee(String employeeId) =>
      _employees.where((e) => e.employeeId == employeeId).firstOrNull;

  MonthlyPayrollRow? _findPayroll(String payrollId, String employeeId, String month) =>
      _payrolls.where((p) => p.payrollId == payrollId && payrollId.isNotEmpty).firstOrNull ??
      _payrolls.where((p) => p.employeeId == employeeId && p.payrollMonth == month).firstOrNull;

  Future<void> _openPayslipView({PayslipRow? slip, MonthlyPayrollRow? payroll}) async {
    final empId = slip?.employeeId.isNotEmpty == true ? slip!.employeeId : (payroll?.employeeId ?? '');
    final monthStr = slip?.payrollMonth.isNotEmpty == true ? slip!.payrollMonth : (payroll?.payrollMonth ?? '');
    final matchedPayroll = payroll ?? _findPayroll(slip?.payrollId ?? '', empId, monthStr);
    final emp = _findEmployee(empId);
    final docData = PayslipDocumentData.from(
      slip: slip,
      payroll: matchedPayroll,
      employee: emp,
      template: _payslipTemplate,
    );
    await showPanelSheet<void>(
      context,
      title: 'Payslip — ${docData.payslipId}',
      builder: (_) => PayslipPreviewSheet(data: docData),
    );
  }

  Future<void> _openBonusAdvance() async {
    final ok = await showAssetFormSheet(
      context,
      title: 'Add Employee Bonus / Salary Advance',
      form: BonusAdvanceFormSheet(repo: HrRepository.of(context), employees: _employees),
    );
    if (ok && mounted) await _load();
  }

  Future<void> _openDeduction([SalaryDeductionRow? record]) async {
    final nextId = nextPrefixedCode(_deductions.map((d) => d.deductionId), 'DED');
    final ok = await showAssetFormSheet(
      context,
      title: record == null ? 'Add Deduction' : 'Edit Deduction — ${record.deductionId}',
      form: DeductionFormSheet(
        repo: HrRepository.of(context),
        employees: _employees,
        nextDeductionId: nextId,
        record: record,
      ),
    );
    if (ok && mounted) await _load();
  }

  Future<void> _openPayroll([MonthlyPayrollRow? record]) async {
    final nextId = nextPrefixedCode(_payrolls.map((p) => p.payrollId), 'PAY');
    final ok = await showAssetFormSheet(
      context,
      title: record == null ? 'Run Monthly Payroll' : 'Edit Payroll — ${record.payrollId}',
      form: PayrollFormSheet(
        repo: HrRepository.of(context),
        employees: _employees,
        nextPayrollId: nextId,
        record: record,
      ),
    );
    if (ok && mounted) await _load();
  }

  Future<void> _bulkGeneratePayroll() async {
    final repo = HrRepository.of(context);
    final m = _activeMonthKey;
    if (!await popConfirm(
          context,
          title: 'Process Monthly Salary',
          description: 'Generate draft payrolls for all active employees for $m?',
        ) ||
        !mounted) {
      return;
    }
    setState(() => _bulkRunning = true);
    try {
      final res = await repo.bulkGeneratePayrolls(m);
      final data = asJson(res['data']);
      final created = numOr(data, const ['createdCount']).toInt();
      final skipped = numOr(data, const ['skippedCount']).toInt();
      if (!mounted) return;
      showSnack(context, 'Generated $created payroll(s) for $m ($skipped skipped).');
      await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to generate monthly payroll.');
    } finally {
      if (mounted) setState(() => _bulkRunning = false);
    }
  }

  Future<void> _markPaid(MonthlyPayrollRow r) async {
    try {
      await HrRepository.of(context).markPayrollPaid(r.id, {
        'paymentDate': r.paymentDate.isNotEmpty ? r.paymentDate : dateKey(DateTime.now()),
        'paymentMode': r.paymentMode.isNotEmpty ? r.paymentMode : 'Bank Transfer',
      });
      if (!mounted) return;
      showSnack(context, '${r.payrollId} marked Paid & Payslip generated.');
      await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to mark payroll paid.');
    }
  }

  Future<void> _bulkMarkPaid(List<MonthlyPayrollRow> visible) async {
    final targets = visible.where((p) => _selectedPayrolls.contains(p.id) && p.payrollStatus != 'Paid').toList();
    if (targets.isEmpty) return;
    setState(() => _bulkRunning = true);
    var okCount = 0;
    try {
      final repo = HrRepository.of(context);
      for (final r in targets) {
        try {
          await repo.markPayrollPaid(r.id, {
            'paymentDate': r.paymentDate.isNotEmpty ? r.paymentDate : dateKey(DateTime.now()),
            'paymentMode': r.paymentMode.isNotEmpty ? r.paymentMode : 'Bank Transfer',
          });
          okCount++;
        } catch (_) {}
      }
      if (!mounted) return;
      _selectedPayrolls.clear();
      showSnack(context, 'Marked $okCount payroll(s) as Paid.');
      await _load();
    } finally {
      if (mounted) setState(() => _bulkRunning = false);
    }
  }

  Future<void> _deductAssetRecovery(DamageFineRow f) async {
    final repo = HrRepository.of(context);
    final targetMonth = _activeMonthKey;
    final amt = defaultInstallment(f);
    if (!await popConfirm(
          context,
          title: 'Record Asset Deduction',
          description: 'Deduct ${m1(amt)} from ${f.employeeName} for $targetMonth?',
        ) ||
        !mounted) {
      return;
    }
    try {
      await repo.recordAssetSalaryDeduction(f.id, {'amount': amt, 'month': targetMonth});
      if (!mounted) return;
      showSnack(context, 'Recorded ${m1(amt)} asset deduction for $targetMonth.');
      await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to record asset deduction.');
    }
  }

  Future<void> _deleteBonusAdvance(BonusAdvanceRow r) async {
    final repo = HrRepository.of(context);
    if (!await popConfirm(context, title: 'Delete ${r.recordId}?') || !mounted) return;
    try {
      await repo.deleteBonusAdvance(r.id);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Delete failed.');
    }
  }

  Future<void> _updateDeductionStatus(SalaryDeductionRow r, String status) async {
    final repo = HrRepository.of(context);
    try {
      await repo.updateSalaryDeduction(r.id, {'approvalStatus': status});
      if (mounted) await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Update failed.');
    }
  }

  Future<void> _deleteDeduction(SalaryDeductionRow r) async {
    final repo = HrRepository.of(context);
    if (!await popConfirm(context, title: 'Delete ${r.deductionId}?') || !mounted) return;
    try {
      await repo.deleteSalaryDeduction(r.id);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Delete failed.');
    }
  }

  Future<void> _deletePayroll(MonthlyPayrollRow r) async {
    final repo = HrRepository.of(context);
    if (!await popConfirm(context, title: 'Delete ${r.payrollId}?') || !mounted) return;
    try {
      await repo.deletePayroll(r.id);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Delete failed.');
    }
  }

  Future<void> _export(bool csv) async {
    final mergedSlips = mergePayslips(_payslips, _payrolls);
    final fields = _fieldsForTab(_tabStatuses);
    final int count;
    final bool saved;
    switch (_tabs.index) {
      case 0:
        final rows = filterBonusAdvances(
          _bonusAdvances,
          search: _query,
          dateRange: _dateRange,
          conditions: _conditions,
          fields: fields,
        );
        count = rows.length;
        saved = await saveTableExport<BonusAdvanceRow>(
          csv: csv,
          fileBase: 'bonus-advance',
          columns: [
            ('ID', (r) => r.recordId),
            ('Type', (r) => r.recordType),
            ('Employee ID', (r) => r.employeeId),
            ('Employee Name', (r) => r.employeeName),
            ('Month', (r) => r.payrollMonth),
            ('Amount', (r) => '${r.amount}'),
            ('Remaining', (r) => '${r.remainingBalance}'),
            ('Status', (r) => r.status),
          ],
          rows: rows,
        );
      case 1:
        final rows = filterSalaryDeductions(
          _deductions,
          search: _query,
          dateRange: _dateRange,
          conditions: _conditions,
          fields: fields,
        );
        count = rows.length;
        saved = await saveTableExport<SalaryDeductionRow>(
          csv: csv,
          fileBase: 'salary-deductions',
          columns: [
            ('Deduction ID', (r) => r.deductionId),
            ('Employee ID', (r) => r.employeeId),
            ('Employee Name', (r) => r.employeeName),
            ('Type', (r) => r.deductionType),
            ('Month', (r) => r.deductionMonth),
            ('Amount', (r) => '${r.deductionAmount}'),
            ('Approval', (r) => r.approvalStatus),
          ],
          rows: rows,
        );
      case 2:
        final rows = filterPayrolls(
          _payrolls,
          search: _query,
          dateRange: _dateRange,
          conditions: _conditions,
          fields: fields,
        );
        count = rows.length;
        saved = await saveTableExport<MonthlyPayrollRow>(
          csv: csv,
          fileBase: 'monthly-payroll',
          columns: [
            ('Payroll ID', (r) => r.payrollId),
            ('Employee ID', (r) => r.employeeId),
            ('Employee Name', (r) => r.employeeName),
            ('Month', (r) => r.payrollMonth),
            ('Gross Salary', (r) => '${r.grossSalary}'),
            ('Deductions', (r) => '${r.totalDeductions}'),
            ('Net Salary', (r) => '${r.netSalary}'),
            ('Status', (r) => r.payrollStatus),
          ],
          rows: rows,
        );
      default:
        final rows = filterPayslips(
          mergedSlips,
          search: _query,
          dateRange: _dateRange,
          conditions: _conditions,
          fields: fields,
        );
        count = rows.length;
        saved = await saveTableExport<PayslipRow>(
          csv: csv,
          fileBase: 'payslips',
          columns: [
            ('Payslip ID', (r) => r.payslipId),
            ('Employee ID', (r) => r.employeeId),
            ('Employee Name', (r) => r.employeeName),
            ('Month', (r) => r.payrollMonth),
            ('Gross', (r) => '${r.grossSalary}'),
            ('Deductions', (r) => '${r.deductions}'),
            ('Net Salary', (r) => '${r.netSalary}'),
            ('Status', (r) => r.paymentStatus),
          ],
          rows: rows,
        );
    }
    if (saved && mounted) {
      showSnack(context, 'Exported $count record(s) as ${csv ? 'CSV' : 'EXCEL'}.');
    }
  }

  Future<void> _openConditions() async {
    final res = await showSalaryConditionsSheet(
      context,
      fields: _fieldsForTab(_tabStatuses),
      applied: _conditions,
    );
    if (res != null && mounted) setState(() => _conditions = res);
  }

  void _resetFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _dateRange = null;
      _conditions = const [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    final canCreate = p.canCreate(ModuleKeys.hr, HrKeys.payroll);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.payroll);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.payroll);

    final filteredBonus = filterBonusAdvances(
      _bonusAdvances,
      search: _query,
      dateRange: _dateRange,
      conditions: _conditions,
      fields: _fieldsForTab(bonusAdvanceFilterStatuses),
    );
    final filteredDeductions = filterSalaryDeductions(
      _deductions,
      search: _query,
      dateRange: _dateRange,
      conditions: _conditions,
      fields: _fieldsForTab(salaryApprovalStatuses),
    );
    final filteredPayrolls = filterPayrolls(
      _payrolls,
      search: _query,
      dateRange: _dateRange,
      conditions: _conditions,
      fields: _fieldsForTab(payrollStatuses),
    );
    final mergedSlips = mergePayslips(_payslips, _payrolls);
    final filteredPayslips = filterPayslips(
      mergedSlips,
      search: _query,
      dateRange: _dateRange,
      conditions: _conditions,
      fields: _fieldsForTab(payrollStatuses),
    );
    final kpis = SalaryKpis.of(incentives: _incentives, deductions: filteredDeductions, payrolls: filteredPayrolls);

    final tab = _tabs.index;
    final showFab = canCreate && tab != 3;

    Widget tabItem(IconData icon, String label) => Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 17), const SizedBox(width: 6), Text(label)],
      ),
    );

    final header = <Widget>[
      SalaryFilterBar(
        search: _search,
        onSearch: (v) => setState(() => _query = v),
        range: _dateRange,
        onRange: (r) => setState(() => _dateRange = r),
        conditionCount: _conditions.length,
        onConditions: _openConditions,
        onReset: _resetFilters,
      ),
      if (tab == 2 && canCreate) ...[
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _bulkRunning ? null : _bulkGeneratePayroll,
          style: FilledButton.styleFrom(backgroundColor: _orange, foregroundColor: Colors.white),
          icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
          label: Text(_bulkRunning ? 'Processing...' : 'Process Salary (All Employees)'),
        ),
      ],
      const SizedBox(height: 12),
      StatGrid(
        items: [
          StatItem('Approved Incentives', m1(kpis.totalIncentives), Icons.emoji_events_outlined, tagSuccess),
          StatItem('Approved Deductions', m1(kpis.totalDeductions), Icons.remove_circle_outline_rounded, tagError),
          StatItem('Net Monthly Payroll', m1(kpis.totalNetPayroll), Icons.account_balance_wallet_outlined, _orange),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: Text(
              switch (tab) {
                0 => '${filteredBonus.length} record${filteredBonus.length == 1 ? '' : 's'}',
                1 => '${filteredDeductions.length} record${filteredDeductions.length == 1 ? '' : 's'}',
                2 => '${filteredPayrolls.length} record${filteredPayrolls.length == 1 ? '' : 's'}',
                _ => '${filteredPayslips.length} record${filteredPayslips.length == 1 ? '' : 's'}',
              },
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textMuted),
            ),
          ),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: false, icon: Icon(Icons.grid_view_rounded, size: 18), tooltip: 'Card view'),
              ButtonSegment(value: true, icon: Icon(Icons.table_rows_outlined, size: 18), tooltip: 'Table view'),
            ],
            selected: {_tableView},
            onSelectionChanged: (s) => setState(() => _tableView = s.first),
          ),
        ],
      ),
    ];

    Widget empCell(String name, String id, [String sub = '']) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary)),
        Text(sub.isEmpty ? id : '$id · $sub', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.panel(size: 11, color: c.textMuted)),
      ],
    );

    Widget deductionMenu(SalaryDeductionRow r, {bool outlined = false}) {
      final items = <PopupMenuEntry<String>>[
        if (canUpdate && r.approvalStatus == 'Pending') ...[
          const PopupMenuItem(value: 'approve', child: Text('Approve')),
          const PopupMenuItem(value: 'reject', child: Text('Reject')),
        ],
        if (canUpdate) const PopupMenuItem(value: 'edit', child: Text('Edit')),
        if (canDelete) const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ];
      void onSelected(String act) {
        if (act == 'edit') {
          _openDeduction(r);
        } else if (act == 'approve') {
          _updateDeductionStatus(r, 'Approved');
        } else if (act == 'reject') {
          _updateDeductionStatus(r, 'Rejected');
        } else if (act == 'delete') {
          _deleteDeduction(r);
        }
      }

      if (outlined) {
        return salaryOutlinedActionMenu(context: context, items: items, onSelected: onSelected);
      }
      return PopupMenuButton<String>(onSelected: onSelected, itemBuilder: (_) => items);
    }

    Widget payrollMenu(MonthlyPayrollRow r, {bool outlined = false}) {
      final items = <PopupMenuEntry<String>>[
        if (canUpdate && r.payrollStatus != 'Paid') const PopupMenuItem(value: 'paid', child: Text('Mark as Paid')),
        const PopupMenuItem(value: 'preview', child: Text('Preview & PDF')),
        if (canUpdate) const PopupMenuItem(value: 'edit', child: Text('Edit')),
        if (canDelete) const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ];
      Future<void> onSelected(String act) async {
        if (act == 'paid') {
          await _markPaid(r);
        } else if (act == 'preview') {
          await _openPayslipView(payroll: r);
        } else if (act == 'edit') {
          await _openPayroll(r);
        } else if (act == 'delete') {
          await _deletePayroll(r);
        }
      }

      if (outlined) {
        return salaryOutlinedActionMenu(context: context, items: items, onSelected: onSelected);
      }
      return PopupMenuButton<String>(onSelected: onSelected, itemBuilder: (_) => items);
    }

    Widget bonusMenu(BonusAdvanceRow r) => salaryOutlinedActionMenu(
      context: context,
      items: [if (canDelete) const PopupMenuItem(value: 'delete', child: Text('Delete'))],
      onSelected: (act) {
        if (act == 'delete') _deleteBonusAdvance(r);
      },
    );

    Widget pdfBtn(PayslipRow s) => OutlinedButton.icon(
      onPressed: () => _openPayslipView(slip: s),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      icon: const Icon(Icons.picture_as_pdf_outlined, size: 15, color: Color(0xFFDC2626)),
      label: const Text('PDF'),
    );

    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.payroll,
      title: 'Salary Management',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Salary Management')),
          flexibleSpace: const AppBarSkyline(),
          actions: [
            IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
            ExportMenuButton(onExport: _export, enabled: !_loading),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              tabItem(Icons.monetization_on_outlined, 'Bonus & Advance (${filteredBonus.length})'),
              tabItem(Icons.remove_circle_outline_rounded, 'Deductions (${filteredDeductions.length})'),
              tabItem(Icons.account_balance_wallet_outlined, 'Monthly Payroll (${filteredPayrolls.length})'),
              tabItem(Icons.picture_as_pdf_outlined, 'Payslips (${filteredPayslips.length})'),
            ],
          ),
        ),
        floatingActionButton: showFab
            ? FloatingActionButton.extended(
                backgroundColor: _orange,
                foregroundColor: Colors.white,
                onPressed: switch (tab) {
                  0 => _openBonusAdvance,
                  1 => () => _openDeduction(),
                  _ => () => _openPayroll(),
                },
                icon: const Icon(Icons.add_rounded),
                label: Text(switch (tab) {
                  0 => 'Bonus / Advance',
                  1 => 'Add Deduction',
                  _ => 'Run Payroll',
                }),
              )
            : null,
        body: _loading
            ? const LoadingView()
            : TabBarView(
                controller: _tabs,
                children: [
                  _SalaryTabBody(
                    header: header,
                    onRefresh: _load,
                    child: _tableView
                        ? SalaryTableBlock<BonusAdvanceRow>(
                            items: filteredBonus,
                            empty: const TableEmpty(icon: Icons.monetization_on_outlined, title: 'No bonus or advance records'),
                            rowHighlight: (r) => r.recordType == 'Advance' && r.remainingBalance > 0,
                            columns: [
                              SalaryTableCol('ID', (r) => CodeText(r.recordId), width: 104),
                              SalaryTableCol(
                                'Type',
                                (r) => Pill(r.recordType, color: r.recordType == 'Bonus' ? tagSuccess : tagOrange, dense: true),
                                width: 100,
                              ),
                              SalaryTableCol('Employee', (r) => empCell(r.employeeName, r.employeeId), width: 185),
                              SalaryTableCol('Month', (r) => Text(r.payrollMonth, style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 96),
                              SalaryTableCol('Amount', (r) => Text(m1(r.amount), style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary)), width: 110, align: Alignment.centerRight),
                              SalaryTableCol(
                                'Recovered',
                                (r) => Text(
                                  r.recordType == 'Advance' ? m1(r.recoveredAmount) : '—',
                                  style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                                ),
                                width: 110,
                                align: Alignment.centerRight,
                              ),
                              SalaryTableCol(
                                'Remaining Balance',
                                (r) => Text(
                                  r.recordType == 'Advance' ? m1(r.remainingBalance) : '—',
                                  style: AppFonts.panel(
                                    size: 12.5,
                                    weight: FontWeight.w700,
                                    color: r.recordType == 'Advance'
                                        ? (r.remainingBalance > 0 ? tagError : tagSuccess)
                                        : c.textMuted,
                                  ),
                                ),
                                width: 145,
                                align: Alignment.centerRight,
                              ),
                              SalaryTableCol('Status', (r) => Pill(r.status, color: payrollStatusColor(r.status), dense: true), width: 108, align: Alignment.center),
                              SalaryTableCol('Actions', bonusMenu, width: 80, align: Alignment.center),
                            ],
                          )
                        : PagedBlock<BonusAdvanceRow>(
                            items: filteredBonus,
                            empty: const TableEmpty(icon: Icons.monetization_on_outlined, title: 'No bonus or advance records'),
                            itemBuilder: (_, r) => PanelCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(child: CodeText(r.recordId)),
                                      Pill(r.recordType, color: r.recordType == 'Bonus' ? tagSuccess : tagOrange, dense: true),
                                      const SizedBox(width: 6),
                                      Pill(r.status, color: payrollStatusColor(r.status), dense: true),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text('${r.employeeName} (${r.employeeId})', style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 16,
                                    runSpacing: 4,
                                    children: [
                                      Text('Month: ${r.payrollMonth}', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                                      Text('Amount: ${m1(r.amount)}', style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary)),
                                      if (r.recordType == 'Advance')
                                        Text(
                                          'Remaining: ${m1(r.remainingBalance)}',
                                          style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: r.remainingBalance > 0 ? tagError : tagSuccess),
                                        ),
                                    ],
                                  ),
                                  if (canDelete)
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton.icon(
                                        onPressed: () => _deleteBonusAdvance(r),
                                        icon: Icon(Icons.delete_outline_rounded, size: 16, color: c.danger),
                                        label: Text('Delete', style: TextStyle(color: c.danger)),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  _SalaryTabBody(
                    header: header,
                    onRefresh: _load,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _tableView
                            ? SalaryTableBlock<SalaryDeductionRow>(
                                items: filteredDeductions,
                                empty: const TableEmpty(icon: Icons.remove_circle_outline_rounded, title: 'No deductions found'),
                                columns: [
                                  SalaryTableCol('Deduction ID', (r) => CodeText(r.deductionId), width: 112),
                                  SalaryTableCol('Employee', (r) => empCell(r.employeeName, r.employeeId), width: 180),
                                  SalaryTableCol('Deduction Type', (r) => Pill(r.deductionType, color: tagError, dense: true), width: 165),
                                  SalaryTableCol('Month', (r) => Text(r.deductionMonth, style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 96),
                                  SalaryTableCol('Amount', (r) => Text(m1(r.deductionAmount), style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: tagError)), width: 112, align: Alignment.centerRight),
                                  SalaryTableCol('Reason', (r) => Text(r.reason.isEmpty ? '—' : r.reason, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 170),
                                  SalaryTableCol('Approval', (r) => Pill(r.approvalStatus, color: payrollStatusColor(r.approvalStatus), dense: true), width: 108, align: Alignment.center),
                                  SalaryTableCol('Actions', (r) => deductionMenu(r, outlined: true), width: 80, align: Alignment.center),
                                ],
                              )
                            : PagedBlock<SalaryDeductionRow>(
                                items: filteredDeductions,
                                empty: const TableEmpty(icon: Icons.remove_circle_outline_rounded, title: 'No deductions found'),
                                itemBuilder: (_, r) => PanelCard(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(child: CodeText(r.deductionId)),
                                          Pill(r.approvalStatus, color: payrollStatusColor(r.approvalStatus), dense: true),
                                          deductionMenu(r),
                                        ],
                                      ),
                                      Text('${r.employeeName} (${r.employeeId})', style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 4,
                                        children: [
                                          Pill(r.deductionType, color: tagError, dense: true),
                                          Text('Month: ${r.deductionMonth}', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                                          Text(m1(r.deductionAmount), style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: tagError)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                        if (_assetRecoveries.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Approved Asset Damage Recovery Deductions',
                            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          const SizedBox(height: 8),
                          if (_tableView)
                            SalaryTableBlock<DamageFineRow>(
                              items: _assetRecoveries,
                              pageSize: 6,
                              empty: const TableEmpty(icon: Icons.build_circle_outlined, title: 'No approved asset recovery deductions'),
                              columns: [
                                SalaryTableCol('Recovery ID', (f) => CodeText(f.recoveryId.isNotEmpty ? f.recoveryId : f.damageId), width: 110),
                                SalaryTableCol('Employee Name', (f) => Text(f.employeeName, style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 155),
                                SalaryTableCol('Asset Damage ID', (f) => Text(f.damageId, style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 125),
                                SalaryTableCol('Total Approved Recovery', (f) => Text(m1(f.approvedRecoveryAmount), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 155, align: Alignment.centerRight),
                                SalaryTableCol('Amount Recovered', (f) => Text(m1(f.amountRecovered), style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 135, align: Alignment.centerRight),
                                SalaryTableCol('Remaining Balance', (f) => Text(m1(f.remainingBalance), style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: f.remainingBalance > 0 ? tagError : tagSuccess)), width: 140, align: Alignment.centerRight),
                                SalaryTableCol('Current Month Deduction', (f) => Text(m1(f.currentMonthDeduction), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 155, align: Alignment.centerRight),
                                SalaryTableCol('Recovery Method', (f) => Text(f.recoveryMethod, style: AppFonts.panel(size: 12, color: c.textSecondary)), width: 140),
                                SalaryTableCol('Recovery Status', (f) => Pill(f.recoveryStatus, color: payrollStatusColor(f.recoveryStatus), dense: true), width: 135),
                                SalaryTableCol(
                                  'Action',
                                  (f) => f.remainingBalance <= 0
                                      ? const Pill('Settled', color: tagSuccess, dense: true)
                                      : FilledButton(
                                          onPressed: canUpdate ? () => _deductAssetRecovery(f) : null,
                                          style: FilledButton.styleFrom(backgroundColor: _orange, foregroundColor: Colors.white),
                                          child: const Text('Deduct'),
                                        ),
                                  width: 110,
                                  align: Alignment.center,
                                ),
                              ],
                            )
                          else
                            for (final f in _assetRecoveries)
                              PanelCard(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          CodeText(f.recoveryId.isNotEmpty ? f.recoveryId : f.damageId),
                                          Text(f.employeeName, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
                                          Text(
                                            'Remaining: ${m1(f.remainingBalance)} · Monthly: ${m1(defaultInstallment(f))}',
                                            style: AppFonts.panel(size: 12, color: c.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (f.remainingBalance <= 0)
                                      const Pill('Settled', color: tagSuccess, dense: true)
                                    else
                                      FilledButton(
                                        onPressed: canUpdate ? () => _deductAssetRecovery(f) : null,
                                        style: FilledButton.styleFrom(backgroundColor: _orange, foregroundColor: Colors.white),
                                        child: const Text('Deduct'),
                                      ),
                                  ],
                                ),
                              ),
                        ],
                      ],
                    ),
                  ),
                  _SalaryTabBody(
                    header: header,
                    onRefresh: _load,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (canUpdate && _selectedPayrolls.isNotEmpty) ...[
                          PanelCard(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${_selectedPayrolls.length} selected',
                                    style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                                  ),
                                ),
                                TextButton(onPressed: () => setState(() => _selectedPayrolls.clear()), child: const Text('Clear')),
                                FilledButton(
                                  onPressed: _bulkRunning ? null : () => _bulkMarkPaid(filteredPayrolls),
                                  style: FilledButton.styleFrom(backgroundColor: tagSuccess, foregroundColor: Colors.white),
                                  child: const Text('Mark Paid'),
                                ),
                              ],
                            ),
                          ),
                        ],
                        _tableView
                            ? SalaryTableBlock<MonthlyPayrollRow>(
                                items: filteredPayrolls,
                                empty: const TableEmpty(icon: Icons.account_balance_wallet_outlined, title: 'No monthly payroll runs'),
                                onRowTap: (r) => _openPayslipView(payroll: r),
                                columns: [
                                  if (canUpdate)
                                    SalaryTableCol(
                                      '',
                                      (r) => r.payrollStatus == 'Paid'
                                          ? const SizedBox(width: 24)
                                          : Checkbox(
                                              value: _selectedPayrolls.contains(r.id),
                                              onChanged: (v) => setState(() {
                                                if (v == true) {
                                                  _selectedPayrolls.add(r.id);
                                                } else {
                                                  _selectedPayrolls.remove(r.id);
                                                }
                                              }),
                                            ),
                                      width: 48,
                                      align: Alignment.center,
                                    ),
                                  SalaryTableCol('Payroll ID', (r) => CodeText(r.payrollId), width: 100),
                                  SalaryTableCol('Employee', (r) => empCell(r.employeeName, r.employeeId, r.designation), width: 180),
                                  SalaryTableCol('Month', (r) => Text(r.payrollMonth, style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 92),
                                  SalaryTableCol('Att (P/W)', (r) => Text('${r.presentDays} / ${r.totalWorkingDays}', style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 96, align: Alignment.center),
                                  SalaryTableCol('Gross Salary', (r) => Text(m1(r.grossSalary), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 110, align: Alignment.centerRight),
                                  SalaryTableCol('Inc + OT', (r) => Text(m1(r.totalIncentives + r.overtimeAmount), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 104, align: Alignment.centerRight),
                                  SalaryTableCol('Deductions', (r) => Text(m1(r.totalDeductions), style: AppFonts.panel(size: 12.5, color: tagError)), width: 104, align: Alignment.centerRight),
                                  SalaryTableCol('Net Salary', (r) => Text(m1(r.netSalary), style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: tagSuccess)), width: 114, align: Alignment.centerRight),
                                  SalaryTableCol('Status', (r) => Pill(r.payrollStatus, color: payrollStatusColor(r.payrollStatus), dense: true), width: 124, align: Alignment.center),
                                  SalaryTableCol('Actions', (r) => payrollMenu(r, outlined: true), width: 80, align: Alignment.center),
                                ],
                              )
                            : PagedBlock<MonthlyPayrollRow>(
                                items: filteredPayrolls,
                                empty: const TableEmpty(icon: Icons.account_balance_wallet_outlined, title: 'No monthly payroll runs'),
                                itemBuilder: (_, r) {
                                  final checked = _selectedPayrolls.contains(r.id);
                                  return PanelCard(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (canUpdate && r.payrollStatus != 'Paid')
                                              Checkbox(
                                                value: checked,
                                                onChanged: (v) => setState(() {
                                                  if (v == true) {
                                                    _selectedPayrolls.add(r.id);
                                                  } else {
                                                    _selectedPayrolls.remove(r.id);
                                                  }
                                                }),
                                              ),
                                            Expanded(child: CodeText(r.payrollId)),
                                            Pill(r.payrollStatus, color: payrollStatusColor(r.payrollStatus), dense: true),
                                            payrollMenu(r),
                                          ],
                                        ),
                                        Text('${r.employeeName} (${r.employeeId})', style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                                        if (r.designation.isNotEmpty) Text(r.designation, style: AppFonts.panel(size: 12, color: c.textMuted)),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 14,
                                          runSpacing: 4,
                                          children: [
                                            Text('Month: ${r.payrollMonth}', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                                            Text('P/W: ${r.presentDays}/${r.totalWorkingDays}', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                                            Text('Gross: ${m1(r.grossSalary)}', style: AppFonts.panel(size: 12, color: c.textSecondary)),
                                            Text('Ded: ${m1(r.totalDeductions)}', style: AppFonts.panel(size: 12, color: tagError)),
                                            Text('Net: ${m1(r.netSalary)}', style: AppFonts.panel(size: 13, weight: FontWeight.w800, color: tagSuccess)),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ],
                    ),
                  ),
                  _SalaryTabBody(
                    header: header,
                    onRefresh: _load,
                    child: _tableView
                        ? SalaryTableBlock<PayslipRow>(
                            items: filteredPayslips,
                            empty: const TableEmpty(icon: Icons.picture_as_pdf_outlined, title: 'No payslips generated yet'),
                            columns: [
                              SalaryTableCol('Payslip ID', (s) => CodeText(s.payslipId), width: 100),
                              SalaryTableCol('Employee', (s) => empCell(s.employeeName, s.employeeId), width: 170),
                              SalaryTableCol('Month', (s) => Text(s.payrollMonth, style: AppFonts.panel(size: 12.5, color: c.textSecondary)), width: 92),
                              SalaryTableCol('Basic', (s) => Text(m1(s.basicSalary), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 98, align: Alignment.centerRight),
                              SalaryTableCol('Allowances', (s) => Text(m1(s.allowances), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 102, align: Alignment.centerRight),
                              SalaryTableCol('Incentives', (s) => Text(m1(s.incentives), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 100, align: Alignment.centerRight),
                              SalaryTableCol('Gross', (s) => Text(m1(s.grossSalary), style: AppFonts.panel(size: 12.5, color: c.textPrimary)), width: 102, align: Alignment.centerRight),
                              SalaryTableCol('Deductions', (s) => Text(m1(s.deductions), style: AppFonts.panel(size: 12.5, color: tagError)), width: 104, align: Alignment.centerRight),
                              SalaryTableCol('Net Salary', (s) => Text(m1(s.netSalary), style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: tagSuccess)), width: 110, align: Alignment.centerRight),
                              SalaryTableCol('Status', (s) => Pill(s.paymentStatus, color: payrollStatusColor(s.paymentStatus), dense: true), width: 96, align: Alignment.center),
                              SalaryTableCol('Generated', (s) => Text(formatPayslipDisplayDate(s.generatedDate), style: AppFonts.panel(size: 12, color: c.textSecondary)), width: 108),
                              SalaryTableCol('Payslip PDF', pdfBtn, width: 104, align: Alignment.center),
                            ],
                          )
                        : PagedBlock<PayslipRow>(
                            items: filteredPayslips,
                            empty: const TableEmpty(icon: Icons.picture_as_pdf_outlined, title: 'No payslips generated yet'),
                            itemBuilder: (_, s) => PanelCard(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            CodeText(s.payslipId),
                                            const SizedBox(width: 8),
                                            Pill(s.paymentStatus, color: payrollStatusColor(s.paymentStatus), dense: true),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text('${s.employeeName} (${s.employeeId})', style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                                        Text(
                                          '${s.payrollMonth} · Net: ${m1(s.netSalary)}',
                                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: tagSuccess),
                                        ),
                                      ],
                                    ),
                                  ),
                                  pdfBtn(s),
                                ],
                              ),
                            ),
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _SalaryTabBody extends StatelessWidget {
  const _SalaryTabBody({required this.header, required this.onRefresh, required this.child});
  final List<Widget> header;
  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        children: [...header, const SizedBox(height: 12), child],
      ),
    );
  }
}
