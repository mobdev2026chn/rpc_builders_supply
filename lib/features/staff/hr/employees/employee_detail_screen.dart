import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../crm/crm_records_widgets.dart' show callNumber, openFileUrl, sendEmail;
import '../../staff_nav.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import 'employee_delete.dart';
import 'employee_extras_sheets.dart';
import 'employee_models.dart';
import 'employee_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Employee detail (web: hrmanagement/EmployeeDetail.jsx, route
// erp/hr/employees/:id). GET /employees/:id; tabs Personal & Address,
// Employment, Experience, Education, Bank Info, ID & Documents and Assets;
// Edit and Delete in the app bar.
// ═══════════════════════════════════════════════════════════════════════════

class EmployeeDetailScreen extends StatefulWidget {
  const EmployeeDetailScreen({super.key, required this.employeeId});
  final String employeeId;

  @override
  State<EmployeeDetailScreen> createState() => _EmployeeDetailScreenState();
}

class _EmployeeDetailScreenState extends State<EmployeeDetailScreen> {
  Employee? _employee;
  List<Employee> _employees = const [];
  Json _settings = const {};
  List<Json> _allocations = const [];
  List<Json> _returns = const [];
  List<Json> _damages = const [];
  List<Json> _salaryStructures = const [];
  List<Json> _incentives = const [];
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<T> _quiet<T>(Future<T> f, T fallback) async {
    try {
      return await f;
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final repo = HrRepository.of(context);
    try {
      final results = await Future.wait<Object>([
        repo.employee(widget.employeeId),
        _quiet<List<Employee>>(repo.employees(), const []),
        _quiet<Json>(repo.hrSettings(), const {}),
        _quiet<List<Json>>(repo.assetAllocations(), const []),
        _quiet<List<Json>>(repo.assetReturns(), const []),
        _quiet<List<Json>>(repo.assetDamagesFines(), const []),
        _quiet<List<Json>>(repo.salaryStructures(), const []),
        _quiet<List<Json>>(repo.incentives(), const []),
      ]);
      if (!mounted) return;
      setState(() {
        _employee = results[0] as Employee;
        _employees = results[1] as List<Employee>;
        _settings = results[2] as Json;
        _allocations = results[3] as List<Json>;
        _returns = results[4] as List<Json>;
        _damages = results[5] as List<Json>;
        _salaryStructures = results[6] as List<Json>;
        _incentives = results[7] as List<Json>;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _edit(Employee e) async {
    final saved = await context.push<bool>('/staff/hr/employees/${e.id}/edit');
    if (saved == true && mounted) _load();
  }

  /// The web's detail-page delete: no dependency check before the confirm;
  /// back to the list afterwards.
  Future<void> _delete(Employee e) async {
    final deleted = await confirmDeleteEmployee(context, record: e, employees: _employees);
    if (deleted && mounted) context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final e = _employee;
    if (e == null) {
      return RequireAccess(
        module: ModuleKeys.hr,
        title: 'Employee Details',
        child: Scaffold(
          appBar: AppBar(title: const LiveTitle(Text('Employee Details')), flexibleSpace: const AppBarSkyline()),
          body: _loading ? const LoadingView() : _notFound(context),
        ),
      );
    }
    final p = staffPermissions(context);
    final canUpdate = p.canUpdate(ModuleKeys.hr, HrKeys.staff);
    final canDelete = p.canDelete(ModuleKeys.hr, HrKeys.staff);
    final full = '${e.firstName} ${e.lastName}'.trim();
    const tabs = [
      (Icons.person_outline_rounded, 'Personal & Address'),
      (Icons.groups_2_outlined, 'Employment'),
      (Icons.work_history_outlined, 'Experience'),
      (Icons.menu_book_outlined, 'Education'),
      (Icons.account_balance_outlined, 'Bank Info'),
      (Icons.verified_user_outlined, 'ID & Documents'),
      (Icons.laptop_mac_outlined, 'Assets'),
      (Icons.emoji_events_outlined, 'Salary & Incentives'),
    ];
    final salaryStruct = resolveEmployeeSalaryStructure(e, _salaryStructures);
    final incentiveTpl = resolveEmployeeIncentiveTemplate(e, salaryStructure: salaryStruct, incentives: _incentives);
    return RequireAccess(
      module: ModuleKeys.hr,
      title: 'Employee Details',
      child: DefaultTabController(
        length: tabs.length,
        child: Scaffold(
          appBar: AppBar(
            title: LiveTitle(
              Text(full.isEmpty ? 'Employee Details' : full, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            flexibleSpace: const AppBarSkyline(),
            actions: [
              if (canUpdate)
                IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(e)),
              if (canDelete)
                IconButton(
                  tooltip: 'Delete',
                  icon: Icon(Icons.delete_outline_rounded, color: context.panel.danger),
                  onPressed: () => _delete(e),
                ),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                for (final t in tabs)
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [Icon(t.$1, size: 16), const SizedBox(width: 6), Text(t.$2)],
                    ),
                  ),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _tab([_PersonalTab(e: e)]),
              _tab([_EmploymentTab(e: e, settings: _settings)]),
              _tab([_ExperienceTab(e: e)]),
              _tab([_EducationTab(e: e)]),
              _tab([_BankTab(e: e)]),
              _tab([_DocumentsTab(e: e)]),
              _tab([_AssetsTab(clearance: AssetClearance(e.employeeId, _allocations, _returns, _damages))]),
              _tab([
                EmployeeSalaryIncentivesTab(
                  employee: e,
                  salaryStructure: salaryStruct,
                  incentiveTemplate: incentiveTpl,
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(List<Widget> children) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: children,
    ),
  );

  Widget _notFound(BuildContext context) {
    final err = _error;
    final m = err is ApiException ? err.message.trim() : '';
    final text = err == null
        ? 'Employee not found'
        : err is ApiException && err.statusCode == 404
        ? (m.isEmpty ? 'Employee not found' : m)
        : (m.isEmpty ? 'Could not load employee.' : m);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MessageView(icon: Icons.person_off_outlined, title: text),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              children: [
                if (err != null) OutlinedButton(onPressed: _load, child: const Text('Retry')),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: context.panel.action, foregroundColor: Colors.white),
                  onPressed: () => context.canPop() ? context.pop() : context.go('/staff/hr/employees'),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Back to Employees'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Shared detail pieces ───────────────────────────────────────────────────

String _dash(String v) => v.isEmpty ? '—' : v;

/// A titled detail table (the web's `cd-detail-table`).
class _DetailTable extends StatelessWidget {
  const _DetailTable({required this.title, required this.rows});
  final String title;
  final List<(String, Widget)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Text(
              title,
              style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
          for (var i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.borderSubtle)),
                color: i.isEven ? null : c.bgMuted.withValues(alpha: 0.5),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 128,
                    child: Text(
                      rows[i].$1,
                      style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: rows[i].$2),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A plain value cell.
Widget _v(BuildContext context, String value, {bool bold = false, Color? color}) => Text(
  _dash(value),
  style: AppFonts.panel(
    size: 13,
    weight: bold ? FontWeight.w600 : FontWeight.w500,
    color: color ?? context.panel.textPrimary,
  ),
);

/// A value with a muted line below (branch / shift details).
Widget _vSub(BuildContext context, String value, String? sub) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    _v(context, value),
    if (sub != null) Text(sub, style: AppFonts.panel(size: 12, color: context.panel.textMuted)),
  ],
);

/// A tapping value (tel / mailto).
Widget _link(BuildContext context, String value, VoidCallback onTap) => value.isEmpty
    ? _v(context, '')
    : InkWell(
        onTap: onTap,
        child: Text(
          value,
          style: AppFonts.panel(
            size: 13,
            weight: FontWeight.w500,
            color: context.panel.textPrimary,
          ).copyWith(decoration: TextDecoration.underline),
        ),
      );

Widget _tagCell(String label, Color color) => Align(
  alignment: Alignment.centerLeft,
  child: EmpTag(label, color: color),
);

/// `renderDocumentLink`: the file name as a link, else its name or
/// "Not uploaded".
Widget _docLink(BuildContext context, dynamic doc) {
  final f = EmpFile.forView(doc);
  final c = context.panel;
  if (f == null || f.url.isEmpty) {
    final name = f?.name ?? '';
    return Text(name.isEmpty ? 'Not uploaded' : name, style: AppFonts.panel(size: 12.5, color: c.textMuted));
  }
  return InkWell(
    onTap: () => openFileUrl(context, f.url),
    child: Text(
      f.name.isEmpty ? 'View document' : f.name,
      style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.info),
    ),
  );
}

/// A card of label: value lines (experience / education records).
class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.header, required this.lines});
  final Widget header;
  final List<(String, Widget)> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 8),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 8),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${l.$1}: ',
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  Expanded(child: l.$2),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

Widget _muted(BuildContext context, String v) =>
    Text(_dash(v), style: AppFonts.panel(size: 12.5, color: context.panel.textSecondary));

Widget _sectionTitle(BuildContext context, String title, [List<Widget> tags = const []]) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Wrap(
    spacing: 8,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        title,
        style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: context.panel.textPrimary),
      ),
      ...tags,
    ],
  ),
);

// ─── Personal & Address ─────────────────────────────────────────────────────

class _PersonalTab extends StatelessWidget {
  const _PersonalTab({required this.e});
  final Employee e;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final full = '${e.firstName} ${e.lastName}'.trim();
    final photo = isDurableFileUrl(e.profilePhoto) ? e.profilePhoto : '';
    final status = e.employmentStatus.isEmpty ? 'Active' : e.employmentStatus;
    final country = e.field('country');
    final pincode = e.field('pincode');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelCard(
          margin: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  InkWell(
                    onTap: photo.isEmpty ? null : () => openFileUrl(context, photo),
                    customBorder: const CircleBorder(),
                    child: EmployeeAvatar(name: full, photo: photo, size: 46),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          full.isEmpty ? 'Employee Details' : full,
                          style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Text(
                          '${e.field('designation')} · ${e.role}',
                          style: AppFonts.panel(size: 12.5, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  EmpTag(e.employeeId, color: empOrange),
                  EmployeeStatusTag(status),
                ],
              ),
            ],
          ),
        ),
        _DetailTable(
          title: 'Personal Information',
          rows: [
            ('Employee ID', _v(context, e.employeeId, bold: true, color: empOrange)),
            ('Full Name', _v(context, full, bold: true)),
            ('Gender', _v(context, e.field('gender'))),
            ('Date of Birth', _v(context, h1(e.raw['dateOfBirth']))),
            ('Blood Group', _v(context, e.field('bloodGroup'))),
            ('Marital Status', _v(context, e.field('maritalStatus'))),
            ('Mobile Number', _link(context, e.mobileNumber, () => callNumber(e.mobileNumber))),
            ('Alternate Mobile', _v(context, e.field('alternateMobileNumber'))),
            ('Email Address', _link(context, e.emailAddress, () => sendEmail(e.emailAddress))),
            ('Emergency Contact', _v(context, e.field('emergencyContactName'))),
            ('Emergency Number', _v(context, e.field('emergencyContactNumber'))),
            ('Profile Photo', _v(context, photo.isNotEmpty ? 'Uploaded' : 'Default Avatar')),
          ],
        ),
        _DetailTable(
          title: 'Address Information',
          rows: [
            ('Address Line 1', _v(context, e.field('addressLine1'))),
            ('Address Line 2', _v(context, e.field('addressLine2'))),
            ('City', _v(context, e.field('city'))),
            ('District', _v(context, e.field('district'))),
            ('State', _v(context, e.field('state'))),
            ('Country / Pincode', _v(context, '${_dash(country)} ${pincode.isNotEmpty ? '— $pincode' : ''}'.trim())),
          ],
        ),
      ],
    );
  }
}

