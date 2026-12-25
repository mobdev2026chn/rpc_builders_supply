import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../data/tamil_nadu_districts.dart';
import '../../widgets/map_location_picker.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_repository.dart';
import 'hr_settings_models.dart';
import 'hr_settings_widgets.dart';

// The HR Settings modals as bottom sheets: Add / Edit Branch, Add / Edit
// Holiday and FilterDataBar's "Filter Data" conditions. A sheet covers the
// screen's snackbar, so the web's error toasts raised while a sheet is open
// show inside it; the success toast is shown by the screen after it closes.

/// A saved branch / holiday: the success toast and the response to hydrate.
class SettingsSaveResult {
  const SettingsSaveResult(this.message, this.response);
  final String message;
  final Json response;
}

/// `err?.data?.message || fallback`.
String _errorMessage(Object e, String fallback) {
  final m = e is ApiException ? e.message.trim() : '';
  return m.isEmpty ? fallback : m;
}

/// The red notice inside a sheet (the web's error toast).
class _SheetNotice extends StatelessWidget {
  const _SheetNotice(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final color = c.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppFonts.panel(size: 12.5, height: 1.35, color: color)),
          ),
        ],
      ),
    );
  }
}

/// Cancel + the orange submit button of a modal footer.
class _SheetButtons extends StatelessWidget {
  const _SheetButtons({required this.label, required this.saving, required this.onSave});
  final String label;
  final bool saving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            child: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            onPressed: saving ? null : onSave,
            style: FilledButton.styleFrom(
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(46),
            ),
            child: saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                  )
                : Text(label),
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Branch
// ═══════════════════════════════════════════════════════════════════════════

/// The Add / Edit Branch modal. Pops a [SettingsSaveResult] once saved.
class BranchForm extends StatefulWidget {
  const BranchForm({super.key, required this.settings, this.editing});
  final HrSettingsData settings;
  final HrBranch? editing;

  @override
  State<BranchForm> createState() => _BranchFormState();
}

class _BranchFormState extends State<BranchForm> {
  final _form = GlobalKey<FormState>();
  late final Json _raw = widget.editing?.raw ?? const {};
  late final _branchId = TextEditingController(
    text: widget.editing == null
        ? nextPrefixedId([for (final b in widget.settings.branches) b.raw], 'branchId', 'BRN')
        : jsText(_raw['branchId']),
  );
  late final _branchName = TextEditingController(text: jsText(_raw['branchName']));
  late final _fullAddress = TextEditingController(text: jsText(_raw['fullAddress']));
  late final _locationUrl = TextEditingController(text: jsText(_raw['locationUrl']));
  late final _latitude = TextEditingController(text: jsText(_raw['latitude']));
  late final _longitude = TextEditingController(text: jsText(_raw['longitude']));

  /// `Number(record.allowedRadiusMeters || 250)`.
  late final _radius = TextEditingController(text: jsText(jsOr(_raw['allowedRadiusMeters'], 250)));
  late String? _district = jsTruthy(_raw['district']) ? '${_raw['district']}' : null;
  late String? _status = widget.editing == null ? 'Active' : (jsTruthy(_raw['status']) ? '${_raw['status']}' : null);

