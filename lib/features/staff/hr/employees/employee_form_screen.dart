import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/json.dart';
import '../../../../core/utils/uploads.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../crm/crm_records_widgets.dart' show openFileUrl;
import '../../staff_nav.dart';
import '../../users/users_repository.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'employee_locations.dart';
import 'employee_models.dart';
import 'employee_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Add / Edit Employee (web: hrmanagement/AddEmployee.jsx, routes
// erp/hr/employees/new and erp/hr/employees/:id/edit). Eight sections:
// Personal, Address, Employment, Experience, Education, Bank,
// Identification & Documents and Other Documents. Files upload as they are
// picked (POST /employees/upload); Save sends POST /employees or PUT
// /employees/:id, and a conversion from Interviews then marks the interview
// converted (PUT /interviews/:id).
// ═══════════════════════════════════════════════════════════════════════════

class EmployeeFormScreen extends StatefulWidget {
  const EmployeeFormScreen({super.key, this.employeeId, this.interviewPrefill});

  /// Null for a new employee.
  final String? employeeId;

  /// Interviews.jsx's `location.state`: `{fromInterview, interviewId?, candidate}`.
  final Json? interviewPrefill;

  @override
  State<EmployeeFormScreen> createState() => _EmployeeFormScreenState();
}

/// One upload field's state (antd's single-file fileList).
class _FileSlot {
  _FileSlot([this.file]);
  EmpFile? file;
  bool uploading = false;
  bool failed = false;
  String pendingName = '';
}

class _ExpRow {
  _ExpRow(Json v)
    : base = v,
      company = TextEditingController(text: str(v, const ['previousCompanyName'])),
      designation = TextEditingController(text: str(v, const ['previousDesignation'])),
      location = TextEditingController(text: str(v, const ['previousCompanyLocation'])),
      salary = TextEditingController(text: str(v, const ['lastDrawnSalary'])),
      reason = TextEditingController(text: str(v, const ['reasonForLeaving'])),
      responsibilities = TextEditingController(text: str(v, const ['jobResponsibilities'])),
      start = v['employmentStartDate'] is DateTime ? v['employmentStartDate'] as DateTime : null,
      end = v['employmentEndDate'] is DateTime ? v['employmentEndDate'] as DateTime : null,
      certificate = _FileSlot(v['experienceCertificate'] is EmpFile ? v['experienceCertificate'] as EmpFile : null);

  final Json base;
  final TextEditingController company, designation, location, salary, reason, responsibilities;
  DateTime? start, end;
  final _FileSlot certificate;

  Json values() => {
    ...base,
    'previousCompanyName': company.text.trim(),
    'previousDesignation': designation.text.trim(),
    'previousCompanyLocation': location.text.trim(),
    'lastDrawnSalary': parseAmount(salary.text),
    'employmentStartDate': start,
    'employmentEndDate': end,
    'experienceCertificate': certificate.file,
    'reasonForLeaving': reason.text.trim(),
    'jobResponsibilities': responsibilities.text.trim(),
  };

  void dispose() {
    for (final c in [company, designation, location, salary, reason, responsibilities]) {
      c.dispose();
    }
  }
}

class _EduRow {
  _EduRow(Json v)
    : base = v,
      qualification = str(v, const ['qualification']).isEmpty ? null : str(v, const ['qualification']),
      course = TextEditingController(text: str(v, const ['courseName'])),
      specialization = TextEditingController(text: str(v, const ['specialization'])),
      institution = TextEditingController(text: str(v, const ['institutionName'])),
      university = TextEditingController(text: str(v, const ['universityBoard'])),
      percentage = TextEditingController(text: str(v, const ['percentageCgpa'])),
      year = v['yearOfPassing'] is int ? v['yearOfPassing'] as int : null,
      certificate = _FileSlot(v['certificate'] is EmpFile ? v['certificate'] as EmpFile : null);

  final Json base;
  String? qualification;
  final TextEditingController course, specialization, institution, university, percentage;
  int? year;
  final _FileSlot certificate;

  Json values() {
    final pct = parseAmount(percentage.text);
    return {
      ...base,
      'qualification': qualification,
      'courseName': course.text.trim(),
      'specialization': specialization.text.trim(),
      'institutionName': institution.text.trim(),
      'universityBoard': university.text.trim(),
      'yearOfPassing': year,
      'percentageCgpa': pct?.clamp(0, 100),
      'certificate': certificate.file,
    };
  }

  void dispose() {
    for (final c in [course, specialization, institution, university, percentage]) {
      c.dispose();
    }
  }
}

class _DocRow {
  _DocRow(Json v)
    : name = TextEditingController(text: str(v, const ['documentName'])),
      number = TextEditingController(text: str(v, const ['documentNumber'])),
      file = _FileSlot(v['documentFile'] is EmpFile ? v['documentFile'] as EmpFile : null);

  final TextEditingController name, number;
  final _FileSlot file;

  Json values() => {'documentName': name.text.trim(), 'documentNumber': number.text.trim(), 'documentFile': file.file};

  void dispose() {
    name.dispose();
    number.dispose();
  }
}

class _EmployeeFormScreenState extends State<EmployeeFormScreen> {
  final _form = GlobalKey<FormState>();

  bool get _isEdit => widget.employeeId != null;

  /// `location.state?.fromInterview ? location.state : null`.
  Json? get _prefill => widget.interviewPrefill?['fromInterview'] == true ? widget.interviewPrefill : null;

  // ─── Loaded data ──────────────────────────────────────────────────────────

  bool _loading = true;
  Object? _loadError;
  Employee? _existing;
  List<Employee> _employees = const [];
  Json _settings = const {};
  List<Json> _roles = const [];
  List<Json> _incentives = const [];

  // ─── Form state ───────────────────────────────────────────────────────────

  final _ctrls = <String, TextEditingController>{};
  final _sel = <String, String?>{};
  final _dates = <String, DateTime?>{};
  final _docs = {for (final k in employeeDocumentKeys) k: _FileSlot()};
  final _experiences = <_ExpRow>[];
  final _educations = <_EduRow>[];
  final _otherDocs = <_DocRow>[];
  String _employeeId = '';
  String _photoUrl = '';
  String _photoKey = '';
  bool _photoUploading = false;
  int _uploading = 0;
  bool _saving = false;

  static const _textKeys = [
    'firstName',
    'lastName',
    'mobileNumber',
    'alternateMobileNumber',
    'emailAddress', //
    'emergencyContactName',
    'emergencyContactNumber',
    'addressLine1',
    'addressLine2',
    'city',
    'pincode',
    'salaryAmount',
    'providentFund',
    'employeeStateInsurance',
    'probationPeriod',
    'referralPersonName',
    'referralPhoneNumber',
    'socialMediaPlatform',
    'totalExperienceYears', 'totalExperienceMonths',
    'accountHolderName',
    'bankName',
    'accountNumber',
    'confirmAccountNumber',
    'ifscCode',
    'branchName',
    'upiId',
    'personalAccountHolderName',
    'personalBankName',
    'personalAccountNumber',
    'personalConfirmAccountNumber',
    'personalIfscCode',
    'personalBranchName',
    'personalUpiId',
    'aadhaarNumber',
    'panNumber',
  ];