// ─── Employment ──────────────────────────────────────────────────────────────

class _EmploymentTab extends StatelessWidget {
  const _EmploymentTab({required this.e, required this.settings});
  final Employee e;
  final Json settings;

  @override
  Widget build(BuildContext context) {
    final branchKey = e.branch.trim().toLowerCase();
    final branch = branchKey.isEmpty
        ? null
        : asJsonList(settings['branches']).where((b) {
            return str(b, const ['branchName']).toLowerCase() == branchKey ||
                str(b, const ['branchId']).toLowerCase() == branchKey;
          }).firstOrNull;
    final shiftKey = e.field('workShift').trim().toLowerCase();
    final shift = shiftKey.isEmpty
        ? null
        : asJsonList(settings['shiftSettings']).where((s) {
            return str(s, const ['shiftName']).toLowerCase() == shiftKey ||
                str(s, const ['shiftCode']).toLowerCase() == shiftKey ||
                str(s, const ['shiftId']).toLowerCase() == shiftKey;
          }).firstOrNull;
    String? branchSub;
    if (branch != null) {
      final addr = str(branch, const ['fullAddress']);
      final radius = numOrNull(branch, const ['allowedRadiusMeters']);
      branchSub =
          '${str(branch, const ['district'])}${addr.isNotEmpty ? ' • $addr' : ''} '
          '(${jsNum(radius == null || radius == 0 ? 250 : radius)}m radius)';
    }
    final shiftSub = shift == null
        ? null
        : '${str(shift, const ['startTime'])} – ${str(shift, const ['endTime'])} • Break '
              '${jsNum(numOr(shift, const ['breakDurationMins']))} mins';
    final status = e.employmentStatus;
    final source = e.field('employeeSource');
    final probation = e.raw['probationPeriod'];
    return _DetailTable(
      title: 'Employment Information',
      rows: [
        ('Employee Type', _tagCell(_dash(e.employeeType), empBlue)),
        ('Role', _v(context, e.role)),
        ('Designation', _v(context, e.field('designation'))),
        ('Reporting Manager', _v(context, str(e.raw, const ['reportingManagerName', 'reportingManager']))),
        ('Date of Joining', _v(context, h1(e.raw['dateOfJoining']))),
        ('Employment Status', _tagCell(_dash(status), employeeStatusColor(status))),
        ('Work Location', _v(context, e.workLocation)),
        ('Branch', _vSub(context, e.branch, branchSub)),
        ('Work Shift', _vSub(context, e.field('workShift'), shiftSub)),
        ('Employee Source', _v(context, source)),
        if (source == 'Referral') ...[
          ('Referral Person', _v(context, e.field('referralPersonName'))),
          ('Referral Phone', _v(context, e.field('referralPhoneNumber'))),
        ] else
          ('Social Media', _v(context, e.field('socialMediaPlatform'))),
        ('Probation Period', _v(context, probation == null || probation == '' ? '' : '$probation Month(s)')),
        ('Confirmation Date', _v(context, h1(e.raw['confirmationDate']))),
        ('Department', _v(context, e.department)),
      ],
    );
  }
}

