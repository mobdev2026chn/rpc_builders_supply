import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../users/users_export.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'attendance_screen.dart' show findEmployee;
import 'hr_models.dart';
import 'hr_repository.dart';
import 'hr_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Payroll Processing: the live web's `E0e` (route erp/hr/payroll),
// GET /hr/payroll. Month + status filters, four KPI cards over the filtered
// rows, Run Monthly Payroll, Process Payroll, the table as cards with
// View Payslip / Edit Payroll / Delete Record and the inline status select.
// ═══════════════════════════════════════════════════════════════════════════

/// `M`: rows matching the status and month filters.
List<PayrollEntry> payrollFiltered(List<PayrollEntry> rows, {required String month, required String status}) => rows
    .where((r) => (status == 'All' || r.status == status) && (month == 'All' || r.month == month))
    .toList();

/// `te`: the KPI row of the payroll page over [rows] (already filtered).
class PayrollKpis {
  PayrollKpis(List<PayrollEntry> rows)
    : totalOutlay = _sum(rows),
      paidAmount = _sum(rows.where((r) => r.status == 'Paid')),
      pendingAmount = _sum(rows.where((r) => r.status == 'Pending Approval' || r.status == 'Approved')),
      count = rows.length;

  final num totalOutlay;
  final num paidAmount;
  final num pendingAmount;
  final int count;

  static num _sum(Iterable<PayrollEntry> rows) => rows.fold<num>(0, (s, r) => s + r.netPay);
}

/// `ie`: payroll pre-fill for a picked employee — basic and allowances from the
/// staff master, 4% deduction when basic exceeds ₹15,000, net = basic +
/// allowances − deductions (the current incentive is not added until a field
/// is edited, as on the web).
({num basic, num allowances, num deductions, num netPay}) payrollPrefill(Employee e) {
  final basic = e.salary;
  final allowances = e.allowances;
  final deductions = basic > 15000 ? (basic * 0.04).round() : 0;
  return (basic: basic, allowances: allowances, deductions: deductions, netPay: basic + allowances - deductions);
}

/// `ae`: net pay recomputed from the four amount fields.
num payrollNet(String basic, String allowances, String incentive, String deductions) =>
    jsNumber(basic) + jsNumber(allowances) + jsNumber(incentive) - jsNumber(deductions);

