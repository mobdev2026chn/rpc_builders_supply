import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/uploads.dart';
import '../../../../widgets/common.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import 'assets_models.dart';

// Mobile forms of the web pieces the Assets page uses: FilterDataBar (search,
// FromToDatePicker, "Filter Data" conditions modal, Reset), antd Select with
// search / SelectWithAdd, the month DatePicker and paged tables.

// ─── Filter bar ───────────────────────────────────────────────────────────────

final _rangeFmt = DateFormat('dd MMM yyyy');

/// FromToDatePicker's presets.
List<(String, DateTimeRange)> fromToPresets([DateTime? now]) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  DateTimeRange back(int days) => DateTimeRange(
    start: today.subtract(Duration(days: days)),
    end: today,
  );
  return [
    ('Today', DateTimeRange(start: today, end: today)),
    ('Last 7 Days', back(6)),
    ('This Month', DateTimeRange(start: DateTime(n.year, n.month), end: DateTime(n.year, n.month + 1, 0))),
    ('Last 30 Days', back(29)),
    ('Last 45 Days', back(44)),
  ];
}

/// Search field, From / To date range, the conditions button (with its count)
/// and Reset — the toolbar of FilterDataBar.
class AssetFilterBar extends StatelessWidget {
  const AssetFilterBar({
    super.key,
    required this.search,
    required this.onSearch,
    required this.range,
    required this.onRange,
    required this.conditionCount,
    required this.onConditions,
    required this.onReset,
  });

  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final DateTimeRange? range;
  final ValueChanged<DateTimeRange?> onRange;
  final int conditionCount;
  final VoidCallback onConditions;
  final VoidCallback onReset;