  static const _selectKeys = [
    'gender',
    'bloodGroup',
    'maritalStatus',
    'country',
    'state',
    'district',
    'employeeType',
    'designation', //
    'role',
    'salaryType',
    'providentFundMode',
    'employeeStateInsuranceMode',
    'incentiveTemplateId',
    'reportingManager',
    'employmentStatus',
    'branch',
    'workShift',
    'employeeSource',
    'experienceType',
  ];

  static const _dateKeys = ['dateOfBirth', 'dateOfJoining', 'confirmationDate'];

  TextEditingController _t(String key) => _ctrls.putIfAbsent(key, TextEditingController.new);

  @override
  void initState() {
    super.initState();
    for (final k in _textKeys) {
      _t(k);
    }
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    for (final r in _experiences) {
      r.dispose();
    }
    for (final r in _educations) {
      r.dispose();
    }
    for (final r in _otherDocs) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final repo = HrRepository.of(context);
    final users = UsersRepository.of(context);
    final employeesF = repo.employees().then<List<Employee>?>(
      (v) => v,
      onError: (Object e) {
        if (mounted) showWebError(context, e, 'Could not load employees.');
        return null;
      },
    );
    final settingsF = repo.hrSettings().then<Json>((v) => v, onError: (_) => <String, dynamic>{});
    final rolesF = users.roles().then<List<Json>>((v) => [for (final r in v) r.raw], onError: (_) => <Json>[]);
    final incentivesF = repo.incentives().then<List<Json>>((v) => v, onError: (_) => <Json>[]);
    Future<String>? nextIdF;
    if (!_isEdit) {
      nextIdF = repo.nextEmployeeId().then<String>(
        (v) => v,
        onError: (Object e) {
          if (mounted) {
            showWebError(context, e, 'Employee ID preview is unavailable.');
          }
          return '';
        },
      );
    }
    Employee? existing;
    if (_isEdit) {
      try {
        existing = await repo.employee(widget.employeeId!);
      } catch (e) {
        if (!mounted) return;
        showWebError(context, e, 'Could not load employee details.');
        setState(() {
          _loadError = e;
          _loading = false;
        });
        return;
      }
    }
    final employees = await employeesF;
    final settings = await settingsF;
    final roles = await rolesF;
    final incentives = await incentivesF;
    final nextId = nextIdF == null ? '' : await nextIdF;
    if (!mounted) return;
    final values = existing != null
        ? employeeFormValues(existing.raw)
        : newEmployeeFormValues(
            employeeId: nextId,
            candidate: _prefill == null ? null : asJson(_prefill!['candidate']),
          );
    setState(() {
      _existing = existing;
      _employees = employees ?? const [];
      _settings = settings;
      _roles = roles;
      _incentives = incentives;
      _apply(values, existing);
      _loading = false;
    });
  }

  /// Fills the inputs from the web's form values.
  void _apply(Json v, Employee? existing) {
    _employeeId = str(v, const ['employeeId']);
    for (final k in _textKeys) {
      final x = v[k];
      _t(k).text = x == null ? '' : (x is num ? jsNum(x) : '$x');
    }
    for (final k in _selectKeys) {
      final x = v[k];
      _sel[k] = x == null || '$x'.isEmpty ? null : '$x';
    }
    for (final k in _dateKeys) {
      _dates[k] = v[k] is DateTime ? v[k] as DateTime : null;
    }
    for (final k in employeeDocumentKeys) {
      _docs[k] = _FileSlot(v[k] is EmpFile ? v[k] as EmpFile : null);
    }
    _experiences.addAll([for (final x in asJsonList(v['experiences'])) _ExpRow(x)]);
    _educations.addAll([for (final x in asJsonList(v['educations'])) _EduRow(x)]);
    _otherDocs.addAll([for (final x in asJsonList(v['otherDocuments'])) _DocRow(x)]);
    if (existing != null) {
      final photo = str(existing.raw, const ['profilePhoto']);
      _photoUrl = isDurableFileUrl(photo) ? photo : '';
      _photoKey = str(existing.raw, const ['profilePhotoKey', 'employeephotoKey', 'imageKey']);
    }
  }

  // ─── Uploads (uploadEmployeeFileRequest) ─────────────────────────────────