class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key});

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  String _month = 'All';
  String _status = 'All';
  List<PayrollEntry>? _rows;
  Object? _error;
  bool _fetching = false;

  String get _cycleMonth => _month == 'All' ? webDefaultMonth : _month;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// `useGetPayrollQuery(month === 'All' ? {} : {month})`.
  Future<void> _load() async {
    final month = _month;
    setState(() => _fetching = true);
    try {
      final rows = await HrRepository.of(context).payroll(month: month == 'All' ? null : month);
      if (!mounted || month != _month) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rows == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  void _setMonth(String m) {
    if (m == _month) return;
    setState(() => _month = m);
    _load();
  }

  List<PayrollEntry> get _visible => payrollFiltered(_rows ?? const [], month: _month, status: _status);

  Future<void> _runMonthly() async {
    final m = _cycleMonth;
    final yes = await confirmAction(
      context,
      title: 'Run Monthly Payroll ($m)',
      message:
          'Automatically compute monthly payroll for all registered active staff for $m? This incorporates basic '
          'salaries, approved incentive commissions, and statutory deductions.',
      confirmLabel: 'Run Payroll Cycle',
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).generateMonthlyPayroll(m);
      if (!mounted) return;
      showSnack(context, 'Monthly payroll generated for $m!');
      _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to generate month payroll');
    }
  }

  Future<void> _changeStatus(PayrollEntry r, String status) async {
    try {
      await HrRepository.of(context).updatePayrollStatus(
        r.id,
        status,
        paymentDetails: status == 'Paid'
            ? {'paymentMode': 'Bank Transfer', 'paymentDate': DateTime.now().toUtc().toIso8601String()}
            : const {},
      );
      if (!mounted) return;
      showSnack(context, 'Payroll status updated to "$status"');
      _load();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to update status');
    }
  }

  Future<void> _delete(PayrollEntry r) async {
    final name = str(r.raw, const ['employeeName']);
    final yes = await confirmAction(
      context,
      title: 'Delete Payroll Record',
      message: 'Delete payroll record of ${m1(r.raw['netPay'])} for "$name" (${str(r.raw, const ['month'])})?',
      confirmLabel: 'Delete Entry',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).deletePayroll(r.id);
      if (!mounted) return;
      showSnack(context, 'Payroll record for "$name" deleted.');
      _load();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to delete payroll record');
    }
  }

  Future<void> _openForm([PayrollEntry? r]) async {
    final saved = r == null
        ? await context.push<bool>('/staff/hr/payroll/new?month=${Uri.encodeQueryComponent(_cycleMonth)}')
        : await context.push<bool>('/staff/hr/payroll/${r.id}/edit', extra: r);
    if (saved == true) _load();
  }

  Future<void> _export(bool csv) async {
    final rows = _visible;
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    final saved = await saveTableExport<PayrollEntry>(
      csv: csv,
      fileBase: 'RPC_Payroll_${_month}_${exportStamp()}',
      columns: [
        ('Employee ID', (r) => r.employeeId),
        ('Employee Name', (r) => str(r.raw, const ['employeeName'])),
        ('Department', (r) => r.department),
        ('Month', (r) => r.month),
        ('Basic Pay (₹)', (r) => '${r.basic}'),
        ('Allowances (₹)', (r) => '${r.allowances}'),
        ('Incentives (₹)', (r) => '${r.incentive}'),
        ('Deductions (₹)', (r) => '${r.deductions}'),
        ('Net Pay (₹)', (r) => '${r.netPay}'),
        ('Status', (r) => str(r.raw, const ['status'])),
        ('Payment Mode', (r) => r.paymentMode),
      ],
      rows: rows,
    );
    if (saved && mounted) showSnack(context, 'Payroll exported as ${csv ? 'CSV' : 'Excel'}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    final canCreate = p.canCreate(ModuleKeys.hr, HrKeys.payroll);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.payroll);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.payroll);
    final rows = _rows;
    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.payroll,
      title: 'Payroll',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Payroll Processing')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            ExportMenuButton(onExport: _export),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                _load();
                showSnack(context, 'Payroll refreshed.');
              },
            ),
            if (canCreate)
              IconButton(
                tooltip: 'Run Monthly Payroll',
                icon: const Icon(Icons.bolt_rounded, color: Color(0xFF8B5CF6)),
                onPressed: _runMonthly,
              ),
          ],
        ),
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Process Payroll'),
              )
            : null,
        body: rows == null
            ? (_error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _load))
            : Builder(
                builder: (context) {
                  final visible = _visible;
                  final kpi = PayrollKpis(visible);
                  return PagedCardList<PayrollEntry>(
                    items: visible,
                    loading: _fetching,
                    onRefresh: _load,
                    header: [
                      Text(
                        'Attendance-driven salary calculation — basic, incentives (per the incentive rules) and '
                        'deductions, month by month.',
                        style: AppFonts.panel(size: 12.5, color: c.textMuted),
                      ),
                      ChipFilterBar(
                        options: webMonthOptions(rows.map((r) => r.month)),
                        selected: _month,
                        labelOf: (m) => m == 'All' ? 'All Months' : m,
                        onSelected: _setMonth,
                      ),
                      ChipFilterBar(
                        options: const ['All', ...payrollStatuses],
                        selected: _status,
                        labelOf: (s) => s == 'All' ? 'All Status' : s,
                        onSelected: (s) => setState(() => _status = s),
                      ),
                      StatGrid(
                        items: [
                          StatItem('Total Net Outlay', m1(kpi.totalOutlay), Icons.account_balance_wallet_outlined,
                              const Color(0xFF7C3AED), caption: 'Net Outlay'),
                          StatItem('Disbursed / Paid', m1(kpi.paidAmount), Icons.check_circle_outline_rounded,
                              c.success, caption: 'Completed'),
                          StatItem('Pending Disbursement', m1(kpi.pendingAmount), Icons.schedule_rounded, c.action,
                              caption: 'Awaiting'),
                          StatItem('Staff on Payroll', '${kpi.count}', Icons.groups_2_outlined, c.primary,
                              caption: 'Personnel'),
                        ],
                      ),
                    ],
                    empty: TableEmpty(
                      icon: Icons.payments_outlined,
                      title: 'No payroll records found',
                      message: _month == 'All'
                          ? 'Process payroll or run the monthly payroll cycle to get started.'
                          : 'No records for $_month.',
                    ),
                    itemBuilder: (context, r) => _PayrollCard(
                      entry: r,
                      onStatus: canUpdate ? (s) => _changeStatus(r, s) : null,
                      actions: [
                        SheetAction(Icons.receipt_long_outlined, 'View Payslip', () => showPayslip(context, r)),
                        if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Payroll', () => _openForm(r)),
                        if (canDelete)
                          SheetAction(
                            Icons.delete_outline_rounded,
                            'Delete Record',
                            () => _delete(r),
                            destructive: true,
                          ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// One row of the web table: Employee, Department, Month, Basic Pay,
/// Incentives, Deductions, Net Pay, Status, Actions.
class _PayrollCard extends StatelessWidget {
  const _PayrollCard({required this.entry, required this.actions, this.onStatus});
  final PayrollEntry entry;
  final List<SheetAction> actions;
  final ValueChanged<String>? onStatus;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = entry;
    final name = str(r.raw, const ['employeeName']);
    final month = str(r.raw, const ['month']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialAvatar(name: name.isEmpty ? 'E' : name, color: c.action, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(
                      r.employeeId.isEmpty ? '—' : r.employeeId,
                      style: AppFonts.mono(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Actions',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.more_vert_rounded),
                onPressed: () => showActionsSheet(context, title: name, actions: actions),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(r.department.isEmpty ? 'Operations' : r.department, color: c.action, dense: true),
              Pill(month.isEmpty ? '—' : month, color: const Color(0xFF2563EB), dense: true),
            ],
          ),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Basic Pay', m1(r.raw['basic']), valueColor: c.textSecondary),
              CardField(
                'Incentives',
                r.incentive > 0 ? '+${m1(r.incentive)}' : m1(0),
                valueColor: r.incentive > 0 ? const Color(0xFF16A34A) : c.textMuted,
                bold: r.incentive > 0,
              ),
              CardField(
                'Deductions',
                r.deductions > 0 ? '−${m1(r.deductions)}' : m1(0),
                valueColor: r.deductions > 0 ? const Color(0xFFDC2626) : c.textMuted,
                bold: r.deductions > 0,
              ),
              CardField('Net Pay', m1(r.raw['netPay']), bold: true),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: StatusMenuPill(
              value: str(r.raw, const ['status']),
              options: payrollStatuses,
              colorOf: payrollStatusColor,
              onChanged: onStatus,
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Payslip (web "View Payslip" drawer) as a bottom sheet
// ═══════════════════════════════════════════════════════════════════════════

Future<void> showPayslip(BuildContext context, PayrollEntry r) => showPanelSheet<void>(
  context,
  title: 'Salary Payslip — ${str(r.raw, const ['employeeName'])} (${str(r.raw, const ['month'])})',
  builder: (_) => PayslipView(entry: r),
);

class PayslipView extends StatelessWidget {
  const PayslipView({super.key, required this.entry});
  final PayrollEntry entry;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = entry;
    final status = str(r.raw, const ['status']);
    Widget cell(String label, Widget value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
        const SizedBox(height: 2),
        value,
      ],
    );
    Text strong(String v, {Color? color}) =>
        Text(v, style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: color ?? c.textPrimary));
    Widget line(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppFonts.panel(size: 13.5, color: c.textSecondary))),
          Text(value, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: color ?? c.textPrimary)),
        ],
      ),
    );
    Widget divider(String label) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Text(label, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted)),
          const SizedBox(width: 8),
          Expanded(child: Divider(color: c.borderSubtle)),
        ],
      ),
    );
    const green = Color(0xFF16A34A);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'RPC BUILDER SUPPLY',
          textAlign: TextAlign.center,
          style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
        ),
        Text(
          'Salary Statement for ${str(r.raw, const ['month'])}',
          textAlign: TextAlign.center,
          style: AppFonts.panel(size: 12, color: c.textMuted),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: cell('EMPLOYEE ID', strong(str(r.raw, const ['employeeId'])))),
                  Expanded(child: cell('EMPLOYEE NAME', strong(str(r.raw, const ['employeeName'])))),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: cell(
                      'DEPARTMENT',
                      strong(r.department.isEmpty ? 'Operations' : r.department, color: c.textSecondary),
                    ),
                  ),
                  Expanded(
                    child: cell(
                      'STATUS',
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Pill(status, color: payrollStatusColor(status), dense: true),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        divider('Earnings Breakdown'),
        line('Basic Salary', m1(r.raw['basic'])),
        line('Allowances (HRA / DA)', m1(r.allowances)),
        line('Incentives & Commissions', '+${m1(r.incentive)}', color: green),
        divider('Deductions'),
        line('Total Deductions (PF / TDS / Leave)', '−${m1(r.deductions)}', color: const Color(0xFFDC2626)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: green.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: green.withValues(alpha: 0.22)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'NET TAKE HOME PAY',
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: green),
                ),
              ),
              Text(m1(r.raw['netPay']), style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: green)),
            ],
          ),
        ),
        if (r.transactionRef.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text.rich(
            TextSpan(
              style: AppFonts.panel(size: 12, color: c.textMuted),
              children: [
                const TextSpan(text: 'Payment Ref / UTR: '),
                TextSpan(text: r.transactionRef, style: AppFonts.mono(size: 12, color: c.textPrimary)),
                TextSpan(text: ' via ${r.paymentMode}'),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Process / edit payroll entry (web modal) — POST /hr/payroll, PUT /hr/payroll/:id
// ═══════════════════════════════════════════════════════════════════════════

class PayrollFormScreen extends StatefulWidget {
  const PayrollFormScreen({super.key, this.initial, this.month, this.missingRecord = false});
  final PayrollEntry? initial;

  /// Month of a new entry: the page's month filter, or [webDefaultMonth].
  final String? month;
  final bool missingRecord;

  @override
  State<PayrollFormScreen> createState() => _PayrollFormScreenState();
}

class _PayrollFormScreenState extends State<PayrollFormScreen> {
  late final Json _row = widget.initial?.raw ?? const {};
  String _v(String key, String fallback) => widget.initial == null ? fallback : str(_row, [key]);

  // Defaults: the web's `$6`.
  late final _month = TextEditingController(
    text: widget.initial != null
        ? str(_row, const ['month'])
        : ((widget.month?.isNotEmpty ?? false) ? widget.month! : webDefaultMonth),
  );
  late final _basic = TextEditingController(text: _v('basic', '30000'));
  late final _allowances = TextEditingController(text: _v('allowances', '0'));
  late final _incentive = TextEditingController(text: _v('incentive', '0'));
  late final _deductions = TextEditingController(text: _v('deductions', '1500'));
  late final _ref = TextEditingController(text: _v('transactionRef', ''));
  late num _net = widget.initial == null ? 28500 : numOr(_row, const ['netPay']);
  late String _status = _v('status', 'Pending Approval');
  late String _mode = _v('paymentMode', 'Bank Transfer');
  List<Employee>? _staff;
  Object? _staffError;
  Employee? _employee;
  bool _saving = false;

  /// `!g.basic` is only true for an empty field or a numeric 0 set by the
  /// employee pre-fill (a typed "0" is a truthy string on the web).
  bool _basicIsPrefilledZero = false;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (!widget.missingRecord) WidgetsBinding.instance.addPostFrameCallback((_) => _loadStaff());
  }

  @override
  void dispose() {
    for (final c in [_month, _basic, _allowances, _incentive, _deductions, _ref]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadStaff() async {
    setState(() => _staffError = null);
    try {
      final list = await HrRepository.of(context).employees();
      if (!mounted) return;
      setState(() {
        _staff = list;
        if (_editing) _employee ??= findEmployee(list, _row);
      });
    } catch (e) {
      if (mounted) setState(() => _staffError = e);
    }
  }

  void _select(Employee e) {
    final f = payrollPrefill(e);
    setState(() {
      _employee = e;
      _basic.text = amountText(f.basic);
      _allowances.text = amountText(f.allowances);
      _deductions.text = amountText(f.deductions);
      _net = f.netPay;
      _basicIsPrefilledZero = f.basic == 0;
    });
  }

  void _recompute() => setState(() {
    _net = payrollNet(_basic.text, _allowances.text, _incentive.text, _deductions.text);
  });

  Future<void> _submit() async {
    final e = _employee;
    final employeeId = e?.effectiveEmployeeId ?? str(_row, const ['employeeId']);
    final employeeName = e?.name ?? str(_row, const ['employeeName']);
    if (employeeId.isEmpty || employeeName.isEmpty) {
      showSnack(context, 'Please select an employee.');
      return;
    }
    if (_basic.text.trim().isEmpty || _basicIsPrefilledZero) {
      showSnack(context, 'Basic salary is required.');
      return;
    }
    final repo = HrRepository.of(context);
    final body = <String, dynamic>{
      if (e != null) 'employee': e.id else if (idOf(_row['employee']).isNotEmpty) 'employee': idOf(_row['employee']),
      'employeeId': employeeId,
      'employeeName': employeeName,
      'department': e == null ? str(_row, const ['department']) : (e.department.isEmpty ? 'Operations' : e.department),
      'designation': e == null ? str(_row, const ['designation']) : (e.designation.isEmpty ? 'Staff' : e.designation),
      'month': _month.text,
      'basic': jsNumber(_basic.text),
      'allowances': jsNumber(_allowances.text),
      'incentive': jsNumber(_incentive.text),
      'deductions': jsNumber(_deductions.text),
      'netPay': _net,
      'status': _status,
      'paymentMode': _mode,
      'transactionRef': _ref.text,
      'notes': _editing ? str(_row, const ['notes']) : '',
    };
    setState(() => _saving = true);
    try {
      if (_editing) {
        await repo.updatePayroll(widget.initial!.id, {'id': widget.initial!.id, ...body});
      } else {
        await repo.createPayroll(body);
      }
      if (!mounted) return;
      showSnack(context, _editing ? 'Payroll record updated!' : 'Payroll entry processed!');
      Navigator.of(context).pop(true);
    } catch (err) {
      if (mounted) showWebError(context, err, 'Failed to process payroll');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final allowed = _editing
        ? p.canUpdate(ModuleKeys.hr, HrKeys.payroll)
        : p.canCreate(ModuleKeys.hr, HrKeys.payroll);
    const newTitle = 'Process Payroll Entry';
    if (widget.missingRecord || !allowed) {
      return Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(_editing ? 'Edit Payroll' : newTitle)),
          flexibleSpace: const AppBarSkyline(),
        ),
        body: MessageView(
          icon: widget.missingRecord ? Icons.refresh_rounded : Icons.lock_outline_rounded,
          title: widget.missingRecord ? 'Open this record from the payroll list' : 'Access restricted',
          message: widget.missingRecord ? null : 'Your role cannot process payroll.',
        ),
      );
    }
    Widget money(TextEditingController ctl, String label, {String? hint}) => PanelTextField(
      controller: ctl,
      label: label,
      hint: hint,
      icon: Icons.currency_rupee_rounded,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      onChanged: (_) {
        if (ctl == _basic) _basicIsPrefilledZero = false;
        _recompute();
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Payroll (${str(_row, const ['employeeName'])})' : newTitle)),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _editing ? 'Save Changes' : 'Process Payroll',
        loading: _saving,
        onPressed: _submit,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          FormSection(
            title: 'Payroll',
            icon: Icons.payments_outlined,
            children: [
              EmployeePickerField(
                employees: _staff,
                selected: _employee,
                loadError: _staffError,
                onRetry: _loadStaff,
                fallbackLabel: _editing ? str(_row, const ['employeeId']) : '',
                onChanged: _select,
              ),
              PanelTextField(
                controller: _month,
                label: 'Payroll Month *',
                hint: 'e.g. Aug 2026',
                icon: Icons.calendar_month_rounded,
              ),
              money(_basic, 'Basic Salary (₹) *', hint: 'Enter basic salary'),
              money(_allowances, 'Allowances (₹, HRA/DA)', hint: '0'),
              money(_incentive, 'Incentives & Bonuses (₹)', hint: '0'),
              money(_deductions, 'Deductions (PF, Tax, Leave, ₹)', hint: '0'),
              InputDecorator(
                decoration: const InputDecoration(labelText: 'Net Calculated Pay (₹)', enabled: false),
                child: Text(
                  amountText(_net),
                  style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: const Color(0xFF16A34A)),
                ),
              ),
              PanelDropdown<String>(
                label: 'Disbursement Status',
                value: _status,
                items: [...payrollStatuses, if (!payrollStatuses.contains(_status)) _status],
                icon: Icons.flag_outlined,
                onChanged: (v) => setState(() => _status = v ?? _status),
              ),
              PanelDropdown<String>(
                label: 'Payment Mode',
                value: _mode,
                items: [...payrollPaymentModes, if (!payrollPaymentModes.contains(_mode)) _mode],
                icon: Icons.account_balance_wallet_outlined,
                onChanged: (v) => setState(() => _mode = v ?? _mode),
              ),
              PanelTextField(
                controller: _ref,
                label: 'Transaction Reference / UTR (Optional)',
                hint: 'e.g. HDFC982371923',
                icon: Icons.receipt_outlined,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
