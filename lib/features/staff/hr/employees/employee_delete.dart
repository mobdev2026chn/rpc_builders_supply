import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../widgets/panel_form.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import 'employee_models.dart';

// `openDeleteEmployeeConfirm` (utils/employeeReassign.jsx): "Delete
// Employee — Name (ID)" with the reassignment notice, the "Reassign & Merge
// Data To" select (required while leads or subordinates are assigned) and
// "OK, Delete", which calls DELETE /employees/:id with `targetEmployeeId`.
// Returns true once the employee is deleted.

Future<bool> confirmDeleteEmployee(
  BuildContext context, {
  required Employee record,
  required List<Employee> employees,
  Json dependencies = const {},
}) async {
  final deleted = await showDialog<bool>(
    context: context,
    builder: (_) => _DeleteEmployeeDialog(record: record, employees: employees, deps: dependencies),
  );
  return deleted ?? false;
}

class _DeleteEmployeeDialog extends StatefulWidget {
  const _DeleteEmployeeDialog({required this.record, required this.employees, required this.deps});
  final Employee record;
  final List<Employee> employees;
  final Json deps;

  @override
  State<_DeleteEmployeeDialog> createState() => _DeleteEmployeeDialogState();
}

class _DeleteEmployeeDialogState extends State<_DeleteEmployeeDialog> {
  String? _targetId;
  bool _busy = false;

  Employee get _record => widget.record;
  String get _fromEmpId => _record.employeeId.isNotEmpty ? _record.employeeId : _record.id;

  String get _fullName {
    final full = '${_record.firstName} ${_record.lastName}'.trim();
    if (full.isNotEmpty) return full;
    final name = str(_record.raw, const ['name']);
    return name.isNotEmpty ? name : _fromEmpId;
  }

  late final List<Employee> _others = widget.employees
      .where((e) => e.id != _record.id && e.employeeId != _fromEmpId)
      .toList();

  late final bool _requires = deleteRequiresReassign(widget.deps);

  Future<void> _ok() async {
    if (_requires && _targetId == null) {
      showSnack(context, 'Please select another employee to reassign assigned leads/records before deleting.');
      return;
    }
    final target = _targetId == null
        ? null
        : _others.where((e) => e.employeeId == _targetId || e.id == _targetId).firstOrNull;
    setState(() => _busy = true);
    try {
      final res = await HrRepository.of(
        context,
      ).deleteEmployeeMerging(_record.id.isNotEmpty ? _record.id : _fromEmpId, target?.employeeId);
      if (!mounted) return;
      showSnack(context, employeeDeletedMessage(_fromEmpId, target, res));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final m = e is ApiException ? e.message.trim() : '';
      showSnack(context, m.isEmpty ? 'Could not delete employee $_fromEmpId.' : m);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final body = AppFonts.panel(size: 13.5, height: 1.5, color: c.textSecondary);
    final strong = AppFonts.panel(size: 13.5, height: 1.5, weight: FontWeight.w700, color: c.textPrimary);
    return AlertDialog(
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.error_outline_rounded, color: c.danger, size: 20),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Delete Employee — $_fullName ($_fromEmpId)',
              style: AppFonts.panel(size: 16.5, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_requires)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.dangerLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.danger.withValues(alpha: 0.35)),
                ),
                child: Text.rich(
                  TextSpan(
                    style: body,
                    children: [
                      TextSpan(text: 'Reassignment Required: ', style: strong),
                      TextSpan(text: reassignCountsText(widget.deps)),
                      const TextSpan(text: ' must be reassigned to another employee before deleting '),
                      TextSpan(text: _fullName, style: strong),
                      const TextSpan(text: '.'),
                    ],
                  ),
                ),
              )
            else
              Text.rich(
                TextSpan(
                  style: body,
                  children: [
                    const TextSpan(text: 'Before deleting '),
                    TextSpan(text: _fullName, style: strong),
                    TextSpan(
                      text:
                          ' ($_fromEmpId), you can reassign and merge all of their HR data (attendance, leaves, '
                          'salary, assets, and reporting records) to another employee.',
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            PanelDropdown<String>(
              key: ValueKey('target-$_targetId'),
              label: _requires ? 'Reassign & Merge Data To *' : 'Reassign & Merge Data To (Optional)',
              hint: _requires
                  ? 'Select employee to reassign leads & data (required)'
                  : 'Select employee to merge data into (or leave blank)',
              value: _targetId,
              items: <String>{for (final e in _others) e.employeeId.isNotEmpty ? e.employeeId : e.id}.toList(),
              itemLabel: (id) => reassignOptionLabel(_others.firstWhere((e) => e.employeeId == id || e.id == id)),
              onChanged: _busy ? null : (v) => setState(() => _targetId = v),
            ),
            if (!_requires && _targetId != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : () => setState(() => _targetId = null),
                  child: const Text('Clear'),
                ),
              ),
            const SizedBox(height: 10),
            Text(
              _requires
                  ? 'After reassigning all leads and HR records, this employee will be permanently deleted.'
                  : 'Click OK to ${_others.isNotEmpty ? 'merge (if selected) and ' : ''}permanently delete this employee.',
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white),
          onPressed: _busy || (_requires && _targetId == null) ? null : _ok,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('OK, Delete'),
        ),
      ],
    );
  }
}

/// `handleDelete` of the list: GET /employees/:id/dependencies first (a
/// failure falls back to no dependencies; the backend still enforces the
/// reassignment), then the confirm.
Future<bool> deleteEmployeeFlow(BuildContext context, Employee record, List<Employee> employees) async {
  Json deps = const {'assignedLeadsCount': 0, 'reportingCount': 0, 'requiresReassign': false};
  try {
    final res = await HrRepository.of(
      context,
    ).employeeDependencies(record.id.isNotEmpty ? record.id : record.employeeId);
    final data = objectFrom(res);
    if (data.isNotEmpty) deps = data;
  } catch (_) {}
  if (!context.mounted) return false;
  return confirmDeleteEmployee(context, record: record, employees: employees, dependencies: deps);
}
