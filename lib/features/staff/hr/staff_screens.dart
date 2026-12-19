import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../users/users_export.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'hr_models.dart';
import 'hr_repository.dart';
import 'hr_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Staff Directory: the live web's `_0e` (route erp/hr/staff), GET /employees.
// Department filter, four KPI cards, the table as cards (10 a page), row menu
// Edit Employee / Delete Employee, bank-status toggle, Export, Add Employee.
// ═══════════════════════════════════════════════════════════════════════════

/// The KPI row of the staff page, over the loaded rows (`O` on the web).
class StaffKpis {
  StaffKpis(List<Employee> rows)
    : total = rows.length,
      sales = rows.where((e) => _isSales(e.department)).length,
      ops = rows.where((e) => !_isSales(e.department)).length,
      verified = rows.where((e) => e.bankVerified).length;

  final int total;
  final int sales;
  final int ops;
  final int verified;

  static bool _isSales(String d) => d == 'Sales' || d == 'Marketing';
}

/// `D`: the rows of the chosen department ("All" keeps everything).
List<Employee> staffForDepartment(List<Employee> rows, String department) =>
    department == 'All' ? rows : rows.where((e) => e.department == department).toList();

/// `m1(t.basicSalary || t.salary)`.
String staffSalaryText(Employee e) {
  final basic = e.raw['basicSalary'];
  final truthy = basic != null && basic != 0 && basic != '';
  return m1(truthy ? basic : e.raw['salary']);
}

class StaffListScreen extends StatefulWidget {
  const StaffListScreen({super.key});

  @override
  State<StaffListScreen> createState() => _StaffListScreenState();
}