// ─── Experience ──────────────────────────────────────────────────────────────

class _ExperienceTab extends StatelessWidget {
  const _ExperienceTab({required this.e});
  final Employee e;

  @override
  Widget build(BuildContext context) {
    final type = e.experienceType;
    final experienced = type == 'Experienced';
    final list = asJsonList(e.raw['experiences']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, 'Experience Information', [
          EmpTag(type.isEmpty ? 'Fresher' : type, color: experienced ? empPurple : empCyan),
          if (experienced)
            EmpTag(
              '${jsNum(numOr(e.raw, const ['totalExperienceYears']))} Yr(s) '
              '${jsNum(numOr(e.raw, const ['totalExperienceMonths']))} Mo(s)',
              color: empOrange,
            ),
        ]),
        if (type == 'Fresher' || list.isEmpty)
          _EmptyBox(
            type == 'Fresher' ? 'Fresher — No prior employment history' : 'No previous employment records added',
          )
        else
          for (final x in list)
            _RecordCard(
              header: Row(
                children: [
                  Expanded(
                    child: Text(
                      str(x, const ['previousCompanyName']),
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: context.panel.textPrimary),
                    ),
                  ),
                  if (str(x, const ['previousDesignation']).isNotEmpty)
                    EmpTag(str(x, const ['previousDesignation']), color: empBlue),
                ],
              ),
              lines: [
                ('Location', _muted(context, str(x, const ['previousCompanyLocation']))),
                (
                  'Duration',
                  _muted(context, '${h1(x['employmentStartDate'] ?? '')} to ${h1(x['employmentEndDate'] ?? '')}'),
                ),
                (
                  'Last Drawn Salary',
                  _muted(
                    context,
                    (numOrNull(x, const ['lastDrawnSalary']) ?? 0) == 0
                        ? ''
                        : Fmt.inr(numOrNull(x, const ['lastDrawnSalary'])),
                  ),
                ),
                ('Responsibilities', _muted(context, str(x, const ['jobResponsibilities']))),
                ('Reason for Leaving', _muted(context, str(x, const ['reasonForLeaving']))),
                ('Certificate', _docLink(context, x['experienceCertificate'])),
              ],
            ),
      ],
    );
  }
}