  Future<EmpFile?> _send(PickedUpload file) async {
    setState(() => _uploading++);
    try {
      final meta = await HrRepository.of(context).uploadEmployeeDocument(file);
      if (mounted) showSnack(context, '${meta.name} uploaded successfully.');
      return meta;
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Could not upload the selected file.');
      }
      return null;
    } finally {
      if (mounted) {
        setState(() => _uploading = _uploading > 0 ? _uploading - 1 : 0);
      }
    }
  }

  Future<void> _pickInto(_FileSlot slot) async {
    List<PickedUpload> files;
    try {
      files = await pickDocuments(extensions: employeeFileExtensions);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
      return;
    }
    if (files.isEmpty || !mounted) return;
    setState(() {
      slot.uploading = true;
      slot.failed = false;
      slot.pendingName = files.first.name;
    });
    final meta = await _send(files.first);
    if (!mounted) return;
    setState(() {
      slot.uploading = false;
      slot.file = meta;
      slot.failed = meta == null;
    });
  }

  /// `handlePhotoUpload`.
  Future<void> _pickPhoto() async {
    bool? camera;
    await showActionsSheet(
      context,
      title: 'Profile Photo',
      actions: [
        SheetAction(Icons.photo_library_outlined, 'Gallery', () => camera = false),
        SheetAction(Icons.photo_camera_outlined, 'Camera', () => camera = true),
      ],
    );
    if (camera == null || !mounted) return;
    List<PickedUpload> files;
    try {
      files = await pickImages(camera: camera!);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
      return;
    }
    if (files.isEmpty || !mounted) return;
    setState(() => _photoUploading = true);
    final meta = await _send(files.first);
    if (!mounted) return;
    setState(() {
      _photoUploading = false;
      if (meta != null) {
        _photoUrl = meta.url;
        _photoKey = meta.key;
      }
    });
  }

  // ─── Save (handleSubmit) ─────────────────────────────────────────────────

  num? _num(String key) => parseAmount(_t(key).text);

  /// The antd form's `values`: the fields shown now.
  Json _values() {
    String t(String k) => _t(k).text.trim();
    final source = _sel['employeeSource'];
    final experienced = _sel['experienceType'] == 'Experienced';
    return {
      'employeeId': _employeeId,
      for (final k in const [
        'firstName',
        'lastName',
        'mobileNumber',
        'alternateMobileNumber',
        'emailAddress', //
        'emergencyContactName',
        'emergencyContactNumber',
        'addressLine1',
        'addressLine2',
        'city',
        'pincode',
        'accountHolderName',
        'bankName',
        'accountNumber',
        'confirmAccountNumber',
        'ifscCode',
        'branchName',
        'upiId',
        'personalAccountHolderName',
        'personalBankName',
        'personalAccountNumber',
        'personalConfirmAccountNumber',
        'personalIfscCode',
        'personalBranchName',
        'personalUpiId',
        'aadhaarNumber',
        'panNumber',
      ])
        k: t(k),
      for (final k in _selectKeys) k: _sel[k],
      for (final k in _dateKeys) k: _dates[k],
      'salaryAmount': _num('salaryAmount'),
      'providentFund': _num('providentFund') ?? 0,
      'employeeStateInsurance': _num('employeeStateInsurance') ?? 0,
      'probationPeriod': _num('probationPeriod')?.clamp(0, 36),
      if (source == 'Referral') ...{
        'referralPersonName': t('referralPersonName'),
        'referralPhoneNumber': t('referralPhoneNumber'),
      },
      if (source == 'Social Media') 'socialMediaPlatform': t('socialMediaPlatform'),
      if (experienced) ...{
        'totalExperienceYears': _num('totalExperienceYears')?.clamp(0, 50),
        'totalExperienceMonths': _num('totalExperienceMonths')?.clamp(0, 11),
        'experiences': [for (final r in _experiences) r.values()],
      },
      'educations': [for (final r in _educations) r.values()],
      for (final k in employeeDocumentKeys) k: _docs[k]!.file,
      'otherDocuments': [for (final r in _otherDocs) r.values()],
    };
  }

  Iterable<_FileSlot> get _allSlots => [
    ..._docs.values,
    if (_sel['experienceType'] == 'Experienced') ..._experiences.map((r) => r.certificate),
    ..._educations.map((r) => r.certificate),
    ..._otherDocs.map((r) => r.file),
  ];

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      showSnack(context, 'Please complete all required highlighted fields.');
      return;
    }
    if (_uploading > 0) {
      showSnack(context, 'Wait for file uploads to finish before saving.');
      return;
    }
    if (_allSlots.any((s) => s.failed)) {
      showSnack(context, 'Remove or retry failed uploads before saving.');
      return;
    }
    if (_photoUrl.isEmpty) {
      showSnack(context, 'Please upload a profile photo.');
      return;
    }
    final values = _values();
    if (!hasRequiredEmployeeDocuments(values)) {
      showSnack(context, 'Upload valid files for all required employee documents before saving.');
      return;
    }
    final payload = buildEmployeePayload(
      values,
      employees: _employees,
      existingWorkLocation: _existing?.workLocation ?? '',
      photoUrl: _photoUrl,
      photoKey: _photoKey,
    );
    setState(() => _saving = true);
    final repo = HrRepository.of(context);
    try {
      if (_isEdit) {
        await repo.updateEmployee(widget.employeeId!, payload);
        if (!mounted) return;
        showSnack(context, 'Employee $_employeeId updated successfully.');
        context.pop(true);
        return;
      }
      final res = await repo.createEmployee(payload);
      final created = objectFrom(res, const ['employee']);
      final createdId = str(created, const ['employeeId']);
      final interviewId = str(_prefill ?? const {}, const ['interviewId']);
      if (interviewId.isNotEmpty) {
        try {
          await repo.updateInterview(interviewId, {
            'convertedToStaff': true,
            'convertedEmployeeId': createdId,
            'status': 'Selected',
          });
        } catch (e) {
          if (!mounted) return;
          final m = e is ApiException ? e.message.trim() : '';
          showSnack(
            context,
            'Employee $createdId was saved, but interview conversion failed: '
            '${m.isEmpty ? 'Please update the interview record manually.' : m}',
          );
          _toList();
          return;
        }
      }
      if (!mounted) return;
      showSnack(context, 'Employee $createdId created successfully.');
      _toList();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Could not save employee.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// `navigate('/admin/erp/hr/employees')`: back to the list it came from,
  /// or (from an interview conversion) to the employees list.
  void _toList() {
    if (_prefill != null) {
      context.pushReplacement('/staff/hr/employees');
    } else {
      context.pop(true);
    }
  }

  // ─── Build ───────────────────────────────────────────────────────────────

  String get _title {
    final e = _existing;
    if (!_isEdit || e == null) return 'Add Employee';
    return 'Edit Employee — ${e.firstName} ${e.lastName}';
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.hr,
      title: _title,
      child: Scaffold(
        appBar: AppBar(
          title: LiveTitle(Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          flexibleSpace: const AppBarSkyline(),
        ),
        bottomNavigationBar: _loading || _loadError != null
            ? null
            : SubmitBar(
                label: _isEdit ? 'Update Employee' : 'Save Employee',
                icon: Icons.save_outlined,
                loading: _saving,
                onPressed: _uploading > 0 ? null : _save,
                secondary: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _saving ? null : () => context.pop(),
                  child: const Text('Cancel'),
                ),
              ),
        body: _loading
            ? const LoadingView()
            : _loadError != null
            ? _backTo(
                context,
                _loadError is ApiException && (_loadError as ApiException).statusCode == 404
                    ? 'Employee not found.'
                    : (_loadError is ApiException && (_loadError as ApiException).message.trim().isNotEmpty
                          ? (_loadError as ApiException).message.trim()
                          : 'Could not load employee.'),
              )
            : Form(
                key: _form,
                onChanged: () => setState(() {}),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
                  children: [
                    _completionCard(context),
                    _personal(context),
                    _address(context),
                    _salary(context),
                    _experience(context),
                    _education(context),
                    _bank(context),
                    _identification(context),
                    _otherDocuments(context),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _backTo(BuildContext context, String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MessageView(icon: Icons.person_off_outlined, title: message),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => context.canPop() ? context.pop() : context.go('/staff/hr/employees'),
            child: const Text('Back to Employees'),
          ),
        ],
      ),
    ),
  );

  Widget _section(String title, String subtitle, IconData icon, List<Widget> children) => FormSection(
    title: title,
    icon: icon,
    children: [
      Text(subtitle, style: AppFonts.panel(size: 12, color: context.panel.textMuted)),
      ...children,
    ],
  );

  /// A select over [items]; the current value stays listed when it is not
  /// among them (the web select shows any stored value).
  Widget _select(
    String key,
    String label,
    List<String> items, {
    bool required = false,
    String? message,
    String? hint,
    String Function(String)? itemLabel,
    ValueChanged<String?>? onChanged,
  }) {
    final v = _sel[key];
    // Select values are unique; the stored value stays listed.
    final list = <String>{...items, ?v}.toList();
    return PanelDropdown<String>(
      label: label,
      value: v,
      items: list,
      hint: hint,
      required: required,
      requiredMessage: message,
      itemLabel: itemLabel,
      onChanged: (x) => setState(() {
        _sel[key] = x;
        onChanged?.call(x);
      }),
    );
  }

  Widget _labelledSelect(
    String key,
    String label,
    List<(String, String)> options, {
    bool required = false,
    String? message,
    String? hint,
  }) {
    final labels = {for (final o in options) o.$2: o.$1};
    return _select(
      key,
      label,
      [for (final o in options) o.$2],
      required: required,
      message: message,
      hint: hint,
      itemLabel: (v) => labels[v] ?? v,
    );
  }

  Widget _completionCard(BuildContext context) {
    final c = context.panel;
    final pct = computeEmployeeCompletionPercent(_values(), photoUrl: _photoUrl);
    final complete = pct == 100;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Form Completion',
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
                ),
              ),
              Text(
                '$pct/100%',
                style: AppFonts.panel(
                  size: 13.5,
                  weight: FontWeight.w700,
                  color: complete ? empGreen : c.action,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: pct / 100,
              minHeight: 6,
              backgroundColor: c.bgMuted,
              valueColor: AlwaysStoppedAnimation<Color>(complete ? empGreen : c.action),
            ),
          ),
        ],
      ),
    );
  }

  // ─── 1. Personal Information ─────────────────────────────────────────────

  Widget _personal(BuildContext context) {
    final c = context.panel;
    final now = DateTime.now();
    final fullName = '${_t('firstName').text} ${_t('lastName').text}'.trim();
    final source = _sel['employeeSource'];
    return _section(
      '1. Personal Information',
      'Basic identity, contact details, and emergency contact',
      Icons.person_outline_rounded,
      [
        InputDecorator(
          decoration: const InputDecoration(labelText: 'Employee ID *', prefixIcon: Icon(Icons.badge_outlined, size: 20)),
          child: Text(
            _employeeId.isEmpty ? 'Auto-generated Employee ID' : _employeeId,
            style: AppFonts.panel(
              size: 14.5,
              weight: FontWeight.w600,
              color: _employeeId.isEmpty ? c.textMuted : empOrange,
            ),
          ),
        ),
        FormField<String>(
          key: ValueKey('photo-$_photoUrl-$_photoUploading'),
          initialValue: _photoUrl,
          validator: (_) => _photoUrl.isEmpty ? 'Please upload a profile photo.' : null,
          builder: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Profile Photo *',
                style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  EmployeeAvatar(name: fullName, photo: _photoUrl, size: 40),
                  const SizedBox(width: 12),
                  Flexible(
                    child: OutlinedButton.icon(
                      onPressed: _photoUploading ? null : _pickPhoto,
                      icon: _photoUploading
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.upload_rounded, size: 18),
                      label: Text(
                        _photoUploading
                            ? 'Uploading Photo'
                            : _photoUrl.isNotEmpty
                            ? 'Change Photo'
                            : 'Upload Photo',
                      ),
                    ),
                  ),
                ],
              ),
              if (state.errorText != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(state.errorText!, style: AppFonts.panel(size: 12, color: c.danger)),
                ),
            ],
          ),
        ),
        _Text(
          _t('firstName'),
          'First Name',
          hint: 'Enter first name',
          required: 'Please enter first name',
          onChanged: (_) => setState(() {}),
        ),
        _Text(
          _t('lastName'),
          'Last Name',
          hint: 'Enter last name',
          onChanged: (_) => setState(() {}),
        ),
        _select('gender', 'Gender', employeeGenders, required: true, message: 'Select gender', hint: 'Select gender'),
        _DateField(
          label: 'Date of Birth',
          value: _dates['dateOfBirth'],
          requiredMessage: 'Select date of birth',
          firstDate: DateTime(1940),
          lastDate: DateTime(now.year, now.month, now.day),
          onChanged: (d) => setState(() => _dates['dateOfBirth'] = d),
        ),
        _select(
          'bloodGroup',
          'Blood Group',
          employeeBloodGroups,
          required: true,
          message: 'Please select blood group',
          hint: 'Select blood group',
        ),
        _Text(
          _t('mobileNumber'),
          'Mobile Number',
          hint: '10-digit mobile number',
          required: 'Please enter mobile number',
          keyboard: TextInputType.phone,
          formatters: _digits(10),
          validator: (v) => mobilePattern.hasMatch(v) ? null : 'Enter valid 10-digit mobile',
        ),
        _Text(
          _t('alternateMobileNumber'),
          'Alternate Mobile Number',
          hint: 'Alternate mobile',
          required: 'Please enter alternate mobile number',
          keyboard: TextInputType.phone,
          formatters: _digits(10),
          validator: (v) => mobilePattern.hasMatch(v) ? null : 'Enter valid 10-digit mobile',
        ),
        _Text(
          _t('emailAddress'),
          'Email Address',
          hint: 'employee@company.com',
          required: 'Please enter email address',
          keyboard: TextInputType.emailAddress,
          validator: (v) => isValidEmail(v) ? null : 'Enter a valid email',
        ),
        _select(
          'maritalStatus',
          'Marital Status',
          employeeMaritalStatuses,
          required: true,
          message: 'Please select marital status',
          hint: 'Select marital status',
        ),
        _Text(
          _t('emergencyContactName'),
          'Emergency Contact Name',
          hint: 'Emergency contact person',
          required: 'Please enter emergency contact name',
        ),
        _Text(
          _t('emergencyContactNumber'),
          'Emergency Contact Number',
          hint: 'Emergency phone number',
          required: 'Please enter emergency contact number',
          keyboard: TextInputType.phone,
          formatters: _digits(10),
          validator: (v) => mobilePattern.hasMatch(v) ? null : 'Enter valid 10-digit number',
        ),
        _select(
          'employeeSource',
          'Employee Source',
          employeeSources,
          required: true,
          message: 'Please select employee source',
          hint: 'Select employee source',
        ),
        if (source == 'Referral') ...[
          _Text(
            _t('referralPersonName'),
            'Person Name',
            hint: 'Referral person name',
            required: 'Please enter referral person name',
          ),
          _Text(
            _t('referralPhoneNumber'),
            'Phone Number',
            hint: '10-digit mobile number',
            required: 'Please enter referral phone number',
            keyboard: TextInputType.phone,
            formatters: _digits(10),
            validator: (v) => mobilePattern.hasMatch(v) ? null : 'Enter valid 10-digit number',
          ),
        ],
        if (source == 'Social Media')
          _Text(
            _t('socialMediaPlatform'),
            'Social Media',
            hint: 'e.g. LinkedIn, Instagram, Naukri',
            required: 'Please enter social media platform',
          ),
      ],
    );
  }

  // ─── 2. Address Information ──────────────────────────────────────────────

  Widget _address(BuildContext context) {
    final country = _sel['country'];
    final state = _sel['state'];
    final districts = country == 'India' && state != null
        ? stateCitiesMap[state] ?? const <String>[]
        : const <String>[];
    return _section('2. Address Information', 'Residential address and postal details', Icons.home_outlined, [
      _Text(_t('addressLine1'), 'Address Line 1', hint: 'Door no, street name', required: 'Please enter address line 1'),
      _Text(_t('addressLine2'), 'Address Line 2', hint: 'Area, landmark'),
      _select(
        'country',
        'Country',
        employeeCountries,
        required: true,
        message: 'Please select country',
        hint: 'Select country',
        onChanged: (_) {
          _sel['state'] = null;
          _sel['district'] = null;
        },
      ),
      _select(
        'state',
        'State',
        indianStates,
        required: true,
        message: 'Please select state',
        hint: 'Select state',
        onChanged: (_) => _sel['district'] = null,
      ),
      _select('district', 'District', districts, required: true, message: 'Please select district', hint: 'Select district'),
      _Text(_t('city'), 'City', hint: 'Enter city', required: 'Please enter city'),
      _Text(
        _t('pincode'),
        'Pincode',
        hint: '6-digit pincode',
        required: 'Please enter pincode',
        keyboard: TextInputType.number,
        formatters: _digits(6),
        validator: (v) => pincodePattern.hasMatch(v) ? null : 'Pincode must be 6 digits',
      ),
    ]);
  }

  // ─── 3. Salary Information ───────────────────────────────────────────────

  Widget _salary(BuildContext context) {
    final c = context.panel;
    final salaryType = _sel['salaryType'];
    final roles = roleOptionsFor(_roles, _sel['designation'], _existing?.role);
    final branches = branchOptions(asJsonList(_settings['branches']), _existing?.branch);
    final shifts = shiftOptions(formShifts(_settings), _existing?.field('workShift'));
    final incentiveOptions = incentiveTemplateOptions(_incentives, _sel['incentiveTemplateId']);
    final pfMode = _sel['providentFundMode'] ?? 'Percentage';
    final esiMode = _sel['employeeStateInsuranceMode'] ?? 'Percentage';

    Widget modeValueRow({
      required String title,
      required String modeKey,
      required String modeVal,
      required String valueKey,
      required String emptyMsg,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title *',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: PanelDropdown<String>(
                label: 'Type',
                value: modeVal,
                items: salaryDeductionModes,
                onChanged: (x) => setState(() => _sel[modeKey] = x ?? 'Percentage'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Text(
                _t(valueKey),
                modeVal == 'Percentage' ? 'Percentage (%)' : 'Amount (₹)',
                hint: '0',
                required: emptyMsg,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                formatters: _decimal,
                validator: (v) {
                  final n = num.tryParse(v);
                  if (n == null || n < 0) return 'Enter 0 or more';
                  if (modeVal == 'Percentage' && n > 100) return 'Max 100%';
                  return null;
                },
              ),
            ),
          ],
        ),
      ],
    );

    return _section(
      '3. Salary Information',
      'Role, designation, reporting structure, and work location',
      Icons.work_outline_rounded,
      [
        _select(
          'employeeType',
          'Employee Type',
          employeeTypes,
          required: true,
          message: 'Please select employee type',
          hint: 'Select employee type',
        ),
        _select(
          'designation',
          'Designation',
          employeeDesignations,
          required: true,
          message: 'Please select designation',
          hint: 'Select designation',
          onChanged: (_) => _sel['role'] = null,
        ),
        _select('role', 'Role', roles, required: true, message: 'Please select role', hint: 'Select role'),
        _select(
          'salaryType',
          'Salary Type',
          employeeSalaryTypes,
          required: true,
          message: 'Please select salary type',
          hint: 'Select salary type',
          onChanged: (val) {
            if (val == 'Hourly') {
              _t('providentFund').text = '0';
              _t('employeeStateInsurance').text = '0';
              _sel['incentiveTemplateId'] = null;
            }
          },
        ),
        _Text(
          _t('salaryAmount'),
          'Salary Amount',
          hint: 'Amount',
          required: 'Please enter salary amount',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          formatters: _decimal,
          onChanged: (_) => setState(() {}),
        ),
        if (salaryType != 'Hourly') ...[
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Annualized Salary (LPA) *'),
            isEmpty: false,
            child: Builder(
              builder: (context) {
                final text = annualizedSalaryText(_num('salaryAmount'), salaryType);
                return Text(
                  text.isEmpty ? 'Auto-calculated' : text,
                  style: AppFonts.panel(size: 14.5, color: text.isEmpty ? c.textMuted : c.textPrimary),
                );
              },
            ),
          ),
          modeValueRow(
            title: 'Provident Fund (PF)',
            modeKey: 'providentFundMode',
            modeVal: pfMode,
            valueKey: 'providentFund',
            emptyMsg: 'Please enter PF value',
          ),
          modeValueRow(
            title: 'Employee State Insurance (ESI)',
            modeKey: 'employeeStateInsuranceMode',
            modeVal: esiMode,
            valueKey: 'employeeStateInsurance',
            emptyMsg: 'Please enter ESI value',
          ),
          _labelledSelect(
            'incentiveTemplateId',
            'Incentives',
            incentiveOptions,
            required: true,
            message: 'Please select incentive template',
            hint: 'Select incentive template',
          ),
        ],
        _DateField(
          label: 'Date of Joining',
          value: _dates['dateOfJoining'],
          requiredMessage: 'Please select date of joining',
          enabled: _isEdit,
          onChanged: (d) => setState(() => _dates['dateOfJoining'] = d),
        ),
        _select(
          'employmentStatus',
          'Employment Status',
          employmentStatuses,
          required: true,
          message: 'Please select employment status',
          hint: 'Select status',
        ),
        _labelledSelect(
          'branch',
          'Branch',
          branches,
          required: true,
          message: 'Please select branch',
          hint: 'Select branch',
        ),
        _labelledSelect(
          'workShift',
          'Attendance Shift',
          shifts,
          required: true,
          message: 'Please select attendance shift',
          hint: 'Select shift',
        ),
        _Text(
          _t('probationPeriod'),
          'Probation Period (Months)',
          hint: 'e.g. 6',
          keyboard: TextInputType.number,
          formatters: _digits(2),
        ),
        _DateField(
          label: 'Confirmation Date',
          value: _dates['confirmationDate'],
          onChanged: (d) => setState(() => _dates['confirmationDate'] = d),
        ),
      ],
    );
  }

  // ─── 4. Experience Information ───────────────────────────────────────────

  Widget _experience(BuildContext context) {
    final experienced = _sel['experienceType'] == 'Experienced';
    return _section(
      '4. Experience Information',
      'Fresher or experienced with multiple previous employment records',
      Icons.work_history_outlined,
      [
        _select(
          'experienceType',
          'Experience Type',
          employeeExperienceTypes,
          required: true,
          message: 'Select experience type',
          hint: 'Select experience type',
          onChanged: (v) {
            if (v == 'Experienced' && _experiences.isEmpty) {
              _experiences.add(_ExpRow({}));
            }
          },
        ),
        if (experienced) ...[
          Text(
            'Total Experience (Years + Months) *',
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: context.panel.textSecondary),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Text(
                  _t('totalExperienceYears'),
                  'Years',
                  hint: 'Years',
                  required: 'Years',
                  keyboard: TextInputType.number,
                  formatters: _digits(2),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Text(
                  _t('totalExperienceMonths'),
                  'Months',
                  hint: 'Months',
                  required: 'Months',
                  keyboard: TextInputType.number,
                  formatters: _digits(2),
                ),
              ),
            ],
          ),
          for (var i = 0; i < _experiences.length; i++) _experienceCard(context, i),
          _AddButton(label: 'Add Previous Employment', onPressed: () => setState(() => _experiences.add(_ExpRow({})))),
        ],
      ],
    );
  }

  Widget _experienceCard(BuildContext context, int i) {
    final r = _experiences[i];
    return _RecordBox(
      key: ObjectKey(r),
      title: 'Previous Employment #${i + 1}',
      onRemove: _experiences.length > 1
          ? () => setState(() {
              _experiences.removeAt(i);
              r.dispose();
            })
          : null,
      children: [
        _Text(r.company, 'Previous Company Name', hint: 'Company name', required: 'Please enter company name'),
        _Text(r.designation, 'Previous Designation', hint: 'Designation', required: 'Please enter designation'),
        _Text(
          r.location,
          'Previous Company Location',
          hint: 'City / State',
          required: 'Please enter company location',
        ),
        _Text(
          r.salary,
          'Last Drawn Salary',
          hint: 'Monthly salary',
          required: 'Please enter last drawn salary',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          formatters: _decimal,
        ),
        _DateField(
          label: 'Employment Start Date',
          value: r.start,
          requiredMessage: 'Please select start date',
          onChanged: (d) => setState(() => r.start = d),
        ),
        _DateField(
          label: 'Employment End Date',
          value: r.end,
          requiredMessage: 'Please select end date',
          onChanged: (d) => setState(() => r.end = d),
        ),
        _UploadField(
          label: 'Experience Certificate',
          button: 'Upload Certificate',
          slot: r.certificate,
          requiredMessage: 'Please upload experience certificate',
          onPick: () => _pickInto(r.certificate),
          onRemove: () => setState(
            () => r.certificate
              ..file = null
              ..failed = false,
          ),
        ),
        _Text(
          r.reason,
          'Reason for Leaving',
          hint: 'Reason for leaving',
          required: 'Please enter reason for leaving',
          maxLines: 2,
        ),
        _Text(
          r.responsibilities,
          'Job Responsibilities',
          hint: 'Key responsibilities handled',
          required: 'Please enter job responsibilities',
          maxLines: 2,
        ),
      ],
    );
  }

  // ─── 5. Education Information ────────────────────────────────────────────

  Widget _education(BuildContext context) => _section(
    '5. Education Information',
    'Academic qualifications and certificates (multiple records supported)',
    Icons.school_outlined,
    [
      for (var i = 0; i < _educations.length; i++) _educationCard(context, i),
      _AddButton(label: 'Add Education Record', onPressed: () => setState(() => _educations.add(_EduRow({})))),
    ],
  );

  Widget _educationCard(BuildContext context, int i) {
    final r = _educations[i];
    final q = r.qualification;
    return _RecordBox(
      key: ObjectKey(r),
      title: 'Education Record #${i + 1}',
      onRemove: _educations.length > 1
          ? () => setState(() {
              _educations.removeAt(i);
              r.dispose();
            })
          : null,
      children: [
        PanelDropdown<String>(
          label: 'Qualification',
          value: q,
          items: q == null || employeeQualifications.contains(q)
              ? employeeQualifications
              : [...employeeQualifications, q],
          required: true,
          requiredMessage: 'Please select qualification',
          hint: 'Select qualification',
          onChanged: (v) => setState(() => r.qualification = v),
        ),
        _Text(r.course, 'Course / Degree Name', hint: 'e.g. B.Com, MBA, B.E.', required: 'Please enter course / degree name'),
        _Text(r.specialization, 'Specialization', hint: 'e.g. Finance, Civil', required: 'Please enter specialization'),
        _Text(r.institution, 'Institution Name', hint: 'College / School name', required: 'Please enter institution name'),
        _Text(r.university, 'University / Board', hint: 'University or board', required: 'Please enter university or board'),
        _YearField(
          label: 'Year of Passing',
          value: r.year,
          requiredMessage: 'Please select year of passing',
          onChanged: (y) => setState(() => r.year = y),
        ),
        _Text(
          r.percentage,
          'Percentage / CGPA',
          hint: 'e.g. 82.5 or 8.4',
          required: 'Please enter percentage / CGPA',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          formatters: _decimal,
          validator: (v) {
            final n = num.tryParse(v);
            if (n == null || n < 0 || n > 100) return 'Enter 0 to 100';
            return null;
          },
        ),
        _UploadField(
          label: 'Certificate',
          button: 'Upload Certificate',
          slot: r.certificate,
          requiredMessage: 'Please upload education certificate',
          onPick: () => _pickInto(r.certificate),
          onRemove: () => setState(
            () => r.certificate
              ..file = null
              ..failed = false,
          ),
        ),
      ],
    );
  }

  // ─── 6. Bank Information ─────────────────────────────────────────────────

  void _copyPersonalToSalaryBank() {
    const pairs = [
      ('personalAccountHolderName', 'accountHolderName'),
      ('personalBankName', 'bankName'),
      ('personalAccountNumber', 'accountNumber'),
      ('personalConfirmAccountNumber', 'confirmAccountNumber'),
      ('personalIfscCode', 'ifscCode'),
      ('personalBranchName', 'branchName'),
      ('personalUpiId', 'upiId'),
    ];
    final hasAny = pairs.any((p) => _t(p.$1).text.trim().isNotEmpty);
    if (!hasAny) {
      showSnack(context, 'Please enter Personal Account details first.');
      return;
    }
    setState(() {
      for (final (src, dst) in pairs) {
        _t(dst).text = _t(src).text;
      }
      if (_t('confirmAccountNumber').text.isEmpty) {
        _t('confirmAccountNumber').text = _t('accountNumber').text;
      }
    });
    showSnack(context, 'Copied Personal Account details to Salary Account.');
  }

  Widget _bank(BuildContext context) {
    final c = context.panel;
    Widget sub(String t) => Text(
      t,
      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
    );
    return _section(
      '6. Bank Information',
      'Salary account details are optional; personal account details are required',
      Icons.account_balance_outlined,
      [
        sub('Personal Account'),
        _Text(
          _t('personalAccountHolderName'),
          'Account Holder Name',
          hint: 'As per personal passbook',
          required: 'Enter account holder name',
        ),
        _Text(_t('personalBankName'), 'Bank Name', hint: 'e.g. ICICI Bank, Indian Bank', required: 'Enter bank name'),
        _Text(
          _t('personalAccountNumber'),
          'Account Number',
          hint: 'Enter personal account number',
          required: 'Enter personal account number',
          keyboard: TextInputType.number,
          formatters: _digits(16),
          validator: (v) => RegExp(r'^\d{8,16}$').hasMatch(v) ? null : 'Account number must be 8 to 16 digits',
        ),
        _Text(
          _t('personalConfirmAccountNumber'),
          'Confirm Account Number',
          hint: 'Re-enter personal account number',
          required: 'Confirm personal account number',
          keyboard: TextInputType.number,
          formatters: _digits(16),
          validator: (v) => accountNumbersMatch(_t('personalAccountNumber').text.trim(), v)
              ? null
              : 'Personal account numbers do not match',
        ),
        _Text(
          _t('personalIfscCode'),
          'IFSC Code',
          hint: 'e.g. ICIC0000128',
          required: 'Enter personal IFSC code',
          formatters: _upper(11),
          caps: true,
          validator: (v) => ifscPattern.hasMatch(v) ? null : 'Invalid IFSC format',
        ),
        _Text(
          _t('personalBranchName'),
          'Branch Name',
          hint: 'Personal bank branch name',
          required: 'Enter personal bank branch name',
        ),
        _Text(_t('personalUpiId'), 'UPI ID', hint: 'personal@upi', required: 'Enter personal UPI ID'),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            sub('Salary Account'),
            OutlinedButton.icon(
              onPressed: _copyPersonalToSalaryBank,
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Copy from Personal Account'),
            ),
          ],
        ),
        _Text(_t('accountHolderName'), 'Account Holder Name', hint: 'As per salary bank passbook'),
        _Text(_t('bankName'), 'Bank Name', hint: 'e.g. HDFC Bank, SBI'),
        _Text(
          _t('accountNumber'),
          'Account Number',
          hint: 'Enter salary account number',
          keyboard: TextInputType.number,
          formatters: _digits(16),
          validator: (v) => RegExp(r'^\d{8,16}$').hasMatch(v) ? null : 'Account number must be 8 to 16 digits',
        ),
        _Text(
          _t('confirmAccountNumber'),
          'Confirm Account Number',
          hint: 'Re-enter salary account number',
          keyboard: TextInputType.number,
          formatters: _digits(16),
          // The web runs this rule on an empty confirm too.
          validateEmpty: true,
          validator: (v) =>
              accountNumbersMatch(_t('accountNumber').text.trim(), v) ? null : 'Account numbers do not match',
        ),
        _Text(
          _t('ifscCode'),
          'IFSC Code',
          hint: 'e.g. HDFC0000128',
          formatters: _upper(11),
          caps: true,
          validator: (v) => ifscPattern.hasMatch(v) ? null : 'Invalid IFSC format',
        ),
        _Text(_t('branchName'), 'Branch Name', hint: 'Salary bank branch name'),
        _Text(_t('upiId'), 'UPI ID', hint: 'name@upi'),
      ],
    );
  }

  // ─── 7. Identification & Documents ───────────────────────────────────────

  Widget _identification(BuildContext context) {
    Widget doc(String key, String label, String button, {String? required}) {
      final slot = _docs[key]!;
      return _UploadField(
        label: label,
        button: button,
        slot: slot,
        requiredMessage: required,
        onPick: () => _pickInto(slot),
        onRemove: () => setState(
          () => slot
            ..file = null
            ..failed = false,
        ),
      );
    }

    return _section(
      '7. Identification & Documents',
      'KYC numbers and supporting employee documents',
      Icons.verified_user_outlined,
      [
        _Text(
          _t('aadhaarNumber'),
          'Aadhaar Number',
          hint: '12-digit Aadhaar number',
          required: 'Enter Aadhaar number',
          keyboard: TextInputType.number,
          formatters: _digits(12),
          validator: (v) => aadhaarPattern.hasMatch(v) ? null : 'Aadhaar must be 12 digits',
        ),
        _Text(
          _t('panNumber'),
          'PAN Number',
          hint: 'e.g. ABCDE1234F',
          required: 'Enter PAN number',
          formatters: _upper(10),
          caps: true,
          validator: (v) => panPattern.hasMatch(v) ? null : 'Invalid PAN format',
        ),
        doc('insuranceDocument', 'Insurance Document', 'Upload Insurance'),
        doc('aadhaarDocument', 'Aadhaar Document', 'Upload Aadhaar', required: 'Please upload Aadhaar document'),
        doc('panDocument', 'PAN Document', 'Upload PAN', required: 'Please upload PAN document'),
        doc('resume', 'Resume', 'Upload Resume', required: 'Please upload resume'),
        doc('offerLetter', 'Offer Letter', 'Upload Offer Letter', required: 'Please upload offer letter'),
        doc('appointmentLetter', 'Appointment Letter', 'Upload Appointment Letter'),
      ],
    );
  }

  // ─── 8. Other Documents ──────────────────────────────────────────────────

  Widget _otherDocuments(BuildContext context) => _section(
    '8. Other Documents',
    'Add multiple supporting documents such as Driving License, Relieving Letter, or Certificates',
    Icons.folder_open_outlined,
    [
      for (var i = 0; i < _otherDocs.length; i++)
        () {
          final r = _otherDocs[i];
          return _RecordBox(
            key: ObjectKey(r),
            title: 'Document #${i + 1}',
            onRemove: () => setState(() {
              _otherDocs.removeAt(i);
              r.dispose();
            }),
            children: [
              _Text(
                r.name,
                'Document Title',
                hint: 'e.g. Driving License, Relieving Letter',
              ),
              _Text(r.number, 'Reference / ID Number', hint: 'Optional reference or ID number'),
              _UploadField(
                label: 'Upload Document',
                button: 'Upload File',
                slot: r.file,
                onPick: () => _pickInto(r.file),
                onRemove: () => setState(
                  () => r.file
                    ..file = null
                    ..failed = false,
                ),
              ),
            ],
          );
        }(),
      _AddButton(label: 'Add Other Document', onPressed: () => setState(() => _otherDocs.add(_DocRow({})))),
    ],
  );
}

