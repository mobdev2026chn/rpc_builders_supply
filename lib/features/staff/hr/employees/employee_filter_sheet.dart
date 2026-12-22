import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import 'employee_models.dart';

// The "Filter Data" modal of the web's FilterDataBar on Employees.jsx: a
// list of Field IS Value conditions, "Add Filter Condition", "Clear
// Filters" and "Apply". Returns the applied conditions (empty after Clear),
// or null when dismissed.

Future<List<EmpCondition>?> showEmployeeFilterSheet(
  BuildContext context, {
  required List<EmpCondition> applied,
  required List<EmpFilterField> fields,
}) {
  return showModalBottomSheet<List<EmpCondition>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _FilterSheet(initial: [for (final c in applied) c.copy()], fields: fields),
  );
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial, required this.fields});
  final List<EmpCondition> initial;
  final List<EmpFilterField> fields;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final List<EmpCondition> _draft = widget.initial;

  void _add() => setState(() => _draft.add(EmpCondition(widget.fields.first.key)));

  /// `handleApply`: only conditions with a field and a value.
  void _apply() => Navigator.pop(context, [
    for (final c in _draft)
      if (c.field.isNotEmpty && c.value.trim().isNotEmpty) c,
  ]);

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
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                children: [
                  if (_draft.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          Icon(Icons.filter_alt_outlined, size: 32, color: c.textSubtle),
                          const SizedBox(height: 8),
                          Text(
                            'No filters added yet',
                            style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textSecondary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Add a condition below to filter employees',
                            textAlign: TextAlign.center,
                            style: AppFonts.panel(size: 12.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  for (final cond in _draft) ...[_conditionCard(cond), const SizedBox(height: 10)],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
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
                          onPressed: () => Navigator.pop(context, <EmpCondition>[]),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                          icon: const Icon(Icons.close_rounded, size: 18),
                          label: const Text('Clear Filters'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _apply,
                          style: FilledButton.styleFrom(
                            backgroundColor: c.action,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(44),
                          ),
                          child: const Text('Apply'),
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

  Widget _conditionCard(EmpCondition cond) {
    final c = context.panel;
    final meta = widget.fields.where((f) => f.key == cond.field).firstOrNull ?? widget.fields.first;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 12),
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
              Text(
                'Field',
                style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textMuted),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Remove condition',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: c.danger),
                onPressed: () => setState(() => _draft.remove(cond)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: PanelDropdown<String>(
              key: ValueKey('field-${identityHashCode(cond)}'),
              label: 'Field',
              value: meta.key,
              items: [for (final f in widget.fields) f.key],
              itemLabel: (k) => widget.fields.firstWhere((f) => f.key == k).label,
              onChanged: (k) => setState(() {
                cond.field = k ?? meta.key;
                cond.value = '';
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'IS',
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: c.action),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: meta.isSelect
                ? PanelDropdown<String>(
                    key: ValueKey('value-${identityHashCode(cond)}-${meta.key}'),
                    label: 'Value',
                    hint: 'Select ${meta.label}',
                    value: cond.value.isEmpty ? null : cond.value,
                    items: meta.options!,
                    onChanged: (v) => setState(() => cond.value = v ?? ''),
                  )
                : TextFormField(
                    key: ValueKey('value-${identityHashCode(cond)}-${meta.key}'),
                    initialValue: cond.value,
                    decoration: InputDecoration(labelText: 'Value', hintText: 'Enter ${meta.label}...'),
                    onChanged: (v) => cond.value = v,
                  ),
          ),
        ],
      ),
    );
  }
}
