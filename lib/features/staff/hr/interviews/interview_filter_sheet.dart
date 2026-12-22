import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import 'interview_models.dart';

// The "Filter Data" modal of the web's FilterDataBar: a list of
// Field IS Value conditions, "Add Filter Condition", "Clear Filters" and
// "Apply". Returns the applied conditions (empty after Clear), or null when
// dismissed.

Future<List<FilterCondition>?> showInterviewFilterSheet(BuildContext context, List<FilterCondition> applied) {
  return showModalBottomSheet<List<FilterCondition>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _FilterSheet(initial: [for (final c in applied) c.copy()]),
  );
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial});
  final List<FilterCondition> initial;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final List<FilterCondition> _draft = widget.initial;

  void _add() => setState(() => _draft.add(FilterCondition(interviewFilterFields.first.key)));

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
                  if (_draft.isNotEmpty)
                    Pill('${_draft.length} ${_draft.length == 1 ? 'filter' : 'filters'}', color: c.action, dense: true),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
                children: [
                  if (_draft.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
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
                            'Add a condition below to filter interviews',
                            textAlign: TextAlign.center,
                            style: AppFonts.panel(size: 12.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final cond in _draft)
                      _ConditionCard(
                        key: ObjectKey(cond),
                        condition: cond,
                        onChanged: () => setState(() {}),
                        onRemove: () => setState(() => _draft.remove(cond)),
                      ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _add,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.action,
                      backgroundColor: c.actionSoft,
                      side: BorderSide(color: c.actionBorder),
                      minimumSize: const Size.fromHeight(42),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Filter Condition'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.pop(context, <FilterCondition>[]),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                          icon: const Icon(Icons.close_rounded, size: 18),
                          label: const Text('Clear Filters'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => Navigator.pop(context, validConditions(_draft)),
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One condition: Field select, the "IS" tag and a value input that follows
/// the field's type (text, select or date).
class _ConditionCard extends StatefulWidget {
  const _ConditionCard({super.key, required this.condition, required this.onChanged, required this.onRemove});
  final FilterCondition condition;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  State<_ConditionCard> createState() => _ConditionCardState();
}

class _ConditionCardState extends State<_ConditionCard> {
  late final _text = TextEditingController(text: widget.condition.value);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _setField(String? key) {
    if (key == null || key == widget.condition.field) return;
    widget.condition
      ..field = key
      ..value = '';
    _text.clear();
    widget.onChanged();
  }

  void _setValue(String v) {
    widget.condition.value = v;
    widget.onChanged();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final current = DateTime.tryParse(widget.condition.value);
    final d = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
    );
    if (d != null) _setValue(DateFormat('yyyy-MM-dd').format(d));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final cond = widget.condition;
    final meta = interviewFilterField(cond.field) ?? interviewFilterFields.first;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 12),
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
                onPressed: widget.onRemove,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: PanelDropdown<String>(
              label: 'Field',
              value: meta.key,
              items: [for (final f in interviewFilterFields) f.key],
              itemLabel: (k) {
                final f = interviewFilterField(k)!;
                return '${f.label} ($k)';
              },
              onChanged: _setField,
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Pill('IS', color: c.action, dense: true),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: switch (meta.type) {
              FilterFieldType.select => PanelDropdown<String>(
                key: ValueKey('sel-${cond.field}'),
                label: 'Value',
                hint: 'Select ${meta.label}',
                value: cond.value.isEmpty ? null : cond.value,
                items: meta.options,
                onChanged: (v) => _setValue(v ?? ''),
              ),
              FilterFieldType.date => InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  isEmpty: cond.value.isEmpty,
                  decoration: InputDecoration(
                    labelText: 'Value',
                    prefixIcon: const Icon(Icons.event_outlined, size: 20),
                    suffixIcon: cond.value.isEmpty
                        ? null
                        : IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => _setValue('')),
                  ),
                  child: Text(cond.value, style: AppFonts.panel(size: 14.5, color: c.textPrimary)),
                ),
              ),
              FilterFieldType.text => TextField(
                controller: _text,
                onChanged: _setValue,
                decoration: InputDecoration(labelText: 'Value', hintText: 'Enter ${meta.label}...'),
              ),
            },
          ),
        ],
      ),
    );
  }
}