  /// The address the map pin wrote (replaced by the next pin until edited).
  String _autoAddress = '';
  bool _extracted = false;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_branchId, _branchName, _fullAddress, _locationUrl, _latitude, _longitude, _radius]) {
      c.dispose();
    }
    super.dispose();
  }

  /// `handleExtractBranchUrl`: coordinates in the pasted link fill Latitude
  /// and Longitude (six decimals).
  void _onUrlChanged(String url) {
    final p = extractMapsCoordinates(url);
    var changed = false;
    void put(TextEditingController c, double? v) {
      if (v == null || v.isNaN) return;
      final text = numText(roundTo(v, 6));
      if (c.text != text) {
        c.text = text;
        changed = true;
      }
    }

    put(_latitude, p.lat);
    put(_longitude, p.lng);
    if (changed) setState(() => _extracted = true);
  }

  /// The map pin: its Google Maps link, coordinates, district (when empty)
  /// and address (when empty or still the last pin's).
  Future<void> _pickOnMap() async {
    final picked = await pickLocationOnMap(context, initialUrl: _locationUrl.text);
    if (picked == null || !mounted) return;
    setState(() {
      _locationUrl.text = picked.mapsUrl;
      _latitude.text = numText(roundTo(picked.lat, 6));
      _longitude.text = numText(roundTo(picked.lng, 6));
      if (_district == null && picked.district != null && tamilNaduDistricts.contains(picked.district)) {
        _district = picked.district;
      }
      final address = _fullAddress.text.trim();
      if (picked.address.isNotEmpty && (address.isEmpty || address == _autoAddress)) {
        _fullAddress.text = _autoAddress = picked.address;
      }
      _extracted = false;
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final name = _branchName.text;
    final dup = duplicateBranchMessage(widget.settings.branches, name, editing: widget.editing?.raw);
    if (dup != null) {
      setState(() => _error = dup);
      return;
    }
    final body = branchPayload(
      branchId: _branchId.text,
      branchName: name,
      district: _district,
      status: _status ?? 'Active',
      fullAddress: _fullAddress.text,
      locationUrl: _locationUrl.text,
      latitude: _latitude.text,
      longitude: _longitude.text,
      allowedRadiusMeters: _radius.text,
    );
    setState(() => _saving = true);
    try {
      final repo = HrRepository.of(context);
      final editing = widget.editing;
      final res = editing == null ? await repo.createBranch(body) : await repo.updateBranch(editing.key, body);
      if (!mounted) return;
      final verb = editing == null ? 'added' : 'updated';
      Navigator.of(context).pop(SettingsSaveResult('Branch "${body['branchName']}" $verb.', res));
    } catch (e) {
      if (mounted) {
        setState(() => _error = _errorMessage(e, 'Failed to save branch.'));
      }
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
          FieldPair(
            SettingsTextField(
              controller: _branchId,
              label: 'Branch ID',
              hint: 'Auto-generated ID',
              readOnly: true,
              requiredMessage: 'Please enter Branch ID',
            ),
            SettingsTextField(
              controller: _branchName,
              label: 'Branch Name',
              hint: 'e.g. Chennai Main',
              requiredMessage: 'Enter branch name',
              textCapitalization: TextCapitalization.words,
            ),
          ),
          const SizedBox(height: 12),
          FieldPair(
            PanelDropdown<String>(
              label: 'District',
              hint: 'Select district',
              value: _district,
              items: tamilNaduDistricts,
              required: true,
              requiredMessage: 'Select district',
              onChanged: (v) => setState(() => _district = v),
            ),
            PanelDropdown<String>(
              label: 'Status',
              hint: 'Select status',
              value: _status,
              items: hrSettingStatuses,
              required: true,
              requiredMessage: 'Please enter Status',
              onChanged: (v) => setState(() => _status = v),
            ),
          ),
          const SizedBox(height: 12),
          SettingsTextField(
            controller: _fullAddress,
            label: 'Location / Full Address',
            hint: 'Enter full branch address with street, area, and pincode',
            requiredMessage: 'Enter full address',
            maxLines: 2,
          ),
          const SizedBox(height: 12),
          SettingsTextField(
            controller: _locationUrl,
            label: 'Google Maps Location URL',
            hint: 'Paste Google Maps URL (e.g. https://www.google.com/maps?q=13.0445,80.2496)',
            icon: Icons.link_rounded,
            keyboardType: TextInputType.url,
            validator: validateMapsUrl,
            onChanged: _onUrlChanged,
            suffix: MapPickButton(onPressed: _saving ? null : _pickOnMap),
          ),
          if (_extracted) ...[
            const SizedBox(height: 6),
            Text('Extracted coordinates from Google Maps URL.', style: AppFonts.panel(size: 12, color: c.success)),
          ],
          const SizedBox(height: 12),
          FieldPair(
            SettingsNumberField(
              controller: _latitude,
              label: 'Latitude',
              hint: 'e.g. 13.0445',
              requiredMessage: 'Enter latitude',
              decimal: true,
              signed: true,
              validator: validateLatitude,
            ),
            SettingsNumberField(
              controller: _longitude,
              label: 'Longitude',
              hint: 'e.g. 80.2496',
              requiredMessage: 'Enter longitude',
              decimal: true,
              signed: true,
              validator: validateLongitude,
            ),
          ),
          const SizedBox(height: 12),
          SettingsNumberField(
            controller: _radius,
            label: 'Allowed Radius (Meters)',
            hint: 'e.g. 250',
            requiredMessage: 'Enter allowed radius',
            min: 50,
            max: 5000,
            decimal: true,
          ),
          if (_error != null) ...[const SizedBox(height: 14), _SheetNotice(_error!)],
          const SizedBox(height: 16),
          _SheetButtons(
            label: widget.editing == null ? 'Save Branch' : 'Update Branch',
            saving: _saving,
            onSave: _save,
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Holiday
// ═══════════════════════════════════════════════════════════════════════════

final _dmyDash = DateFormat('dd-MM-yyyy');

/// The Add / Edit Holiday modal. Pops a [SettingsSaveResult] once saved.
class HolidayForm extends StatefulWidget {
  const HolidayForm({super.key, required this.settings, this.editing});
  final HrSettingsData settings;
  final HrHoliday? editing;

  @override
  State<HolidayForm> createState() => _HolidayFormState();
}

class _HolidayFormState extends State<HolidayForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _holidayId;
  late final TextEditingController _name;
  late final TextEditingController _description;
  DateTime? _start;
  DateTime? _end;
  String? _type;
  String? _branch;
  String? _status;
  String? _error;
  bool _saving = false;

  HrSettingsData get _settings => widget.settings;
  String? get _editingKey => widget.editing?.key;

  @override
  void initState() {
    super.initState();
    final h = widget.editing;
    if (h != null) {
      _holidayId = TextEditingController(text: h.holidayId);
      _name = TextEditingController(text: h.holidayName);
      _description = TextEditingController(text: h.description);
      final start = parseDay(h.raw['holidayDate']);
      final end = parseDay(h.raw['holidayEndDate']) ?? start;
      if (start != null && end != null) {
        _start = start;
        _end = end;
      }
      _type = h.holidayType.isEmpty ? null : h.holidayType;
      _branch = h.branchId.isEmpty ? null : h.branchId;
      _status = h.status.isEmpty ? 'Active' : h.status;
    } else {
      _holidayId = TextEditingController(
        text: nextPrefixedId([for (final x in _settings.holidays) x.raw], 'holidayId', 'HOL'),
      );
      _name = TextEditingController();
      _description = TextEditingController();
      final active = _settings.activeBranches;
      _branch = active.isEmpty ? null : active.first.optionValue;
      final today = dayOnly(DateTime.now());
      final todayTaken =
          _branch != null &&
          _branch!.isNotEmpty &&
          holidayOverlaps(_settings.holidays, _branch!, ymd(today), ymd(today));
      if (!todayTaken) {
        _start = today;
        _end = today;
      }
      _type = _settings.holidayTypes.isNotEmpty ? _settings.holidayTypes.first : 'National Holiday';
      _status = 'Active';
    }
  }

  @override
  void dispose() {
    _holidayId.dispose();
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  /// `branchDistrictOptions` (active branches), plus the edited holiday's
  /// own branch when it is no longer listed.
  List<(String, String)> get _branchOptions {
    final options = [for (final b in _settings.activeBranches) (b.optionValue, b.optionLabel)];
    final current = _branch;
    if (current != null && current.isNotEmpty && !options.any((o) => o.$1 == current)) {
      final h = widget.editing;
      options.add((current, h == null ? current : (h.branchLabel == '—' ? current : h.branchLabel)));
    }
    return options;
  }

  /// `usedHolidayDatesForBranch` for the chosen branch.
  Set<String> get _used => usedHolidayDates(_settings.holidays, _branch, editingKey: _editingKey);

  /// `isHolidayDateDisabled`: past days and days another holiday of the
  /// branch covers.
  bool _selectable(DateTime day, Set<String> used, DateTime today) =>
      !dayOnly(day).isBefore(today) && !used.contains(ymd(day));

  Future<DateTime?> _pickDay({required DateTime? current, required DateTime from}) async {
    final today = dayOnly(DateTime.now());
    final used = _used;
    final first = from.isBefore(today) ? today : dayOnly(from);
    final last = DateTime(today.year + 5, 12, 31);
    // showDatePicker needs a selectable initial day.
    DateTime? initial;
    final seed = current != null && !current.isBefore(first) ? dayOnly(current) : first;
    for (var d = seed; !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 1)) {
      if (_selectable(d, used, today)) {
        initial = d;
        break;
      }
    }
    if (initial == null) return null;
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      selectableDayPredicate: (d) => _selectable(d, used, today),
    );
  }

  Future<void> _pickStart() async {
    final d = await _pickDay(current: _start, from: DateTime.now());
    if (d == null || !mounted) return;
    setState(() {
      _start = d;
      if (_end == null || _end!.isBefore(d)) _end = d;
    });
  }

  Future<void> _pickEnd() async {
    final d = await _pickDay(current: _end, from: _start ?? DateTime.now());
    if (d == null || !mounted) return;
    setState(() {
      _end = d;
      _start ??= d;
    });
  }

  /// The Branch select's onChange: a picked range the new branch already
  /// covers is cleared.
  void _onBranch(String? next) {
    setState(() {
      _branch = next;
      final s = _start;
      if (s != null && next != null) {
        final taken = holidayOverlaps(_settings.holidays, next, ymd(s), ymd(_end ?? s), editingKey: _editingKey);
        if (taken) {
          _start = null;
          _end = null;
        }
      }
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final value = _branch ?? '';
    final selected = _settings.branchFor(value);
    final branchId = selected == null
        ? value
        : (selected.branchId.isNotEmpty ? selected.branchId : jsText(jsOr(selected.raw['id'], value)));
    final label = selected == null
        ? 'this branch'
        : (selected.district.isNotEmpty
              ? selected.district
              : (selected.branchName.isNotEmpty ? selected.branchName : 'this branch'));
    final problem = holidaySaveError(
      start: _start,
      end: _end,
      today: DateTime.now(),
      holidays: _settings.holidays,
      branchId: branchId,
      branchLabel: label,
      editingKey: _editingKey,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final body = holidayPayload(
      holidayId: _holidayId.text,
      holidayName: _name.text,
      start: _start!,
      end: _end ?? _start!,
      holidayType: _type,
      branchValue: value,
      branch: selected,
      description: _description.text,
      status: _status,
      holidayTypes: _settings.holidayTypes,
    );
    setState(() => _saving = true);
    try {
      final repo = HrRepository.of(context);
      final key = _editingKey;
      final res = key == null ? await repo.createHoliday(body) : await repo.updateHoliday(key, body);
      if (!mounted) return;
      final verb = key == null ? 'added' : 'updated';
      Navigator.of(context).pop(SettingsSaveResult('Holiday "${body['holidayName']}" $verb.', res));
    } catch (e) {
      if (mounted) {
        setState(() => _error = _errorMessage(e, 'Failed to save holiday.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branchOptions = _branchOptions;
    final types = [..._settings.holidayTypes, if (_type != null && !_settings.holidayTypes.contains(_type)) _type!];
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsTextField(controller: _holidayId, label: 'Holiday ID', enabled: false),
          const SizedBox(height: 12),
          SettingsTextField(
            controller: _name,
            label: 'Holiday Name',
            hint: 'e.g. Pongal Festival',
            requiredMessage: 'Enter holiday name',
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 12),
          _HolidayDatesField(
            start: _start,
            end: _end,
            onStart: _saving ? null : _pickStart,
            onEnd: _saving ? null : _pickEnd,
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Holiday Type',
            hint: 'Select type',
            value: _type,
            items: types,
            required: true,
            requiredMessage: 'Select holiday type',
            onChanged: (v) => setState(() => _type = v),
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Branch',
            hint: branchOptions.isEmpty ? 'No active branches configured' : 'Select branch',
            value: _branch,
            items: [for (final o in branchOptions) o.$1],
            itemLabel: (v) => branchOptions.firstWhere((o) => o.$1 == v, orElse: () => (v, v)).$2,
            required: true,
            requiredMessage: 'Select branch',
            onChanged: _onBranch,
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Status',
            hint: 'Select status',
            value: _status,
            items: hrSettingStatuses,
            required: true,
            requiredMessage: 'Please enter Status',
            onChanged: (v) => setState(() => _status = v),
          ),
          const SizedBox(height: 12),
          SettingsTextField(
            controller: _description,
            label: 'Description',
            hint: 'Optional holiday description or notes',
            maxLines: 2,
          ),
          if (_error != null) ...[const SizedBox(height: 14), _SheetNotice(_error!)],
          const SizedBox(height: 16),
          _SheetButtons(
            label: widget.editing == null ? 'Save Holiday' : 'Update Holiday',
            saving: _saving,
            onSave: _save,
          ),
        ],
      ),
    );
  }
}

/// "Holiday Date(s)": the RangePicker's Start date / End date as two
/// pickers (DD-MM-YYYY), with the field's required rule.
class _HolidayDatesField extends StatelessWidget {
  const _HolidayDatesField({required this.start, required this.end, this.onStart, this.onEnd});
  final DateTime? start;
  final DateTime? end;
  final VoidCallback? onStart;
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget box(String hint, DateTime? value, VoidCallback? onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.event_outlined, size: 20)),
        child: Text(
          value == null ? '' : _dmyDash.format(value),
          style: AppFonts.panel(size: 14.5, color: c.textPrimary),
        ),
      ),
    );

    return FormField<DateTime>(
      key: ValueKey('holiday-dates-$start-$end'),
      initialValue: start,
      validator: (_) => start == null ? 'Select holiday date or date range' : null,
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Holiday Date(s) *',
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
          ),
          const SizedBox(height: 6),
          FieldPair(box('Start date', start, onStart), box('End date', end, onEnd)),
          if (state.hasError)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 12),
              child: Text(state.errorText!, style: AppFonts.panel(size: 12, color: c.danger)),
            ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Filter Data (FilterDataBar's advanced conditions)
// ═══════════════════════════════════════════════════════════════════════════

class _Draft {
  _Draft(this.field, String value) : controller = TextEditingController(text: value);
  String field;
  final TextEditingController controller;
  String? selected;
}

/// The "Filter Data" modal. Pops the valid conditions on Apply and an empty
/// list on Clear Filters; null when dismissed.
class FilterConditionsSheet extends StatefulWidget {
  const FilterConditionsSheet({super.key, required this.initial});
  final List<SettingsCondition> initial;

  @override
  State<FilterConditionsSheet> createState() => _FilterConditionsSheetState();
}

class _FilterConditionsSheetState extends State<FilterConditionsSheet> {
  late final List<_Draft> _drafts = [
    for (final c in widget.initial)
      _Draft(c.field, _isSelect(c.field) ? '' : c.value)..selected = _isSelect(c.field) ? c.value : null,
  ];

  static bool _isSelect(String field) => field == 'status';

  static String _labelOf(String field) =>
      settingsFilterFields.firstWhere((f) => f.$1 == field, orElse: () => settingsFilterFields.first).$2;

  @override
  void dispose() {
    for (final d in _drafts) {
      d.controller.dispose();
    }
    super.dispose();
  }

  String _valueOf(_Draft d) => _isSelect(d.field) ? (d.selected ?? '') : d.controller.text;

  void _apply() {
    Navigator.of(context).pop([
      for (final d in _drafts)
        if (d.field.isNotEmpty && _valueOf(d).trim().isNotEmpty) SettingsCondition(d.field, _valueOf(d)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final count = _drafts.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (count > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Pill('$count ${count == 1 ? 'filter' : 'filters'}', color: c.action, dense: true),
          ),
        if (count == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
            child: Column(
              children: [
                Icon(Icons.filter_alt_outlined, size: 32, color: c.textSubtle),
                const SizedBox(height: 10),
                Text(
                  'No filters added yet',
                  style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Add a condition below to filter HR settings',
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 12.5, color: c.textMuted),
                ),
              ],
            ),
          )
        else
          for (final d in _drafts) ...[const SizedBox(height: 10), _conditionCard(d)],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => setState(() => _drafts.add(_Draft(settingsFilterFields.first.$1, ''))),
          style: OutlinedButton.styleFrom(
            foregroundColor: c.action,
            backgroundColor: c.actionSoft,
            side: BorderSide(color: c.actionBorder),
            minimumSize: const Size.fromHeight(42),
          ),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Filter Condition'),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(const <SettingsCondition>[]),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Clear Filters'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _apply,
                style: FilledButton.styleFrom(
                  backgroundColor: c.action,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(42),
                ),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: const Text('Apply'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _conditionCard(_Draft d) {
    final c = context.panel;
    final label = _labelOf(d.field);
    return Container(
      key: ObjectKey(d),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 12),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Field', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
              ),
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 16, color: c.danger),
                onPressed: () => setState(() {
                  _drafts.remove(d);
                  d.controller.dispose();
                }),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: PanelDropdown<String>(
              key: ValueKey('field-${identityHashCode(d)}'),
              label: 'Field',
              hint: 'Search fields...',
              value: d.field,
              items: [for (final f in settingsFilterFields) f.$1],
              itemLabel: (k) => '${_labelOf(k)} ($k)',
              onChanged: (v) => setState(() {
                d.field = v ?? settingsFilterFields.first.$1;
                d.controller.clear();
                d.selected = null;
              }),
            ),
          ),
          const SizedBox(height: 8),
          const Align(
            alignment: Alignment.centerLeft,
            child: Pill('IS', color: tagOrange, dense: true),
          ),
          const SizedBox(height: 8),
          Text('Value', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: _isSelect(d.field)
                ? PanelDropdown<String>(
                    key: ValueKey('value-${identityHashCode(d)}-${d.field}'),
                    label: 'Value',
                    hint: 'Select $label',
                    value: d.selected,
                    items: hrSettingStatuses,
                    onChanged: (v) => setState(() => d.selected = v),
                  )
                : TextField(
                    controller: d.controller,
                    decoration: InputDecoration(isDense: true, hintText: 'Enter $label...'),
                  ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Event Template (HrSettings.jsx — /hr/calendar/events)
// ═══════════════════════════════════════════════════════════════════════════

/// The Add / Edit Event Template modal. Pops a [SettingsSaveResult] once saved.
class EventTemplateForm extends StatefulWidget {
  const EventTemplateForm({super.key, required this.settings, this.editing});
  final HrSettingsData settings;
  final HrEvent? editing;

  @override
  State<EventTemplateForm> createState() => _EventTemplateFormState();
}

class _EventTemplateFormState extends State<EventTemplateForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _description;
  late String _eventType;
  late String _status;
  late String _branchId;
  DateTime? _start;
  DateTime? _end;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    final today = dayOnly(DateTime.now());
    _title = TextEditingController(text: e?.title ?? '');
    _description = TextEditingController(text: e?.description ?? '');
    _eventType = e == null || e.eventType.isEmpty ? 'Company Event' : e.eventType;
    _status = e == null || e.status.isEmpty ? 'Active' : e.status;
    _branchId = e?.branchId ?? '';
    _start = e?.startDay ?? today;
    _end = e?.endDay ?? _start;
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDay({required bool isStart}) async {
    final current = isStart ? _start : (_end ?? _start);
    final first = isStart ? DateTime(2020) : (_start ?? DateTime(2020));
    final initial = current != null && !current.isBefore(first) ? current : first;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: DateTime(2035, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _start = dayOnly(picked);
        if (_end == null || _end!.isBefore(_start!)) _end = _start;
      } else {
        _end = dayOnly(picked);
        _start ??= _end;
      }
    });
  }

  List<(String, String)> get _branchOptions {
    final out = <(String, String)>[('', 'All Branches')];
    for (final b in widget.settings.branches) {
      final id = b.branchId.isNotEmpty ? b.branchId : jsText(b.raw['id']);
      if (id.isNotEmpty && !out.any((o) => o.$1 == id)) {
        out.add((id, b.branchName.isNotEmpty ? b.branchName : id));
      }
    }
    if (_branchId.isNotEmpty && !out.any((o) => o.$1 == _branchId)) {
      out.add((_branchId, widget.editing?.branchName ?? _branchId));
    }
    return out;
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final branchObj = _branchId.isEmpty ? null : widget.settings.branchFor(_branchId);
    final body = eventPayload(
      title: _title.text,
      eventType: _eventType,
      start: _start,
      end: _end,
      branchId: _branchId,
      branch: branchObj,
      status: _status,
      description: _description.text,
    );
    setState(() => _saving = true);
    try {
      final repo = HrRepository.of(context);
      final editing = widget.editing;
      final res = editing == null ? await repo.createHrEvent(body) : await repo.updateHrEvent(editing.key, body);
      if (!mounted) return;
      final verb = editing == null ? 'created' : 'updated';
      Navigator.of(context).pop(SettingsSaveResult('Event "${body['title']}" $verb and synced with HR Calendar.', res));
    } catch (e) {
      if (mounted) setState(() => _error = _errorMessage(e, 'Failed to save event template.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final types = [...hrEventTypes, if (!hrEventTypes.contains(_eventType)) _eventType];
    final branchOptions = _branchOptions;
    Widget dateBox(String hint, DateTime? value, VoidCallback? onTap) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.event_outlined, size: 20)),
        child: Text(value == null ? '' : _dmyDash.format(value), style: AppFonts.panel(size: 14.5, color: c.textPrimary)),
      ),
    );

    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsTextField(
            controller: _title,
            label: 'Event Title',
            hint: 'e.g. Annual Townhall / Safety Training',
            requiredMessage: 'Enter event title',
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 12),
          FieldPair(
            PanelDropdown<String>(
              label: 'Event Type',
              value: _eventType,
              items: types,
              required: true,
              requiredMessage: 'Select event type',
              onChanged: (v) => setState(() => _eventType = v ?? 'Company Event'),
            ),
            PanelDropdown<String>(
              label: 'Status',
              value: _status,
              items: hrSettingStatuses,
              required: true,
              requiredMessage: 'Select status',
              onChanged: (v) => setState(() => _status = v ?? 'Active'),
            ),
          ),
          const SizedBox(height: 12),
          FormField<DateTime>(
            key: ValueKey('event-dates-$_start-$_end'),
            initialValue: _start,
            validator: (_) => _start == null ? 'Select event date(s)' : null,
            builder: (state) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Event Date(s) *', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
                const SizedBox(height: 6),
                FieldPair(
                  dateBox('Start date', _start, _saving ? null : () => _pickDay(isStart: true)),
                  dateBox('End date', _end, _saving ? null : () => _pickDay(isStart: false)),
                ),
                if (state.hasError)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 12),
                    child: Text(state.errorText!, style: AppFonts.panel(size: 12, color: c.danger)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Branch',
            value: _branchId,
            items: [for (final o in branchOptions) o.$1],
            itemLabel: (v) => branchOptions.firstWhere((o) => o.$1 == v, orElse: () => (v, 'All Branches')).$2,
            onChanged: (v) => setState(() => _branchId = v ?? ''),
          ),
          const SizedBox(height: 12),
          SettingsTextField(
            controller: _description,
            label: 'Description',
            hint: 'Optional event details shown on HR Calendar...',
            maxLines: 3,
          ),
          if (_error != null) ...[const SizedBox(height: 14), _SheetNotice(_error!)],
          const SizedBox(height: 16),
          _SheetButtons(
            label: widget.editing == null ? 'Create Event' : 'Update Event',
            saving: _saving,
            onSave: _save,
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Incentive Settings (HrSettings.jsx — PUT /hr/salary/incentive-settings)
// ═══════════════════════════════════════════════════════════════════════════

/// The "Incentive Settings" modal. Pops the updated settings list on save.
class IncentiveSettingsSheet extends StatefulWidget {
  const IncentiveSettingsSheet({super.key, required this.initial});
  final List<IncentiveSettingItem> initial;

  @override
  State<IncentiveSettingsSheet> createState() => _IncentiveSettingsSheetState();
}

class _IncentiveSettingsSheetState extends State<IncentiveSettingsSheet> {
  final _form = GlobalKey<FormState>();
  late final List<TextEditingController> _pctControllers = [
    for (final s in widget.initial) TextEditingController(text: numText(s.percentage)),
  ];
  late final List<bool> _enabled = [for (final s in widget.initial) s.enabled];
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _pctControllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;

    final next = <IncentiveSettingItem>[];
    for (var i = 0; i < widget.initial.length; i++) {
      final base = widget.initial[i];
      final pct = num.tryParse(_pctControllers[i].text.trim()) ?? base.percentage;
      next.add(base.copyWith(percentage: clampInput(pct, min: 0, max: 100), enabled: _enabled[i]));
    }
    if (!next.any((s) => s.enabled)) {
      setState(() => _error = 'Please keep at least one incentive type enabled.');
      return;
    }

    setState(() => _saving = true);
    try {
      await HrRepository.of(context).updateIncentiveSettings({
        'settings': [for (final s in next) s.toJson()],
      });
      if (!mounted) return;
      Navigator.of(context).pop(next);
    } catch (e) {
      if (mounted) setState(() => _error = _errorMessage(e, 'Failed to save incentive settings.'));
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
          for (var i = 0; i < widget.initial.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _settingRow(i, widget.initial[i]),
          ],
          if (_error != null) ...[const SizedBox(height: 14), _SheetNotice(_error!)],
          const SizedBox(height: 16),
          _SheetButtons(label: 'Save Settings', saving: _saving, onSave: _save),
        ],
      ),
    );
  }

  Widget _settingRow(int index, IncentiveSettingItem item) {
    final c = context.panel;
    final schema = incentiveTypeFieldSchema(item.type);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.type, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
                    const SizedBox(height: 2),
                    Text(
                      'Fields: ${schema.targetLabel} / ${schema.achievedLabel}',
                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Allow', style: AppFonts.panel(size: 11, color: c.textMuted)),
                  Switch(
                    value: _enabled[index],
                    onChanged: _saving ? null : (v) => setState(() => _enabled[index] = v),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          SettingsNumberField(
            controller: _pctControllers[index],
            label: 'Incentive %',
            hint: '0 - 100',
            requiredMessage: 'Enter %',
            min: 0,
            max: 100,
            decimal: true,
            suffixText: '%',
          ),
        ],
      ),
    );
  }
}