/// The web's antd `<Empty>` inside a tab.
class _EmptyBox extends StatelessWidget {
  const _EmptyBox(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          children: [
            Icon(Icons.inbox_outlined, size: 32, color: c.textSubtle),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 13, color: c.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Education ───────────────────────────────────────────────────────────────

class _EducationTab extends StatelessWidget {
  const _EducationTab({required this.e});
  final Employee e;

  @override
  Widget build(BuildContext context) {
    final list = asJsonList(e.raw['educations']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, 'Education Information'),
        if (list.isEmpty)
          const _EmptyBox('No education records')
        else
          for (final x in list)
            _RecordCard(
              header: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (str(x, const ['qualification']).isNotEmpty)
                    EmpTag(str(x, const ['qualification']), color: empOrange),
                  Text(
                    str(x, const ['courseName']),
                    style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: context.panel.textPrimary),
                  ),
                ],
              ),
              lines: [
                ('Specialization', _muted(context, str(x, const ['specialization']))),
                ('Institution', _muted(context, str(x, const ['institutionName']))),
                ('University / Board', _muted(context, str(x, const ['universityBoard']))),
                ('Year of Passing', _muted(context, str(x, const ['yearOfPassing']))),
                (
                  'Percentage / CGPA',
                  _muted(context, x['percentageCgpa'] == null ? '' : str(x, const ['percentageCgpa'], '')),
                ),
                ('Certificate', _docLink(context, x['certificate'])),
              ],
            ),
      ],
    );
  }
}

