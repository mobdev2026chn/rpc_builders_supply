import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../staff_nav.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import 'hr_settings_models.dart';
import 'hr_settings_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Create / Edit Shift Template (web: AddShiftTemplate.jsx at
// /admin/erp/hr/settings/templates/new and /:id/edit). One form, four
// sections: Shift & Attendance, Leave, Permission, Salary Deduction & Fine
// Slabs. POST /hr/settings/templates or PUT /hr/settings/templates/:id.
// ═══════════════════════════════════════════════════════════════════════════

const _subtitle = 'Configure Shift, Attendance, Leave, Permission, Deductions & Holidays in one unified template.';

/// One "Leave Configuration" row; [raw] keeps the stored keys the form does
/// not show (Form.List returns the whole object).
class _LeaveRow {
  _LeaveRow(this.raw)
    : type = TextEditingController(text: jsText(raw['leaveType'])),
      code = TextEditingController(text: jsText(raw['leaveCode'])),
      quota = TextEditingController(text: jsText(raw['annualQuota'])),
      paid = raw['paidLeave'];

  final Json raw;
  final TextEditingController type;
  final TextEditingController code;
  final TextEditingController quota;
  Object? paid;

  Json value() => {
    ...raw,
    'leaveType': type.text,
    'leaveCode': code.text,
    'annualQuota': numberOf(quota, min: 0, max: 365),
    'paidLeave': ?paid,
  };

  void dispose() {
    type.dispose();
    code.dispose();
    quota.dispose();
  }
}

/// One fine slab row.
class _SlabRow {
  _SlabRow(this.raw)
    : name = TextEditingController(text: jsText(raw['ruleName'])),
      from = TextEditingController(text: jsText(raw['lateFromMinutes'])),
      to = TextEditingController(text: jsText(raw['lateToMinutes'])),
      amount = TextEditingController(text: jsText(raw['fineAmount'])),
      type = jsTruthy(raw['fineType']) ? '${raw['fineType']}' : null;

  final Json raw;
  final TextEditingController name;
  final TextEditingController from;
  final TextEditingController to;
  final TextEditingController amount;
  String? type;

  bool get isPercent => type == 'Percentage of Daily Salary';
  bool get isHalfDay => (type ?? 'Fixed Amount') == 'Half-Day Deduction';

  /// The Type select's onChange: Half-Day → 0, a percentage caps at 100.
  void setType(String? next) {
    type = next;
    if (next == null) return;
    final updated = slabWithType({'fineAmount': num.tryParse(amount.text.trim())}, next)['fineAmount'];
    final text = updated == null ? '' : numText(updated as num);
    if (text != amount.text) amount.text = text;
  }

  Json value() => {
    ...raw,
    'ruleName': name.text,
    'lateFromMinutes': numberOf(from, min: 1),
    'lateToMinutes': numberOf(to, min: 1),
    'fineType': type,
    'fineAmount': numberOf(amount, min: 0, max: isPercent ? 100 : null),
  };

  void dispose() {
    name.dispose();
    from.dispose();
    to.dispose();
    amount.dispose();
  }
}

class ShiftTemplateFormScreen extends StatefulWidget {
  const ShiftTemplateFormScreen({super.key, this.templateId});

  /// `r.id || r.templateId` of the template to edit; null = new.
  final String? templateId;

  @override
  State<ShiftTemplateFormScreen> createState() => _ShiftTemplateFormScreenState();
}

class _ShiftTemplateFormScreenState extends State<ShiftTemplateFormScreen> {
  final _form = GlobalKey<FormState>();
  bool _loading = true;
  Object? _error;
  bool _notFound = false;
  bool _saving = false;

  HrSettingsData _settings = HrSettingsData.empty;
  ShiftTemplate? _existing;

  // 1. Shift & Attendance
  final _templateId = TextEditingController();
  final _shiftName = TextEditingController();
  final _shiftCode = TextEditingController();
  TimeOfDay? _start;
  TimeOfDay? _end;
  final _grace = TextEditingController();
  final _break = TextEditingController();
  final _fullDay = TextEditingController();
  final _halfDay = TextEditingController();
  String? _calculationMethod;
  String? _missingPunchRule;
  List<String>? _weekOffDays;
  String? _status;
  bool _allowGeolocation = true;
  bool _allowSelfie = false;

