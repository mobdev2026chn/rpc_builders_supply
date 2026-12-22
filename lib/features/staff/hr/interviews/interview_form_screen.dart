import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/rpc_icons.dart';
import '../../../../core/utils/json.dart';
import '../../../../core/utils/uploads.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../staff_nav.dart';
import '../../users/users_repository.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'interview_models.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Add / Edit Candidate (web: hrmanagement/AddInterview.jsx, routes
// erp/hr/interviews/new and erp/hr/interviews/:id/edit).
// GET /interviews/next-id (add) or /interviews/:id (edit), /roles for the
// role select, POST /interviews/upload for the resume, then POST or PUT.
// ═══════════════════════════════════════════════════════════════════════════

const _orange = Color(0xFFEA580C);

class InterviewFormScreen extends StatefulWidget {
  const InterviewFormScreen({super.key, this.interviewId});

  /// Null to add a candidate.
  final String? interviewId;

  @override
  State<InterviewFormScreen> createState() => _InterviewFormScreenState();
}

class _InterviewFormScreenState extends State<InterviewFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _candidateId = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _experience = TextEditingController(text: '0');
  final _mobile = TextEditingController();
  final _email = TextEditingController();
  final _salaryAmount = TextEditingController();
  final _interviewer = TextEditingController();
  final _notes = TextEditingController();

  String? _appliedFor;
  String? _role;
  String? _salaryType = 'Monthly';
  String? _status = 'Interview Started';
  String? _mode = 'In-Person';
  DateTime? _date = DateTime.now();
  Json? _resume;

  Interview? _existing;
  Object? _loadError;
  bool _loading = false;
  List<Json> _roles = const [];
  bool _saving = false;
  bool _uploading = false;

  bool get _isEdit => widget.interviewId != null;

  @override
  void initState() {
    super.initState();
    _loadRoles();
    if (_isEdit) {
      _loadExisting();
    } else {
      _loadNextId();
    }
  }

  @override
  void dispose() {
    for (final c in [
      _candidateId,
      _firstName,
      _lastName,
      _experience,
      _mobile,
      _email,
      _salaryAmount,
      _interviewer,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// `useGetRolesQuery` — the role select stays empty when roles can't load.
  Future<void> _loadRoles() async {
    try {
      final roles = await UsersRepository.of(context).roles();
      if (mounted) setState(() => _roles = [for (final r in roles) r.raw]);
    } catch (_) {}
  }

  Future<void> _loadNextId() async {
    try {
      final id = await HrRepository.of(context).nextCandidateId();
      if (mounted) setState(() => _candidateId.text = id);
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Candidate ID preview is unavailable.');
      }
    }
  }

  Future<void> _loadExisting() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final row = Interview(await HrRepository.of(context).interview(widget.interviewId!));
      if (!mounted) return;
      setState(() {
        _existing = row;
        _candidateId.text = row.candidateId;
        _firstName.text = row.firstName;
        _lastName.text = row.lastName;
        _mobile.text = row.mobileNumber;
        _email.text = row.emailAddress;
        _appliedFor = row.appliedFor.isEmpty ? null : row.appliedFor;
        _role = row.role.isEmpty ? null : row.role;
        _experience.text = jsNumberText(row.experienceYears ?? 0);
        _salaryType = row.salaryType.isEmpty ? 'Monthly' : row.salaryType;
        _salaryAmount.text = row.salaryAmount == null ? '' : jsNumberText(row.salaryAmount);
        _date = row.interviewDate.isEmpty ? null : DateTime.tryParse(row.interviewDate);
        _mode = row.interviewMode.isEmpty ? 'In-Person' : row.interviewMode;
        _interviewer.text = row.interviewer;
        _notes.text = row.notes;
        _status = row.status.isEmpty ? 'Interview Started' : row.status;
        _resume = row.resume;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e);
      showWebError(context, e, 'Could not load interview candidate.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// `handleResumeUpload`: uploads as soon as a file is picked.
  Future<void> _pickResume() async {
    List<PickedUpload> files;
    try {
      files = await pickDocuments(extensions: resumeExtensions);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
      return;
    }
    if (files.isEmpty || !mounted) return;
    setState(() => _uploading = true);
    try {
      final file = await HrRepository.of(context).uploadInterviewFile(files.first);
      if (!mounted) return;
      setState(() => _resume = file);
      showSnack(context, '${str(file, const ['name'], files.first.name)} uploaded successfully.');
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Could not upload the selected resume.');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submit() async {
    if (_uploading) {
      showSnack(context, 'Wait for the resume upload to finish before saving.');
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      showSnack(context, 'Please complete all required highlighted fields.');
      return;
    }
    setState(() => _saving = true);
    final payload = buildInterviewPayload(
      candidateId: _candidateId.text,
      firstName: _firstName.text,
      lastName: _lastName.text,
      mobileNumber: _mobile.text,
      emailAddress: _email.text,
      appliedFor: _appliedFor,
      role: _role,
      experienceYears: _experience.text,
      salaryType: _salaryType,
      salaryAmount: _salaryAmount.text,
      interviewDate: _date,
      interviewMode: _mode,
      interviewer: _interviewer.text,
      notes: _notes.text,
      status: _status,
      resume: _resume,
    );
    final repo = HrRepository.of(context);
    try {
      if (_isEdit) {
        await repo.updateInterview(widget.interviewId!, payload);
        if (!mounted) return;
        showSnack(context, 'Candidate ${_candidateId.text} updated successfully.');
      } else {
        final res = await repo.createInterview(payload);
        if (!mounted) return;
        final created = objectFrom(res, const ['interview']);
        showSnack(context, 'Candidate ${str(created, const ['candidateId'])} added successfully.');
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        showWebError(context, e, 'Could not save interview candidate.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = _existing;
    if (_isEdit && existing == null) {
      final message = _loading || _loadError == null
          ? 'Loading interview candidate...'
          : (_loadError is ApiException && (_loadError as ApiException).message.trim().isNotEmpty
                ? (_loadError as ApiException).message.trim()
                : 'Could not load interview candidate.');
      return RequireAccess(
        module: ModuleKeys.hr,
        title: 'Edit Candidate',
        child: Scaffold(
          appBar: AppBar(title: const LiveTitle(Text('Edit Candidate')), flexibleSpace: const AppBarSkyline()),
          body: _loading
              ? const LoadingView(message: 'Loading interview candidate...')
              : MessageView(
                  icon: Icons.person_search_outlined,
                  title: message,
                  actionLabel: 'Back to Interviews',
                  onAction: () => Navigator.of(context).pop(),
                ),
        ),
      );
    }
    final title = existing == null ? 'Add Candidate' : 'Edit Candidate — ${existing.firstName} ${existing.lastName}';
    return RequireAccess(
      module: ModuleKeys.hr,
      title: title,
      child: Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        bottomNavigationBar: SubmitBar(
          label: _isEdit ? 'Update Candidate' : 'Save Candidate',
          icon: Icons.save_outlined,
          loading: _saving,
          onPressed: _uploading ? null : _submit,
          secondary: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Cancel'),
          ),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [_candidateSection(context), _interviewSection(context), _resumeSection(context)],
          ),
        ),
      ),
    );
  }

  Widget _subtitle(BuildContext context, String text) =>
      Text(text, style: AppFonts.panel(size: 12, color: context.panel.textMuted));

  Widget _candidateSection(BuildContext context) {
    final c = context.panel;
    final designations = interviewDesignationOptions(_existing?.appliedFor ?? '');
    final roles = interviewRoleOptions(_roles, _appliedFor ?? '', _existing?.role ?? '');
    final showLpa = _salaryType != 'Hourly';
    return FormSection(
      title: '1. Candidate Details',
      icon: Icons.person_outline_rounded,
      children: [
        _subtitle(context, 'Basic personal and contact information'),
        TextFormField(
          controller: _candidateId,
          enabled: false,
          style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: _orange),
          decoration: const InputDecoration(labelText: 'Candidate ID'),
        ),
        TextFormField(
          controller: _firstName,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'First Name *',
            hintText: 'First name',
            prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
          ),
          validator: (v) => validateFirstName(v ?? ''),
        ),
        TextFormField(
          controller: _lastName,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Last Name *', hintText: 'Last name'),
          validator: (v) => validateLastName(v ?? ''),
        ),
        TextFormField(
          controller: _experience,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: const InputDecoration(labelText: 'Experience (Years)', hintText: 'Years'),
        ),
        TextFormField(
          controller: _mobile,
          keyboardType: TextInputType.phone,
          maxLength: 10,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
          decoration: const InputDecoration(
            labelText: 'Mobile Number *',
            hintText: '10-digit mobile',
            counterText: '',
            prefixIcon: Icon(RpcIcons.call, size: 20),
          ),
          validator: (v) => validateMobile(v ?? ''),
        ),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email Address *',
            hintText: 'candidate@email.com',
            prefixIcon: Icon(RpcIcons.mail, size: 20),
          ),
          validator: (v) => validateEmail(v ?? ''),
        ),
        PanelDropdown<String>(
          label: 'Applied For (Designation)',
          hint: 'Select designation',
          value: _appliedFor,
          items: designations,
          required: true,
          requiredMessage: 'Applied designation is required',
          onChanged: (v) => setState(() {
            _appliedFor = v;
            _role = null;
          }),
        ),
        PanelDropdown<String>(
          key: ValueKey('role-$_appliedFor-${roles.join('|')}'),
          label: 'Role',
          hint: _appliedFor == null ? 'Select designation first' : 'Select role',
          value: _role,
          items: roles,
          required: true,
          requiredMessage: 'Role is required',
          onChanged: (v) => setState(() => _role = v),
        ),
        PanelDropdown<String>(
          label: 'Salary Type',
          hint: 'Select salary type',
          value: _salaryType,
          items: [
            ...interviewSalaryTypes,
            if (_salaryType != null && !interviewSalaryTypes.contains(_salaryType)) _salaryType!,
          ],
          onChanged: (v) => setState(() => _salaryType = v),
        ),
        TextFormField(
          controller: _salaryAmount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Salary Amount', hintText: 'Amount'),
        ),
        if (showLpa)
          InputDecorator(
            isEmpty: false,
            decoration: InputDecoration(labelText: 'Annualized Salary (LPA)', filled: true, fillColor: c.bgMuted),
            child: Builder(
              builder: (context) {
                final text = annualSalaryText(parseSalaryAmount(_salaryAmount.text), _salaryType ?? 'Monthly');
                return Text(
                  text.isEmpty ? 'Auto-calculated' : text,
                  style: AppFonts.panel(size: 14.5, color: text.isEmpty ? c.textSubtle : c.textPrimary),
                );
              },
            ),
          ),
        PanelDropdown<String>(
          label: 'Status',
          value: _status,
          items: interviewStatuses,
          required: true,
          requiredMessage: 'Status is required',
          onChanged: (v) => setState(() => _status = v),
        ),
      ],
    );
  }

  Widget _interviewSection(BuildContext context) {
    return FormSection(
      title: '2. Interview Information',
      icon: Icons.event_outlined,
      children: [
        _subtitle(context, 'Schedule, mode, interviewer, and remarks'),
        _InterviewDateField(value: _date, onChanged: (d) => setState(() => _date = d)),
        PanelDropdown<String>(
          label: 'Interview Mode',
          value: _mode,
          items: [...interviewModes, if (_mode != null && !interviewModes.contains(_mode)) _mode!],
          onChanged: (v) => setState(() => _mode = v),
        ),
        TextFormField(
          controller: _interviewer,
          decoration: const InputDecoration(
            labelText: 'Interviewer',
            hintText: 'Interviewer name',
            prefixIcon: Icon(Icons.assignment_ind_outlined, size: 20),
          ),
        ),
        TextFormField(
          controller: _notes,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(
            labelText: 'Notes',
            hintText: 'Interview remarks, strengths, concerns…',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }

  Widget _resumeSection(BuildContext context) {
    final c = context.panel;
    final resume = _resume;
    final name = resume == null ? '' : str(resume, const ['name'], 'resume');
    final url = resume == null ? null : resume['url'];
    return FormSection(
      title: '3. Resume & Documents',
      icon: Icons.description_outlined,
      children: [
        _subtitle(context, 'Attach candidate resume (PDF, DOC, or image)'),
        Text(
          'Attach Resume',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        OutlinedButton.icon(
          onPressed: _uploading ? null : _pickResume,
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          icon: _uploading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.description_outlined, size: 18),
          label: const Text('Upload Resume'),
        ),
        if (resume != null)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(
              color: c.bgSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.borderCard),
            ),
            child: Row(
              children: [
                Icon(Icons.attach_file_rounded, size: 16, color: c.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: isDurableFileUrl(url)
                        ? () => launchUrl(Uri.parse(url as String), mode: LaunchMode.externalApplication)
                        : null,
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(
                        size: 13.5,
                        weight: FontWeight.w500,
                        color: isDurableFileUrl(url) ? c.info : c.textPrimary,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove file',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.textMuted),
                  onPressed: _uploading ? null : () => setState(() => _resume = null),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The "Interview Date" picker (format YYYY-MM-DD, required).
class _InterviewDateField extends StatelessWidget {
  const _InterviewDateField({required this.value, required this.onChanged});
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = value == null ? '' : DateFormat('yyyy-MM-dd').format(value!);
    return FormField<DateTime>(
      key: ValueKey('interview-date-$text'),
      initialValue: value,
      validator: (_) => value == null ? 'Interview date is required' : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final now = DateTime.now();
          final d = await showDatePicker(
            context: context,
            initialDate: value ?? now,
            firstDate: DateTime(now.year - 10),
            lastDate: DateTime(now.year + 10),
          );
          if (d != null) onChanged(d);
        },
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: 'Interview Date *',
            prefixIcon: const Icon(Icons.event_outlined, size: 20),
            errorText: state.errorText,
            suffixIcon: value == null
                ? null
                : IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null)),
          ),
          child: Text(text, style: AppFonts.panel(size: 14.5, color: context.panel.textPrimary)),
        ),
      ),
    );
  }
}