// ─── Bank Info ───────────────────────────────────────────────────────────────

class _BankTab extends StatelessWidget {
  const _BankTab({required this.e});
  final Employee e;

  @override
  Widget build(BuildContext context) {
    List<(String, Widget)> rows(String prefix) {
      String k(String key) => prefix.isEmpty ? key : '$prefix${key[0].toUpperCase()}${key.substring(1)}';
      return [
        ('Account Holder', _v(context, e.field(k('accountHolderName')))),
        ('Bank Name', _v(context, e.field(k('bankName')))),
        ('Account Number', _v(context, e.field(k('accountNumber')))),
        ('IFSC Code', _v(context, e.field(k('ifscCode')))),
        ('Branch Name', _v(context, e.field(k('branchName')))),
        ('UPI ID', _v(context, e.field(k('upiId')))),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DetailTable(title: 'Salary Account', rows: rows('')),
        _DetailTable(title: 'Personal Account', rows: rows('personal')),
      ],
    );
  }
}

// ─── ID & Documents ─────────────────────────────────────────────────────────

class _DocumentsTab extends StatelessWidget {
  const _DocumentsTab({required this.e});
  final Employee e;

  @override
  Widget build(BuildContext context) {
    final verified =
        (EmpFile.forView(e.raw['aadhaarDocument'])?.url ?? '').isNotEmpty &&
        (EmpFile.forView(e.raw['panDocument'])?.url ?? '').isNotEmpty;
    final others = asJsonList(e.raw['otherDocuments']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DetailTable(
          title: 'Identification & Documents',
          rows: [
            ('Aadhaar Number', _v(context, e.field('aadhaarNumber'))),
            ('PAN Number', _v(context, e.field('panNumber'))),
            ('KYC Status', _tagCell(verified ? 'Verified' : 'Pending', verified ? empGreen : empAmber)),
          ],
        ),
        _DocPill('Insurance Document', e.raw['insuranceDocument']),
        _DocPill('Aadhaar Document', e.raw['aadhaarDocument']),
        _DocPill('PAN Document', e.raw['panDocument']),
        _DocPill('Resume', e.raw['resume']),
        _DocPill('Offer Letter', e.raw['offerLetter']),
        _DocPill('Appointment Letter', e.raw['appointmentLetter']),
        for (var i = 0; i < others.length; i++)
          _DocPill(
            str(others[i], const ['documentName']).isNotEmpty
                ? '${str(others[i], const ['documentName'])}'
                      '${str(others[i], const ['documentNumber']).isNotEmpty ? ' (${str(others[i], const ['documentNumber'])})' : ''}'
                : 'Other Document #${i + 1}',
            others[i]['documentFile'] ?? others[i],
          ),
      ],
    );
  }
}