  // 2. Leave
  final List<_LeaveRow> _leaves = [];

  // 3. Permission
  final _maxHoursPerPermission = TextEditingController();
  final _maxHoursPerMonth = TextEditingController();
  final _maxRequestsPerMonth = TextEditingController();
  String? _unapprovedRule;

  // 4. Deductions & fines
  String? _dailySalaryMethod;
  String? _lateArrivalMode;
  final _freeLates = TextEditingController();
  final List<_SlabRow> _slabs = [];

  bool get _isEdit => widget.templateId != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in [
      _templateId,
      _shiftName,
      _shiftCode,
      _grace,
      _break,
      _fullDay,
      _halfDay,
      _maxHoursPerPermission,
      _maxHoursPerMonth,
      _maxRequestsPerMonth,
      _freeLates,
    ]) {
      c.dispose();
    }
    for (final r in _leaves) {
      r.dispose();
    }
    for (final r in _slabs) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _notFound = false;
    });
    final repo = HrRepository.of(context);
    try {
      if (_isEdit) {
        final settings = HrSettingsData.from(await repo.hrSettings());
        final existing = settings.templateFor(widget.templateId!);
        if (!mounted) return;
        setState(() {
          _settings = settings;
          _existing = existing;
          _notFound = existing == null;
          if (existing != null) _fill(existing.raw);
        });
      } else {
        // The settings only feed the option lists and the local next id.
        HrSettingsData settings = HrSettingsData.empty;
        try {
          settings = HrSettingsData.from(await repo.hrSettings());
        } catch (_) {}
        var next = '';
        try {
          next = await repo.nextShiftTemplateId();
        } catch (_) {}
        if (!mounted) return;
        final id = next.isNotEmpty
            ? next
            : nextPrefixedId([for (final t in settings.templates) t.raw], 'templateId', 'TPL');
        setState(() {
          _settings = settings;
          _fill(newShiftTemplateDefaults(id));
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// `form.setFieldsValue(...)` from a stored template or the defaults.
  void _fill(Json t) {
    String? pick(Object? v) => jsTruthy(v) ? '$v' : null;
    _templateId.text = jsText(t['templateId']);
    _shiftName.text = jsText(t['shiftName']);
    _shiftCode.text = jsText(t['shiftCode']);
    _start = jsTruthy(t['startTime']) ? parseHhmm(t['startTime']) : const TimeOfDay(hour: 9, minute: 0);
    _end = jsTruthy(t['endTime']) ? parseHhmm(t['endTime']) : const TimeOfDay(hour: 18, minute: 0);
    _grace.text = jsText(t['graceTimeMinutes']);
    _break.text = jsText(t['breakDurationMinutes']);
    _calculationMethod = pick(t['calculationMethod']);
    _missingPunchRule = pick(t['missingPunchRule']);
    _weekOffDays = t['weekOffDays'] is List ? [for (final d in t['weekOffDays'] as List) '$d'] : null;
    _status = pick(t['status']);
    _allowGeolocation = t['allowGeolocation'] != false;
    _allowSelfie = t['allowSelfie'] == true;

    for (final r in _leaves) {
      r.dispose();
    }
    _leaves
      ..clear()
      ..addAll([for (final lp in asJsonList(t['leavePolicies'])) _LeaveRow(lp)]);

    final permission = asJson(t['permissionPolicy']);
    _maxHoursPerPermission.text = jsText(permission['maxHoursPerPermission']);
    _maxHoursPerMonth.text = jsText(permission['maxHoursPerMonth']);
    _maxRequestsPerMonth.text = jsText(permission['maxRequestsPerMonth']);
    _unapprovedRule = pick(permission['unapprovedDeductionRule']);

    final deduction = asJson(t['deductionRules']);
    _dailySalaryMethod = pick(deduction['dailySalaryMethod']);
    _lateArrivalMode = pick(deduction['lateArrivalDeductionMode']);
    _freeLates.text = jsText(deduction['freeLateArrivalsPerMonth']);

    for (final r in _slabs) {
      r.dispose();
    }
    _slabs
      ..clear()
      ..addAll([for (final s in asJsonList(t['fineSlabs'])) _SlabRow(s)]);
    _recomputeHours();
  }

  /// Full-Day / Half-Day hours follow the shift times.
  void _recomputeHours() {
    final h = computeShiftHours(_start, _end);
    _fullDay.text = numText(h.standard);
    _halfDay.text = numText(h.halfDay);
  }

  Future<void> _pickTime(bool start) async {
    FocusScope.of(context).unfocus();
    final current = start ? _start : _end;
    final picked = await showTimePicker(
      context: context,
      initialTime: current ?? TimeOfDay(hour: start ? 9 : 18, minute: 0),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
      _recomputeHours();
    });
  }

  /// The form's registered fields, as `form.validateFields()` returns them.
  Json _values() => {
    'templateId': _templateId.text,
    'shiftName': _shiftName.text,
    'shiftCode': _shiftCode.text,
    'graceTimeMinutes': numberOf(_grace, min: 0, max: 60),
    'breakDurationMinutes': numberOf(_break, min: 0, max: 120),
    'calculationMethod': ?_calculationMethod,
    'missingPunchRule': ?_missingPunchRule,
    'weekOffDays': ?_weekOffDays,
    'status': ?_status,
    'allowGeolocation': _allowGeolocation,
    'allowSelfie': _allowSelfie,
    'leavePolicies': [for (final r in _leaves) r.value()],
    'permissionPolicy': {
      'maxHoursPerPermission': numberOf(_maxHoursPerPermission, min: 0.5, max: 8),
      'maxHoursPerMonth': numberOf(_maxHoursPerMonth, min: 0.5, max: 40),
      'maxRequestsPerMonth': numberOf(_maxRequestsPerMonth, min: 1, max: 30),
      'unapprovedDeductionRule': _unapprovedRule,
    },
    'deductionRules': {
      'dailySalaryMethod': _dailySalaryMethod,
      'lateArrivalDeductionMode': _lateArrivalMode,
      'freeLateArrivalsPerMonth': numberOf(_freeLates, min: 0, max: 10),
    },
    'fineSlabs': [for (final s in _slabs) s.value()],
  };

  /// `handleSave(false)`.
  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    final existing = _existing;
    final payload = shiftTemplatePayload(_values(), start: _start, end: _end, existing: existing?.raw);
    setState(() => _saving = true);
    try {
      final repo = HrRepository.of(context);
      if (_isEdit && existing != null) {
        // `updateShiftTemplateApi({ id, ...payload })`: payload.id wins and
        // goes in the URL, not the body.
        final body = {...payload}..remove('id');
        await repo.updateShiftTemplate(jsText(payload['id']), body);
      } else {
        await repo.createShiftTemplate(payload);
      }
      if (!mounted) return;
      showSnack(context, 'Shift template "${payload['templateName']}" saved.');
      context.pop(true);
    } catch (e) {
      // The web shows only the server's message (form errors are inline).
      final m = e is ApiException ? e.message.trim() : '';
      if (mounted && m.isNotEmpty) showSnack(context, m);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isEdit ? 'Edit Shift Template' : 'Create Shift Template';
    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.settings,
      title: title,
      child: Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: _body(),
        bottomNavigationBar: _loading || _error != null || _notFound
            ? null
            : SubmitBar(
                label: 'Save Template',
                icon: Icons.save_outlined,
                loading: _saving,
                onPressed: _save,
                secondary: OutlinedButton(
                  onPressed: _saving ? null : () => context.pop(),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: const Text('Cancel'),
                ),
              ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const LoadingView();
    if (_error != null) return MessageView.error(_error!, onRetry: _load);
    if (_notFound) {
      return const MessageView(
        icon: Icons.schedule_rounded,
        title: 'Shift template not found',
        message: 'It may have been deleted. Go back to HR Settings and pick another template.',
      );
    }
    final c = context.panel;
    final e = _existing;
    final heading = _isEdit
        ? 'Edit Shift Template — ${jsText(jsOr(jsOr(e?.raw['shiftName'], e?.raw['templateName']), widget.templateId))}'
        : 'Create Shift Template';
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Text(
            heading,
            style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(_subtitle, style: AppFonts.panel(size: 13, height: 1.4, color: c.textMuted)),
          const SizedBox(height: 16),
          _shiftSection(),
          _leaveSection(),
          _permissionSection(),
          _deductionSection(),
        ],
      ),
    );
  }

  /// A Select of [options], keeping a stored value that is not listed.
  Widget _select({
    required String label,
    required String hint,
    required String? value,
    required List<String> options,
    required ValueChanged<String?> onChanged,
    String? requiredMessage,
  }) {
    final items = [...options, if (value != null && !options.contains(value)) value];
    return PanelDropdown<String>(
      label: label,
      hint: hint,
      value: value,
      items: items,
      required: true,
      requiredMessage: requiredMessage ?? 'Please enter $label',
      onChanged: (v) => setState(() => onChanged(v)),
    );
  }

  // ─── 1. Shift & Attendance Configuration ───────────────────────────────────

  Widget _shiftSection() {
    final c = context.panel;
    return SettingsSectionCard(
      number: 1,
      icon: Icons.schedule_rounded,
      title: 'Shift & Attendance Configuration',
      subtitle: 'Core shift timings, grace periods, working hours, and weekly off rules',
      children: [
        SettingsTextField(
          controller: _templateId,
          label: 'Template ID',
          hint: 'Auto-generated ID',
          readOnly: true,
          requiredMessage: 'Please enter Template ID',
        ),
        SettingsTextField(
          controller: _shiftName,
          label: 'Shift Name',
          hint: 'e.g. Day Shift',
          requiredMessage: 'Enter shift name',
          textCapitalization: TextCapitalization.words,
        ),
        SettingsTextField(
          controller: _shiftCode,
          label: 'Shift Code',
          hint: 'e.g. DAY / NIGHT',
          requiredMessage: 'Enter shift code',
          maxLength: 8,
          textCapitalization: TextCapitalization.characters,
        ),
        FieldPair(
          _TimeField(label: 'Start Time', hint: 'Start', value: _start, onTap: () => _pickTime(true)),
          _TimeField(label: 'End Time', hint: 'End', value: _end, onTap: () => _pickTime(false)),
        ),
        FieldPair(
          SettingsNumberField(
            controller: _grace,
            label: 'Grace (Mins)',
            hint: '15',
            requiredMessage: 'Please enter Grace (Mins)',
            min: 0,
            max: 60,
          ),
          SettingsNumberField(
            controller: _break,
            label: 'Break (Mins)',
            hint: '45',
            requiredMessage: 'Please enter Break (Mins)',
            min: 0,
            max: 120,
          ),
        ),
        FieldPair(
          SettingsNumberField(controller: _fullDay, label: 'Full-Day Hrs', hint: 'Auto', readOnly: true),
          SettingsNumberField(controller: _halfDay, label: 'Half-Day Hrs', hint: 'Auto', readOnly: true),
        ),
        _select(
          label: 'Calculation Method',
          hint: 'Select method',
          value: _calculationMethod,
          options: _settings.calculationMethods,
          onChanged: (v) => _calculationMethod = v,
        ),
        _select(
          label: 'Missing Punch Rule',
          hint: 'Select rule',
          value: _missingPunchRule,
          options: _settings.missingPunchRules,
          onChanged: (v) => _missingPunchRule = v,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Weekly Off Days',
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in weekDays)
                  FilterChip(
                    label: Text(d),
                    selected: _weekOffDays?.contains(d) ?? false,
                    selectedColor: c.actionSoft,
                    checkmarkColor: c.action,
                    onSelected: (on) => setState(() {
                      final next = [...?_weekOffDays];
                      if (on) {
                        if (!next.contains(d)) next.add(d);
                      } else {
                        next.remove(d);
                      }
                      _weekOffDays = next;
                    }),
                  ),
              ],
            ),
          ],
        ),
        _select(
          label: 'Status',
          hint: 'Select status',
          value: _status,
          options: hrSettingStatuses,
          onChanged: (v) => _status = v,
        ),
        FieldPair(
          _ToggleField(
            label: 'Allow Geolocation',
            value: _allowGeolocation,
            onChanged: (v) => setState(() => _allowGeolocation = v),
          ),
          _ToggleField(
            label: 'Allow Selfie',
            value: _allowSelfie,
            onChanged: (v) => setState(() => _allowSelfie = v),
          ),
        ),
      ],
    );
  }

  // ─── 2. Leave Configuration ────────────────────────────────────────────────

  Widget _leaveSection() {
    return SettingsSectionCard(
      number: 2,
      icon: Icons.assignment_ind_outlined,
      title: 'Leave Configuration',
      subtitle: 'Leave types, codes, annual quotas, and paid/LWP rules',
      action: SettingsAddButton(
        label: 'Add Leave Type',
        onPressed: () => setState(() => _leaves.add(_LeaveRow(newLeavePolicy()))),
      ),
      children: [for (final r in _leaves) _leaveRow(r)],
    );
  }

  Widget _leaveRow(_LeaveRow r) {
    final c = context.panel;
    return _RowBox(
      key: ObjectKey(r),
      onDelete: () => setState(() {
        _leaves.remove(r);
        r.dispose();
      }),
      children: [
        SettingsTextField(
          controller: r.type,
          label: 'Leave Type',
          hint: 'Leave Type (e.g. Casual Leave (CL))',
          requiredMessage: 'Enter leave type',
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsTextField(
                controller: r.code,
                label: 'Code',
                hint: 'Code (CL)',
                requiredMessage: 'Code',
                maxLength: 8,
                textCapitalization: TextCapitalization.characters,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SettingsNumberField(
                controller: r.quota,
                label: 'Days/Yr',
                hint: 'Days/Yr',
                requiredMessage: 'Days',
                min: 0,
                max: 365,
              ),
            ),
            const SizedBox(width: 6),
            Column(
              children: [
                Switch.adaptive(
                  value: r.paid == true,
                  activeThumbColor: c.action,
                  onChanged: (v) => setState(() => r.paid = v),
                ),
                Text(
                  r.paid == true ? 'Paid' : 'LWP',
                  style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textMuted),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  // ─── 3. Permission Configuration ───────────────────────────────────────────

  Widget _permissionSection() {
    return SettingsSectionCard(
      number: 3,
      icon: Icons.more_time_rounded,
      title: 'Permission Configuration',
      subtitle: 'Monthly permission allowances, duration limits, and unapproved deduction rules',
      children: [
        FieldPair(
          SettingsNumberField(
            controller: _maxHoursPerPermission,
            label: 'Max Hrs / Req',
            hint: '2',
            requiredMessage: 'Please enter Max Hrs / Req',
            min: 0.5,
            max: 8,
            decimal: true,
          ),
          SettingsNumberField(
            controller: _maxHoursPerMonth,
            label: 'Max Hrs / Month',
            hint: '6',
            requiredMessage: 'Please enter Max Hrs / Month',
            min: 0.5,
            max: 40,
            decimal: true,
          ),
        ),
        SettingsNumberField(
          controller: _maxRequestsPerMonth,
          label: 'Max Req / Month',
          hint: '3',
          requiredMessage: 'Please enter Max Req / Month',
          min: 1,
          max: 30,
        ),
        _select(
          label: 'Unapproved Rule',
          hint: 'Select rule',
          value: _unapprovedRule,
          options: unapprovedDeductionRules,
          onChanged: (v) => _unapprovedRule = v,
        ),
      ],
    );
  }

  // ─── 4. Salary Deduction & Fine Slabs ──────────────────────────────────────

  Widget _deductionSection() {
    return SettingsSectionCard(
      number: 4,
      icon: Icons.calculate_outlined,
      title: 'Salary Deduction & Fine Slabs',
      subtitle: 'Daily salary calculation, late arrival mode, and fine slabs',
      action: SettingsAddButton(
        label: 'Add Fine Slab',
        onPressed: () => setState(() => _slabs.add(_SlabRow(newFineSlab()))),
      ),
      children: [
        _select(
          label: 'Daily Salary Method',
          hint: 'Select method',
          value: _dailySalaryMethod,
          options: dailySalaryMethods,
          onChanged: (v) => _dailySalaryMethod = v,
        ),
        _select(
          label: 'Late Arrival Mode',
          hint: 'Select mode',
          value: _lateArrivalMode,
          options: lateArrivalModes,
          onChanged: (v) => _lateArrivalMode = v,
        ),
        SettingsNumberField(
          controller: _freeLates,
          label: 'Free Lates / Month',
          hint: '2',
          requiredMessage: 'Please enter Free Lates / Month',
          min: 0,
          max: 10,
        ),
        for (final s in _slabs) _slabRow(s),
      ],
    );
  }

  Widget _slabRow(_SlabRow s) {
    final c = context.panel;
    final types = [...fineTypes, if (s.type != null && !fineTypes.contains(s.type)) s.type!];
    return _RowBox(
      key: ObjectKey(s),
      onDelete: () => setState(() {
        _slabs.remove(s);
        s.dispose();
      }),
      children: [
        SettingsTextField(
          controller: s.name,
          label: 'Fine Rule Name',
          hint: 'Fine Rule Name',
          requiredMessage: 'Rule name',
        ),
        FieldPair(
          SettingsNumberField(
            controller: s.from,
            label: 'From (m)',
            hint: 'From (m)',
            requiredMessage: 'Please enter From (m)',
            min: 1,
          ),
          SettingsNumberField(
            controller: s.to,
            label: 'To (m)',
            hint: 'To (m)',
            requiredMessage: 'Please enter To (m)',
            min: 1,
          ),
        ),
        FieldPair(
          PanelDropdown<String>(
            label: 'Type',
            hint: 'Type',
            value: s.type,
            items: types,
            required: true,
            requiredMessage: 'Please enter Type',
            onChanged: (v) => setState(() => s.setType(v)),
          ),
          s.isHalfDay
              ? Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    'Auto (Half-Day)',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12, color: c.textMuted),
                  ),
                )
              : SettingsNumberField(
                  key: ValueKey('amount-${identityHashCode(s)}-${s.isPercent}'),
                  controller: s.amount,
                  label: 'Amount',
                  hint: s.isPercent ? '%' : '₹',
                  suffixText: s.isPercent ? '%' : '₹',
                  requiredMessage: s.isPercent ? 'Enter %' : 'Enter ₹',
                  min: 0,
                  max: s.isPercent ? 100 : null,
                  decimal: true,
                  validator: s.isPercent ? (v) => (num.tryParse(v) ?? 0) > 100 ? 'Max 100%' : null : null,
                ),
        ),
      ],
    );
  }
}

/// A Form.List row: its fields in a soft box with the red delete button.
class _RowBox extends StatelessWidget {
  const _RowBox({super.key, required this.children, required this.onDelete});
  final List<Widget> children;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderCard),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.danger),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// TimePicker (HH:mm) with the field's required rule.
class _TimeField extends StatelessWidget {
  const _TimeField({required this.label, required this.hint, required this.value, required this.onTap});
  final String label;
  final String hint;
  final TimeOfDay? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = value == null ? '' : hhmm(value!);
    return FormField<TimeOfDay>(
      key: ValueKey('$label-$text'),
      initialValue: value,
      validator: (_) => value == null ? 'Please enter $label' : null,
      builder: (state) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: '$label *',
            hintText: hint,
            prefixIcon: const Icon(Icons.access_time_rounded, size: 20),
            errorText: state.errorText,
          ),
          child: Text(text, style: AppFonts.panel(size: 14.5, color: c.textPrimary)),
        ),
      ),
    );
  }
}

class _ToggleField extends StatelessWidget {
  const _ToggleField({required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Switch.adaptive(value: value, activeThumbColor: c.action, onChanged: onChanged),
            const SizedBox(width: 4),
            Text(
              value ? 'Yes' : 'No',
              style: AppFonts.panel(
                size: 13,
                weight: FontWeight.w600,
                color: value ? c.textPrimary : c.textMuted,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