// ─── Inputs ────────────────────────────────────────────────────────────────

List<TextInputFormatter> _digits([int? max]) => [
  FilteringTextInputFormatter.digitsOnly,
  if (max != null) LengthLimitingTextInputFormatter(max),
];

final List<TextInputFormatter> _decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];

List<TextInputFormatter> _upper(int max) => [
  TextInputFormatter.withFunction(
    (oldValue, newValue) => newValue.copyWith(text: newValue.text.toUpperCase().replaceAll(' ', '')),
  ),
  LengthLimitingTextInputFormatter(max),
];

/// A text input with the web rule's own messages: [required] is the
/// message of the required rule (and marks the label with `*`).
class _Text extends StatelessWidget {
  const _Text(
    this.controller,
    this.label, {
    this.hint,
    this.required,
    this.validator,
    this.keyboard,
    this.formatters,
    this.maxLines = 1,
    this.onChanged,
    this.caps = false,
    this.validateEmpty = false,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? required;
  final String? Function(String value)? validator;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final bool caps;
  final bool validateEmpty;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: keyboard ?? (maxLines > 1 ? TextInputType.multiline : null),
    textCapitalization: caps ? TextCapitalization.characters : TextCapitalization.none,
    inputFormatters: formatters,
    maxLines: maxLines,
    onChanged: onChanged,
    textInputAction: maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
    decoration: InputDecoration(
      labelText: required != null ? '$label *' : label,
      hintText: hint,
      alignLabelWithHint: maxLines > 1,
    ),
    validator: (v) {
      final value = (v ?? '').trim();
      if (required != null && value.isEmpty) return required;
      if (value.isEmpty && !validateEmpty) return null;
      return validator?.call(value);
    },
  );
}

/// A date input with the web rule's message (PanelDateField's look).
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.requiredMessage,
    this.firstDate,
    this.lastDate,
    this.enabled = true,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final String? requiredMessage;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final text = value == null ? '' : Fmt.date(value!);
    return FormField<DateTime>(
      key: ValueKey('$label-$text-$enabled'),
      initialValue: value,
      validator: (_) => requiredMessage != null && value == null ? requiredMessage : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: !enabled
            ? null
            : () async {
                final first = firstDate ?? DateTime(now.year - 60);
                final last = lastDate ?? DateTime(now.year + 10);
                var initial = value ?? now;
                if (initial.isBefore(first)) initial = first;
                if (initial.isAfter(last)) initial = last;
                final d = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
                if (d != null) onChanged(d);
              },
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            enabled: enabled,
            labelText: requiredMessage != null ? '$label *' : label,
            prefixIcon: const Icon(Icons.event_outlined, size: 20),
            errorText: state.errorText,
            suffixIcon: enabled && value != null
                ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null))
                : null,
          ),
          child: Text(
            text,
            style: AppFonts.panel(
              size: 14.5,
              color: enabled ? context.panel.textPrimary : context.panel.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

/// The web's year picker (`picker="year"`).
class _YearField extends StatelessWidget {
  const _YearField({required this.label, required this.value, required this.onChanged, this.requiredMessage});

  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;
  final String? requiredMessage;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return FormField<int>(
      key: ValueKey('$label-$value'),
      initialValue: value,
      validator: (_) => requiredMessage != null && value == null ? requiredMessage : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final picked = await showDialog<int>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Select year'),
              content: SizedBox(
                width: 300,
                height: 320,
                child: YearPicker(
                  firstDate: DateTime(1950),
                  lastDate: DateTime(now.year + 10),
                  selectedDate: DateTime(value ?? now.year),
                  onChanged: (d) => Navigator.pop(ctx, d.year),
                ),
              ),
            ),
          );
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          isEmpty: value == null,
          decoration: InputDecoration(
            labelText: requiredMessage != null ? '$label *' : label,
            prefixIcon: const Icon(Icons.calendar_today_outlined, size: 20),
            errorText: state.errorText,
            suffixIcon: value != null
                ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null))
                : null,
          ),
          child: Text(value?.toString() ?? '', style: AppFonts.panel(size: 14.5, color: context.panel.textPrimary)),
        ),
      ),
    );
  }
}