/// `renderDocPill`.
class _DocPill extends StatelessWidget {
  const _DocPill(this.label, this.doc);
  final String label;
  final dynamic doc;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final f = EmpFile.forView(doc);
    final url = f?.url ?? '';
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          if (url.isNotEmpty && f!.isImage)
            InkWell(
              onTap: () => openFileUrl(context, url),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: AppNetworkImage(url, width: 38, height: 38, fit: BoxFit.cover),
              ),
            )
          else
            Icon(Icons.description_outlined, size: 18, color: url.isNotEmpty ? empOrange : c.textSubtle),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 1),
                _docLink(context, doc),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (url.isNotEmpty) ...[
            const EmpTag('Uploaded', color: empGreen),
            TextButton(onPressed: () => openFileUrl(context, url), child: const Text('View')),
          ] else
            const EmpTag('Optional', color: empSlate),
        ],
      ),
    );
  }
}

// ─── Assets ──────────────────────────────────────────────────────────────────

class _AssetsTab extends StatelessWidget {
  const _AssetsTab({required this.clearance});
  final AssetClearance clearance;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = clearance;
    final cleared = a.isCleared;
    final tone = cleared ? c.success : c.warning;
    Widget tile(String label, String value, [Color? color]) => PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: color ?? c.textPrimary),
          ),
        ],
      ),
    );
    final damaged = a.damaged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tone.withValues(alpha: c.isDark ? 0.16 : 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tone.withValues(alpha: 0.35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(cleared ? Icons.check_circle_outline_rounded : Icons.warning_amber_rounded, color: tone, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Asset Clearance: ${cleared ? 'Cleared' : 'Pending Clearance'}',
                      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      cleared
                          ? 'All allocated company assets have been returned, verified, and any recovery dues are settled.'
                          : 'Active Assets: ${a.current.length} | Pending Returns: ${a.pendingReturns.length} | '
                                'Pending Recovery: ${Fmt.inr(a.pendingRecovery)}',
                      style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final w = (box.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final t in [
                  tile('Currently Allocated', '${a.current.length}'),
                  tile('Returned & Verified', '${a.returned.length}'),
                  tile('Pending Returns', '${a.pendingReturns.length}'),
                  tile('Pending Recovery', Fmt.inr(a.pendingRecovery), a.pendingRecovery > 0 ? empRed : empGreen),
                ])
                  SizedBox(width: w, child: t),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        _divider(context, 'Currently Allocated Assets (${a.current.length})'),
        if (a.current.isEmpty)
          const _EmptyBox('No currently allocated assets')
        else
          for (final r in a.current)
            _AssetRow(
              title: str(r, const ['assetName']),
              cells: [
                ('Allocation ID', str(r, const ['allocationId'])),
                ('Asset ID', str(r, const ['assetId'])),
                ('Category', str(r, const ['assetCategory'])),
                ('Serial No.', str(r, const ['serialNumber'])),
                ('Allocation Date', h1(r['allocationDate'])),
                ('Condition', str(r, const ['conditionAtAllocation'])),
              ],
            ),
        _divider(context, 'Previously Allocated & Returned Assets (${a.previous.length + a.returned.length})'),
        if (a.previousRows.isEmpty)
          const _EmptyBox('No previous / returned assets')
        else
          for (final r in a.previousRows)
            _AssetRow(
              title: str(r, const ['assetName']),
              trailing: () {
                final s = str(r, const ['verificationStatus', 'status']);
                final ok = str(r, const ['verificationStatus']) == 'Verified' || str(r, const ['status']) == 'Returned';
                return s.isEmpty ? null : EmpTag(s, color: ok ? empGreen : empAmber);
              }(),
              cells: [
                ('Ref ID', str(r, const ['returnId', 'allocationId'])),
                ('Asset ID', str(r, const ['assetId'])),
                ('Return Date', str(r, const ['returnDate']).isEmpty ? '—' : h1(r['returnDate'])),
                ('Condition', str(r, const ['returnCondition', 'conditionAtAllocation'])),
              ],
            ),
        _divider(context, 'Damaged Assets & Recovery History (${damaged.length + a.completedRecoveries})'),
        if (damaged.isEmpty)
          const _EmptyBox('No damaged assets or recovery records')
        else
          for (final d in damaged)
            () {
              final fine = a.fineOf(d);
              return _AssetRow(
                title: str(d, const ['assetName']),
                trailing: EmpTag(
                  fine == null ? 'No Fine' : str(fine, const ['recoveryStatus'], 'No Fine'),
                  color: empSlate,
                ),
                cells: [
                  ('Damage ID', str(d, const ['damageId'])),
                  ('Damage Type', str(d, const ['damageType'])),
                  ('Damage Date', h1(d['damageDate'])),
                  ('Responsibility', str(d, const ['employeeResponsibility'])),
                  ('Approved Recovery', Fmt.inr(fine == null ? 0 : numOr(fine, const ['approvedRecoveryAmount']))),
                  ('Recovered', Fmt.inr(fine == null ? 0 : numOr(fine, const ['amountRecovered']))),
                ],
              );
            }(),
      ],
    );
  }

  Widget _divider(BuildContext context, String text) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Row(
        children: [
          Flexible(
            flex: 4,
            child: Text(
              text,
              style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Divider(color: c.borderSubtle)),
        ],
      ),
    );
  }
}

class _AssetRow extends StatelessWidget {
  const _AssetRow({required this.title, required this.cells, this.trailing});
  final String title;
  final List<(String, String)> cells;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _dash(title),
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final w = (box.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final cell in cells)
                    SizedBox(
                      width: w,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cell.$1,
                            style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
                          ),
                          Text(
                            _dash(cell.$2),
                            style: AppFonts.panel(size: 13, weight: FontWeight.w500, color: c.textPrimary),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