  Future<void> _pickRange(BuildContext context) async {
    final c = context.panel;
    final picked = await showModalBottomSheet<(bool, DateTimeRange?)>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: c.bgCard,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, r) in fromToPresets())
              ListTile(title: Text(label), onTap: () => Navigator.pop(ctx, (true, r))),
            ListTile(
              leading: const Icon(Icons.date_range_outlined),
              title: const Text('Custom range'),
              onTap: () async {
                final now = DateTime.now();
                final res = await showCompactDateRangePicker(
                  ctx,
                  firstDate: DateTime(now.year - 10),
                  lastDate: DateTime(now.year + 10),
                  initialRange: range,
                );
                if (!ctx.mounted || res == null) return;
                Navigator.pop(ctx, (true, res.cleared ? null : res.range));
              },
            ),
            if (range != null)
              ListTile(
                leading: Icon(Icons.close_rounded, color: c.danger),
                title: Text('Clear', style: TextStyle(color: c.danger)),
                onTap: () => Navigator.pop(ctx, (true, null)),
              ),
          ],
        ),
      ),
    );
    if (picked != null && picked.$1) onRange(picked.$2);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = conditionCount > 0;
    final r = range;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          TextField(
            controller: search,
            onChanged: onSearch,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search asset, serial, employee...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        search.clear();
                        onSearch('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickRange(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: r == null ? c.textMuted : c.textPrimary,
                    side: BorderSide(color: c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: Text(
                    r == null ? 'From Date → To Date' : '${_rangeFmt.format(r.start)} → ${_rangeFmt.format(r.end)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w500),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Badge(
                isLabelVisible: active,
                backgroundColor: c.action,
                label: Text('$conditionCount'),
                child: IconButton.outlined(
                  tooltip: 'Filter Data (Advanced Conditions)',
                  onPressed: onConditions,
                  style: IconButton.styleFrom(
                    backgroundColor: active ? c.action : null,
                    foregroundColor: active ? Colors.white : c.textSecondary,
                    side: BorderSide(color: active ? c.action : c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.filter_alt_outlined, size: 20),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: onReset,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  side: BorderSide(color: c.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reset'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The "Filter Data" modal: draft conditions, Add Filter Condition, Clear
/// Filters / Apply. Returns the conditions to apply, or null when dismissed.
Future<List<FilterCondition>?> showAssetConditionsSheet(
  BuildContext context, {
  required List<AssetFilterField> fields,
  required List<FilterCondition> applied,
}) {
  return showModalBottomSheet<List<FilterCondition>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _ConditionsSheet(fields: fields, applied: applied),
  );
}

class _Draft {
  _Draft(this.field, this.value) : text = TextEditingController(text: value);
  String field;
  String value;
  final TextEditingController text;
}

class _ConditionsSheet extends StatefulWidget {
  const _ConditionsSheet({required this.fields, required this.applied});
  final List<AssetFilterField> fields;
  final List<FilterCondition> applied;

  @override
  State<_ConditionsSheet> createState() => _ConditionsSheetState();
}

class _ConditionsSheetState extends State<_ConditionsSheet> {
  late final List<_Draft> _drafts = [for (final c in widget.applied) _Draft(c.field, c.value)];

  @override
  void dispose() {
    for (final d in _drafts) {
      d.text.dispose();
    }
    super.dispose();
  }

  AssetFilterField _meta(String key) =>
      widget.fields.firstWhere((f) => f.key == key, orElse: () => widget.fields.first);

  void _apply() {
    Navigator.pop(context, [
      for (final d in _drafts)
        if (d.field.isNotEmpty && d.value.trim().isNotEmpty) FilterCondition(d.field, d.value),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Row(
                children: [
                  Icon(Icons.filter_alt_outlined, color: c.action, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Filter Data',
                    style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  const SizedBox(width: 8),
                  if (_drafts.isNotEmpty)
                    Pill(
                      '${_drafts.length} ${_drafts.length == 1 ? 'filter' : 'filters'}',
                      color: tagOrange,
                      dense: true,
                    ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                children: [
                  if (_drafts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          Icon(Icons.filter_alt_outlined, size: 32, color: c.textMuted),
                          const SizedBox(height: 8),
                          Text(
                            'No filters added yet',
                            style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Add a condition below to filter assets',
                            textAlign: TextAlign.center,
                            style: AppFonts.panel(size: 12.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  for (final d in _drafts) _conditionCard(d),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _drafts.add(_Draft(widget.fields.first.key, ''))),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(42),
                  foregroundColor: c.action,
                  backgroundColor: c.actionSoft,
                  side: BorderSide(color: c.actionBorder),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Filter Condition'),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, const <FilterCondition>[]),
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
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
                          minimumSize: const Size.fromHeight(44),
                        ),
                        icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                        label: const Text('Apply'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conditionCard(_Draft d) {
    final c = context.panel;
    final meta = _meta(d.field);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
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
                child: PanelDropdown<String>(
                  key: ValueKey('field-${identityHashCode(d)}-${d.field}'),
                  label: 'Field',
                  value: d.field,
                  items: [for (final f in widget.fields) f.key],
                  itemLabel: (k) {
                    final f = widget.fields.firstWhere((x) => x.key == k);
                    return '${f.label} (${f.key})';
                  },
                  onChanged: (v) => setState(() {
                    d.field = v ?? d.field;
                    d.value = '';
                    d.text.clear();
                  }),
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: () => setState(() {
                  _drafts.remove(d);
                  d.text.dispose();
                }),
                icon: Icon(Icons.close_rounded, size: 18, color: c.danger),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Pill('IS', color: tagOrange, dense: true),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: meta.type == FilterFieldType.select
                ? SearchSelectField(
                    key: ValueKey('value-${identityHashCode(d)}-${d.field}'),
                    label: 'Value',
                    hint: 'Select ${meta.label}',
                    title: meta.label,
                    value: d.value.isEmpty ? null : d.value,
                    options: meta.options,
                    clearable: true,
                    onChanged: (v) => setState(() => d.value = v ?? ''),
                  )
                : TextField(
                    controller: d.text,
                    onChanged: (v) => d.value = v,
                    decoration: InputDecoration(labelText: 'Value', hintText: 'Enter ${meta.label}...'),
                  ),
          ),
        ],
      ),
    );
  }
}

// ─── Searchable select (antd Select showSearch / SelectWithAdd) ──────────────

/// Read-only field that opens a searchable option sheet. [options] are
/// (label, value) pairs; with [onAdd] the sheet ends in the SelectWithAdd
/// "Add a new option" row.
class SearchSelectField extends StatelessWidget {
  const SearchSelectField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.title,
    this.hint,
    this.required = false,
    this.requiredMessage,
    this.enabled = true,
    this.clearable = false,
    this.onAdd,
    this.icon,
  });

  final String label;
  final String? value;
  final List<(String, String)> options;
  final ValueChanged<String?> onChanged;
  final String? title;
  final String? hint;
  final bool required;
  final String? requiredMessage;
  final bool enabled;
  final bool clearable;
  final IconData? icon;

  /// Called with the typed option; the sheet then selects it.
  final void Function(String option)? onAdd;

  String _labelOf(String? v) {
    if (v == null) return '';
    for (final o in options) {
      if (o.$2 == v) return o.$1;
    }
    return v;
  }

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.panel.bgCard,
      builder: (_) => _SearchSheet(title: title ?? label, options: options, selected: value, onAdd: onAdd),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = _labelOf(value);
    return FormField<String>(
      key: ValueKey('$label-$value-${options.length}'),
      initialValue: value,
      validator: (_) =>
          required && (value == null || value!.isEmpty) ? (requiredMessage ?? 'Please select $label') : null,
      builder: (state) => InkWell(
        onTap: enabled ? () => _open(context) : null,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            hintText: hint,
            enabled: enabled,
            errorText: state.errorText,
            prefixIcon: icon == null ? null : Icon(icon, size: 20),
            suffixIcon: clearable && text.isNotEmpty && enabled
                ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null))
                : Icon(Icons.arrow_drop_down_rounded, color: enabled ? c.textMuted : c.textSubtle),
          ),
          child: Text(
            text.isEmpty ? (hint ?? '') : text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(
              size: 14.5,
              color: text.isEmpty ? c.textSubtle : (enabled ? c.textPrimary : c.textMuted),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({required this.title, required this.options, required this.selected, this.onAdd});
  final String title;
  final List<(String, String)> options;
  final String? selected;
  final void Function(String option)? onAdd;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  String _q = '';
  final _add = TextEditingController();

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  /// SelectWithAdd's `addOption`: reuse a same-named option, else add it.
  void _addOption() {
    final label = _add.text.trim();
    if (label.isEmpty) return;
    final existing = widget.options.where((o) => o.$2.trim().toLowerCase() == label.toLowerCase()).firstOrNull;
    final value = existing?.$2 ?? label;
    widget.onAdd!(value);
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final list = widget.options.where((o) => q.isEmpty || o.$1.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  PanelSearchField(hint: 'Search', debounce: Duration.zero, onChanged: (v) => setState(() => _q = v)),
                ],
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? const MessageView(icon: Icons.search_off_rounded, title: 'No data')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final o = list[i];
                        final on = o.$2 == widget.selected;
                        return ListTile(
                          selected: on,
                          selectedTileColor: c.actionSoft,
                          selectedColor: c.textPrimary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          title: Text(
                            o.$1,
                            style: AppFonts.panel(size: 14, weight: on ? FontWeight.w600 : FontWeight.w400),
                          ),
                          trailing: on ? Icon(Icons.check_rounded, color: c.action) : null,
                          onTap: () => Navigator.pop(context, o.$2),
                        );
                      },
                    ),
            ),
            if (widget.onAdd != null)
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.borderSubtle)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _add,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _addOption(),
                          decoration: const InputDecoration(hintText: 'Add a new option', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _add.text.trim().isEmpty ? null : _addOption,
                        style: FilledButton.styleFrom(backgroundColor: c.action),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Month picker (DatePicker picker="month", format "MMM YYYY") ──────────────

final _monthFmt = DateFormat('MMM yyyy');

Future<DateTime?> showMonthPickerDialog(BuildContext context, DateTime initial) {
  return showDialog<DateTime>(
    context: context,
    builder: (_) => _MonthDialog(initial: initial),
  );
}

class _MonthDialog extends StatefulWidget {
  const _MonthDialog({required this.initial});
  final DateTime initial;

  @override
  State<_MonthDialog> createState() => _MonthDialogState();
}

class _MonthDialogState extends State<_MonthDialog> {
  late int _year = widget.initial.year;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      title: Row(
        children: [
          IconButton(onPressed: () => setState(() => _year--), icon: const Icon(Icons.chevron_left_rounded)),
          Expanded(child: Text('$_year', textAlign: TextAlign.center)),
          IconButton(onPressed: () => setState(() => _year++), icon: const Icon(Icons.chevron_right_rounded)),
        ],
      ),
      content: SizedBox(
        width: 300,
        child: GridView.count(
          shrinkWrap: true,
          crossAxisCount: 3,
          childAspectRatio: 2.1,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (var m = 1; m <= 12; m++)
              Builder(
                builder: (_) {
                  final on = _year == widget.initial.year && m == widget.initial.month;
                  return OutlinedButton(
                    onPressed: () => Navigator.pop(context, DateTime(_year, m)),
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      backgroundColor: on ? c.action : null,
                      foregroundColor: on ? Colors.white : c.textPrimary,
                      side: BorderSide(color: on ? c.action : c.border),
                    ),
                    child: Text(DateFormat('MMM').format(DateTime(_year, m))),
                  );
                },
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

/// Read-only month field ("Dec 2026") with the required check.
class MonthField extends StatelessWidget {
  const MonthField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.required = false,
  });
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool required;

  @override
  Widget build(BuildContext context) {
    final text = value == null ? '' : _monthFmt.format(value!);
    return FormField<DateTime>(
      key: ValueKey('$label-$text'),
      initialValue: value,
      validator: (_) => required && value == null ? 'Please enter $label' : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final picked = await showMonthPickerDialog(context, value ?? DateTime.now());
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            prefixIcon: const Icon(Icons.calendar_month_outlined, size: 20),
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

// ─── Small form pieces ────────────────────────────────────────────────────────

/// antd InputNumber: digits and one decimal point.
final amountInputFormatters = <TextInputFormatter>[FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))];

/// Read-only, greyed input (the web's `readOnly` auto-filled fields).
class ReadOnlyField extends StatelessWidget {
  const ReadOnlyField({super.key, required this.label, required this.value, this.required = false, this.hint});
  final String label;
  final String value;
  final bool required;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InputDecorator(
      isEmpty: value.isEmpty,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        hintText: hint,
        filled: true,
        fillColor: c.bgMuted,
      ),
      child: Text(
        value,
        style: AppFonts.panel(size: 14.5, weight: FontWeight.w600, color: c.textSecondary),
      ),
    );
  }
}

/// antd `Upload beforeUpload={() => false} maxCount={1}`: keeps one picked
/// file name (the web sends only the name, or nothing at all).
class SingleUploadField extends StatelessWidget {
  const SingleUploadField({
    super.key,
    required this.label,
    required this.buttonLabel,
    required this.fileName,
    required this.onChanged,
    this.imagesOnly = false,
  });

  final String label;
  final String buttonLabel;
  final String fileName;
  final ValueChanged<String> onChanged;
  final bool imagesOnly;

  Future<void> _pick(BuildContext context, {bool camera = false, bool document = false}) async {
    try {
      final List<PickedUpload> files = document ? await pickDocuments() : await pickImages(camera: camera);
      if (files.isNotEmpty) onChanged(files.first.name);
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not open the picker: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 6),
        if (fileName.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
            decoration: BoxDecoration(
              color: c.bgMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Icon(Icons.attach_file_rounded, size: 16, color: c.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 13, color: c.textPrimary),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove file',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onChanged(''),
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.danger),
                ),
              ],
            ),
          ),
        if (fileName.isEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _pick(context),
                icon: const Icon(Icons.upload_rounded, size: 18),
                label: Text(buttonLabel),
              ),
              OutlinedButton.icon(
                onPressed: () => _pick(context, camera: true),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Camera'),
              ),
              if (!imagesOnly)
                OutlinedButton.icon(
                  onPressed: () => _pick(context, document: true),
                  icon: const Icon(Icons.attach_file_rounded, size: 18),
                  label: const Text('File'),
                ),
            ],
          ),
      ],
    );
  }
}

/// Info strip (antd `Alert type="info"`) with an optional description line.
class InfoAlert extends StatelessWidget {
  const InfoAlert({super.key, required this.message, this.description});
  final String message;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.info.withValues(alpha: c.isDark ? 0.14 : 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.info.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: c.info),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, height: 1.35, color: c.textPrimary),
                ),
                if (description != null && description!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(description!, style: AppFonts.panel(size: 12.5, height: 1.35, color: c.textSecondary)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Paged block (an antd Table inside a scrolling tab) ──────────────────────

/// Rows [pageSize] at a time with the table's "1-6 of N" pager; not
/// scrollable itself, so a tab can stack two of them.
class PagedBlock<T> extends StatefulWidget {
  const PagedBlock({
    super.key,
    required this.items,
    required this.itemBuilder,
    required this.empty,
    this.pageSize = 10,
  });
  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Widget empty;
  final int pageSize;

  @override
  State<PagedBlock<T>> createState() => _PagedBlockState<T>();
}

class _PagedBlockState<T> extends State<PagedBlock<T>> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final total = widget.items.length;
    if (total == 0) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: widget.empty);
    }
    final pages = (total / widget.pageSize).ceil();
    final page = _page.clamp(0, pages - 1);
    final start = page * widget.pageSize;
    final end = (start + widget.pageSize).clamp(0, total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = start; i < end; i++) ...[
          if (i > start) const SizedBox(height: 8),
          widget.itemBuilder(context, widget.items[i]),
        ],
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text('${start + 1}-$end of $total', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ),
            IconButton(
              tooltip: 'Previous page',
              onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Text('${page + 1} / $pages', style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
            IconButton(
              tooltip: 'Next page',
              onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

/// The orange monospace record code of every table's first column.
class CodeText extends StatelessWidget {
  const CodeText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppFonts.mono(size: 12.5, weight: FontWeight.w700, color: const Color(0xFFEA580C)),
  );
}