class _StaffListScreenState extends State<StaffListScreen> {
  String _department = 'All';
  List<Employee>? _rows;
  Object? _error;
  bool _fetching = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// `useGetEmployeesQuery(dept === 'All' ? {} : {department})`.
  Future<void> _load() async {
    final dept = _department;
    setState(() => _fetching = true);
    try {
      final rows = await HrRepository.of(context).employees(department: dept == 'All' ? null : dept);
      if (!mounted || dept != _department) return;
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

  void _setDepartment(String d) {
    if (d == _department) return;
    setState(() => _department = d);
    _load();
  }

  List<Employee> get _visible => staffForDepartment(_rows ?? const [], _department);

  Future<void> _toggleBank(Employee e) async {
    try {
      await HrRepository.of(context).toggleBankStatus(e.id);
      if (!mounted) return;
      showSnack(context, 'Bank status updated for ${e.name}');
      _load();
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to update bank verification status');
    }
  }

  Future<void> _delete(Employee e) async {
    final yes = await confirmAction(
      context,
      title: 'Delete Staff Member',
      message:
          'Are you sure you want to delete "${e.name}" (${str(e.raw, const ['employeeId'])})? '
          'This action cannot be undone.',
      confirmLabel: 'Delete Employee',
      destructive: true,
    );
    if (!yes || !mounted) return;
    try {
      await HrRepository.of(context).deleteEmployee(e.id);
      if (!mounted) return;
      showSnack(context, 'Employee "${e.name}" deleted successfully.');
      _load();
    } catch (err) {
      if (mounted) showWebError(context, err, 'Failed to delete employee');
    }
  }

  Future<void> _openForm([Employee? e]) async {
    final saved = e == null
        ? await context.push<bool>('/staff/hr/staff/new')
        : await context.push<bool>('/staff/hr/staff/${e.id}/edit', extra: e);
    if (saved == true) _load();
  }

  Future<void> _export(bool csv) async {
    final rows = _visible;
    if (rows.isEmpty) {
      showSnack(context, 'No data to export');
      return;
    }
    final saved = await saveTableExport<Employee>(
      csv: csv,
      fileBase: 'RPC_Staff_Directory_${exportStamp()}',
      columns: [
        ('Employee ID', (r) => r.employeeId),
        ('Name', (r) => str(r.raw, const ['name'])),
        ('Designation', (r) => r.designation),
        ('Department', (r) => r.department),
        ('Joining Date', (r) => h1(r.raw['joiningDate'])),
        ('Mobile', (r) => r.mobile),
        ('Email', (r) => r.email),
        ('Bank Verified', (r) => r.bankVerified ? 'Verified' : 'Pending'),
        ('Basic Salary (₹)', (r) => '${r.salary}'),
        ('Target (₹)', (r) => '${r.target ?? 0}'),
        ('Incentive Rule', (r) => r.incentiveRule),
      ],
      rows: rows,
    );
    if (saved && mounted) showSnack(context, 'Staff directory exported as ${csv ? 'CSV' : 'Excel'}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = staffPermissions(context);
    final canCreate = p.canCreate(ModuleKeys.hr, HrKeys.staff);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.staff);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.staff);
    final rows = _rows;
    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.staff,
      title: 'Staff Directory',
      child: Scaffold(
        appBar: AppBar(
          title: const LiveTitle(Text('Staff Directory')),
flexibleSpace: const AppBarSkyline(),
          actions: [
            ExportMenuButton(onExport: _export),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                _load();
                showSnack(context, 'Staff directory refreshed.');
              },
            ),
          ],
        ),
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                backgroundColor: c.action,
                foregroundColor: Colors.white,
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Employee'),
              )
            : null,
        body: rows == null
            ? (_error == null ? const LoadingView() : MessageView.error(_error!, onRetry: _load))
            : Builder(
                builder: (context) {
                  final kpi = StaffKpis(rows);
                  return PagedCardList<Employee>(
                    items: _visible,
                    loading: _fetching,
                    onRefresh: _load,
                    header: [
                      Text(
                        'Employee master — designation, department, joining history, salary structure and incentive rules.',
                        style: AppFonts.panel(size: 12.5, color: c.textMuted),
                      ),
                      ChipFilterBar(
                        options: const ['All', ...hrDepartments],
                        selected: _department,
                        labelOf: (d) => d == 'All' ? 'All Departments' : d,
                        onSelected: _setDepartment,
                      ),
                      StatGrid(
                        items: [
                          StatItem('Total Staff', '${kpi.total}', Icons.groups_2_outlined, c.primary,
                              caption: 'Personnel'),
                          StatItem('Sales & Marketing', '${kpi.sales}', Icons.person_outline_rounded, c.action,
                              caption: 'Personnel'),
                          StatItem('Operations & Admin', '${kpi.ops}', Icons.apartment_rounded,
                              const Color(0xFF7C3AED), caption: 'Personnel'),
                          StatItem('Bank Verified', '${kpi.verified}', Icons.verified_outlined, c.success,
                              caption: 'Verified'),
                        ],
                      ),
                    ],
                    empty: TableEmpty(
                      icon: Icons.groups_2_outlined,
                      title: 'No staff members found',
                      message: _department == 'All'
                          ? 'Try adjusting filters or add a new employee.'
                          : 'No staff in $_department department.',
                    ),
                    itemBuilder: (context, e) => _StaffCard(
                      employee: e,
                      onBankChange: canUpdate ? () => _toggleBank(e) : null,
                      actions: [
                        if (canUpdate) SheetAction(Icons.edit_outlined, 'Edit Employee', () => _openForm(e)),
                        if (canDelete)
                          SheetAction(
                            Icons.delete_outline_rounded,
                            'Delete Employee',
                            () => _delete(e),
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

/// One row of the web table: Employee, Designation, Department, Joined,
/// Contact, Bank Status, Salary, Target, Incentive Rule, Actions.
class _StaffCard extends StatelessWidget {
  const _StaffCard({required this.employee, required this.actions, this.onBankChange});
  final Employee employee;
  final List<SheetAction> actions;
  final VoidCallback? onBankChange;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = employee;
    final name = str(e.raw, const ['name']);
    final phone = e.mobile;
    final target = e.target;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialAvatar(name: name.isEmpty ? 'E' : name, color: c.action, photo: e.photo, size: 40),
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
                      e.employeeId.isEmpty ? '—' : e.employeeId,
                      style: AppFonts.mono(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              if (actions.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 4), child: ViewOnlyLabel())
              else
                IconButton(
                  tooltip: 'Actions',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_vert_rounded),
                  onPressed: () => showActionsSheet(context, title: name, actions: actions),
                ),
            ],
          ),
          const SizedBox(height: 10),
          CardFieldGrid(
            children: [
              CardField('Designation', e.designation.isEmpty ? '—' : e.designation),
              Align(
                alignment: Alignment.centerLeft,
                child: Pill(e.department.isEmpty ? 'Operations' : e.department, color: c.action, dense: true),
              ),
              CardField('Joined', h1(e.raw['joiningDate'])),
              CardField('Salary', staffSalaryText(e), bold: true),
              CardField('Target', target == null ? '—' : m1(target),
                  valueColor: target == null ? c.textMuted : c.action),
              CardField('Incentive Rule', e.incentiveRule.isEmpty ? '—' : e.incentiveRule),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (phone.isEmpty)
                      Text('No phone', style: AppFonts.panel(size: 11.5, color: c.textMuted))
                    else
                      InkWell(
                        onTap: () => launchUrl(Uri.parse('tel:$phone')),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(RpcIcons.call, size: 13, color: const Color(0xFF16A34A)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                phone,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (e.email.isNotEmpty)
                      Row(
                        children: [
                          Icon(RpcIcons.mail, size: 13, color: const Color(0xFF0284C7)),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              e.email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.panel(size: 11.5, color: c.textMuted),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusMenuPill(
                value: e.bankVerified ? 'Verified' : 'Pending',
                options: const ['Verified', 'Pending'],
                colorOf: (s) => bankStatusColor(s == 'Verified'),
                onChanged: onBankChange == null ? null : (_) => onBankChange!(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Add / edit employee (web modal) — POST /employees, PUT /employees/:id
// ═══════════════════════════════════════════════════════════════════════════

/// Route entry: uses the passed employee or loads it by id.
class StaffFormScreen extends StatelessWidget {
  const StaffFormScreen({super.key, this.employeeId, this.initial});
  final String? employeeId;
  final Employee? initial;

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final editing = employeeId != null;
    final allowed = editing
        ? p.canUpdate(ModuleKeys.hr, HrKeys.staff)
        : p.canCreate(ModuleKeys.hr, HrKeys.staff);
    final title = editing ? 'Edit Employee' : 'Add New Employee';
    if (!allowed) {
      return Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: const MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'Access restricted',
          message: 'Your role cannot add or edit staff records.',
        ),
      );
    }
    if (!editing || initial != null) return _StaffForm(initial: initial);
    return AsyncBuilder<Employee>(
      load: () => HrRepository.of(context).employee(employeeId!),
      frame: (child) => Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (context, e, _) => _StaffForm(initial: e),
    );
  }
}

/// The body `M()` sends: the form state with the web's trims and fallbacks.
Json staffSaveBody({
  required String name,
  required String designation,
  required String department,
  required String mobile,
  required String email,
  required String joiningDate,
  required String salary,
  required String target,
  required String incentiveRule,
  required bool bankVerified,
  required String status,
  required Json bankDetails,
}) {
  final basic = jsNumber(salary);
  return {
    'name': name.trim(),
    if (email.trim().isNotEmpty) 'email': email.trim(),
    'mobile': mobile.trim(),
    'phone': mobile.trim(),
    'designation': designation.trim(),
    'role': designation.trim(),
    'department': department.isEmpty ? 'Operations' : department,
    'expertise': department.isEmpty ? 'Operations' : department,
    if (joiningDate.isNotEmpty) 'joiningDate': joiningDate,
    'salary': basic,
    'basicSalary': basic,
    'target': target.trim().isEmpty ? null : jsNumber(target),
    'incentiveRule': incentiveRule,
    'bankVerified': bankVerified,
    'status': status,
    'bankDetails': bankDetails,
  };
}

class _StaffForm extends StatefulWidget {
  const _StaffForm({this.initial});
  final Employee? initial;

  @override
  State<_StaffForm> createState() => _StaffFormState();
}

class _StaffFormState extends State<_StaffForm> {
  // Defaults: the web's `H6`.
  late final _name = TextEditingController(text: _s('name'));
  late final _designation = TextEditingController(text: widget.initial == null ? 'Sales Executive' : _s('designation'));
  late final _mobile = TextEditingController(text: _s('mobile'));
  late final _email = TextEditingController(text: _s('email'));
  late final _salary = TextEditingController(
    text: widget.initial == null ? '25000' : amountText(numOrNull(widget.initial!.raw, const ['basicSalary', 'salary'])),
  );
  late final _target = TextEditingController(text: amountText(numOrNull(widget.initial?.raw ?? const {}, const ['target'])));
  late final _rule = TextEditingController(text: widget.initial == null ? 'Lead Conversion' : _s('incentiveRule'));
  late final _bankName = TextEditingController(text: widget.initial?.bank('bankName') ?? '');
  late final _account = TextEditingController(text: widget.initial?.bank('accountNumber') ?? '');
  late final _ifsc = TextEditingController(text: widget.initial?.bank('ifscCode') ?? '');
  late final _pan = TextEditingController(text: widget.initial?.bank('panNumber') ?? '');
  late String _department = widget.initial == null ? 'Sales' : _s('department');
  late DateTime? _joining = widget.initial == null ? DateTime.now() : widget.initial!.joiningDate;
  late bool _verified = widget.initial?.bankVerified ?? true;
  List<PickedUpload> _photo = [];
  bool _saving = false;

  bool get _editing => widget.initial != null;

  String _s(String key) => widget.initial == null ? '' : str(widget.initial!.raw, [key]);

  @override
  void dispose() {
    for (final c in [_name, _designation, _mobile, _email, _salary, _target, _rule, _bankName, _account, _ifsc, _pan]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) {
      showSnack(context, 'Staff name is required.');
      return;
    }
    if (_mobile.text.trim().isEmpty) {
      showSnack(context, 'Mobile number is required.');
      return;
    }
    setState(() => _saving = true);
    final body = staffSaveBody(
      name: _name.text,
      designation: _designation.text,
      department: _department,
      mobile: _mobile.text,
      email: _email.text,
      joiningDate: _joining == null ? '' : dateKey(_joining!),
      salary: _salary.text,
      target: _target.text,
      incentiveRule: _rule.text,
      bankVerified: _verified,
      status: widget.initial?.status ?? 'Active',
      bankDetails: {
        'bankName': _bankName.text,
        'accountNumber': _account.text,
        'ifscCode': _ifsc.text,
        'panNumber': _pan.text,
        'aadhaarNumber': widget.initial?.bank('aadhaarNumber') ?? '',
      },
    );
    try {
      await HrRepository.of(
        context,
      ).saveEmployee(body, id: widget.initial?.id, photo: _photo.isEmpty ? null : _photo.first);
      if (!mounted) return;
      showSnack(context, _editing ? 'Employee profile updated!' : 'New employee registered!');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save employee');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.initial;
    final id = e == null ? '' : str(e.raw, const ['employeeId']);
    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_editing ? 'Edit Employee (${id.isEmpty ? 'Staff' : id})' : 'Add New Employee')),
flexibleSpace: const AppBarSkyline(),
      ),
      bottomNavigationBar: SubmitBar(
        label: _editing ? 'Save Changes' : 'Add Employee',
        loading: _saving,
        onPressed: _submit,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          FormSection(
            title: 'Basic Information',
            icon: Icons.badge_outlined,
            children: [
              PanelTextField(
                controller: _name,
                label: 'Full Name *',
                hint: 'Enter full name',
                icon: Icons.person_outline_rounded,
              ),
              PanelTextField(
                controller: _designation,
                label: 'Designation *',
                hint: 'Enter designation',
                icon: Icons.work_outline_rounded,
              ),
              PanelDropdown<String>(
                label: 'Department',
                value: _department,
                items: [...hrDepartments, if (_department.isNotEmpty && !hrDepartments.contains(_department)) _department],
                icon: Icons.apartment_rounded,
                onChanged: (v) => setState(() => _department = v ?? _department),
              ),
              TextFormField(
                controller: _mobile,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                decoration: const InputDecoration(
                  labelText: 'Mobile Number *',
                  hintText: 'Enter 10-digit mobile',
                  counterText: '',
                  prefixIcon: Icon(RpcIcons.call, size: 20),
                ),
              ),
              PanelTextField(
                controller: _email,
                label: 'Email Address',
                hint: 'Enter email address',
                icon: RpcIcons.mail,
                keyboardType: TextInputType.emailAddress,
              ),
              PanelDateField(
                label: 'Joining Date',
                value: _joining,
                firstDate: DateTime(1950),
                lastDate: DateTime(DateTime.now().year + 10),
                onChanged: (d) => setState(() => _joining = d),
              ),
              FilePickField(
                label: 'Profile Photo (Optional)',
                imagesOnly: true,
                multiple: false,
                picked: _photo,
                existingUrls: _photo.isEmpty && (e?.photo.isNotEmpty ?? false) ? [e!.photo] : const [],
                onPicked: (files) => setState(() => _photo = files),
              ),
            ],
          ),
          FormSection(
            title: 'Salary Structure & Targets',
            icon: Icons.payments_outlined,
            children: [
              PanelTextField(
                controller: _salary,
                label: 'Monthly Basic Salary (₹) *',
                hint: 'Enter monthly salary',
                icon: Icons.currency_rupee_rounded,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
              PanelTextField(
                controller: _target,
                label: 'Sales Target (₹, optional)',
                hint: 'Enter monthly target',
                icon: Icons.flag_outlined,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
              PanelTextField(
                controller: _rule,
                label: 'Incentive Rule Scheme',
                hint: 'Enter incentive rule',
                icon: Icons.emoji_events_outlined,
              ),
            ],
          ),
          FormSection(
            title: 'Bank & KYC Verification',
            icon: Icons.account_balance_outlined,
            children: [
              PanelTextField(
                controller: _bankName,
                label: 'Bank Name',
                hint: 'Enter bank name',
                icon: Icons.account_balance_outlined,
              ),
              PanelTextField(
                controller: _account,
                label: 'Account Number',
                hint: 'Enter account number',
                icon: Icons.numbers_rounded,
              ),
              TextFormField(
                controller: _ifsc,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [_UpperCase()],
                decoration: const InputDecoration(labelText: 'IFSC Code', hintText: 'Enter IFSC code'),
              ),
              TextFormField(
                controller: _pan,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [_UpperCase()],
                decoration: const InputDecoration(labelText: 'PAN Number', hintText: 'Enter PAN number'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _verified,
                onChanged: (v) => setState(() => _verified = v ?? false),
                title: const Text('Mark bank account & KYC details as Verified'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// IFSC / PAN inputs upper-case as you type, like the web's `toUpperCase()`.
class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