/// A single-file upload (antd `Upload maxCount={1}`): the file with a link,
/// a spinner while it uploads, a failed state, and the upload button.
class _UploadField extends StatelessWidget {
  const _UploadField({
    required this.label,
    required this.button,
    required this.slot,
    required this.onPick,
    required this.onRemove,
    this.requiredMessage,
  });

  final String label;
  final String button;
  final _FileSlot slot;
  final VoidCallback onPick;
  final VoidCallback onRemove;
  final String? requiredMessage;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final file = slot.file;
    return FormField<EmpFile>(
      key: ValueKey('$label-${file?.uid}-${slot.failed}-${slot.uploading}'),
      initialValue: file,
      validator: (_) =>
          requiredMessage != null && file == null && !slot.failed && !slot.uploading ? requiredMessage : null,
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            requiredMessage != null ? '$label *' : label,
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: slot.uploading ? null : onPick,
            icon: const Icon(Icons.upload_rounded, size: 18),
            label: Text(button),
          ),
          if (slot.uploading || file != null || slot.failed) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
              decoration: BoxDecoration(
                color: slot.failed ? c.dangerLight : c.bgMuted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: slot.failed ? c.danger.withValues(alpha: 0.4) : c.borderSubtle),
              ),
              child: Row(
                children: [
                  if (slot.uploading)
                    const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    Icon(
                      slot.failed ? Icons.error_outline_rounded : Icons.attach_file_rounded,
                      size: 16,
                      color: slot.failed ? c.danger : c.textMuted,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: file != null && file.isDurable ? () => openFileUrl(context, file.url) : null,
                      child: Text(
                        slot.uploading || slot.failed ? slot.pendingName : file!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(
                          size: 12.5,
                          weight: FontWeight.w500,
                          color: slot.failed
                              ? c.danger
                              : (file?.isDurable ?? false)
                              ? c.info
                              : c.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  if (!slot.uploading)
                    IconButton(
                      tooltip: 'Remove file',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
                      onPressed: onRemove,
                    ),
                ],
              ),
            ),
          ],
          if (state.errorText != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 12),
              child: Text(state.errorText!, style: AppFonts.panel(size: 12, color: c.danger)),
            ),
        ],
      ),
    );
  }
}

/// A Form.List record card ("Previous Employment #1") with its Remove.
class _RecordBox extends StatelessWidget {
  const _RecordBox({super.key, required this.title, required this.children, this.onRemove});
  final String title;
  final List<Widget> children;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              if (onRemove != null)
                TextButton.icon(
                  onPressed: onRemove,
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Remove'),
                )
              else
                const SizedBox(height: 40),
            ],
          ),
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
        ],
      ),
    );
  }
}

/// The dashed "Add …" button under a Form.List.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: c.action,
        backgroundColor: c.actionSoft,
        side: BorderSide(color: c.actionBorder),
        minimumSize: const Size.fromHeight(42),
      ),
      icon: const Icon(Icons.add_rounded, size: 18),
      label: Text(label),
    );
  }
}
