import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'customer_detail_logic.dart';
import 'customer_detail_orders.dart' show CustomerTagChip;
import '../../../widgets/web_dropdown.dart';

// Customer detail Tasks, Notes and Activity Logs tabs, with the web's task
// modal (B0, customer target) and private-note modal (V0).

/// Server message, else [fallback] (web `e?.data?.message || fallback`).
String _serverText(Object e, String fallback) =>
    e is ApiException && e.statusCode != null && e.message.isNotEmpty ? e.message : fallback;

/// Web `$n._id || $n.id || $n.customerId`.
String _customerKey(CustomerRecord c) => c.id.isNotEmpty ? c.id : c.customerId;

/// Greyed primary button: tapping explains why it is disabled (the web's
/// hover tooltip).
Widget _addButton(
  BuildContext context, {
  required String label,
  required bool enabled,
  String? reason,
  required VoidCallback onPressed,
}) {
  final c = context.panel;
  return FilledButton.icon(
    style: FilledButton.styleFrom(backgroundColor: enabled ? tagOrange : c.textSubtle, foregroundColor: Colors.white),
    onPressed: enabled ? onPressed : () => showSnack(context, reason ?? ''),
    icon: const Icon(Icons.add_rounded, size: 18),
    label: Text(label),
  );
}

class _Alert extends StatelessWidget {
  const _Alert(this.message, {required this.warning});
  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final color = warning ? const Color(0xFFD97706) : tagBlue;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.panel.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(warning ? Icons.warning_amber_rounded : Icons.info_outline_rounded, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppFonts.panel(size: 12.5, color: context.panel.textPrimary)),
          ),
        ],
      ),
    );
  }
}

// ─── Tasks ────────────────────────────────────────────────────────────────────

class CustomerTasksTab extends StatelessWidget {
  const CustomerTasksTab({
    super.key,
    required this.customer,
    required this.manage,
    required this.onReload,
    required this.onChanged,
  });
  final CustomerRecord customer;
  final bool manage;
  final Future<void> Function() onReload;
  final Future<void> Function() onChanged;

  Future<void> _open(BuildContext context, [Json? task]) async {
    if (!manage) return;
    final saved = await showCustomerTaskSheet(context, customer: customer, task: task);
    if (saved == true) await onChanged();
  }

  Future<void> _toggle(BuildContext context, Json t) async {
    final id = jsText(t['_id']);
    if (id.isEmpty) return;
    final done = jsText(t['status']).toLowerCase() == 'completed';
    try {
      final key = _customerKey(customer);
      if (key.isEmpty) throw ApiException('Customer ID is missing');
      await CrmRecordsRepository.of(
        context,
      ).updateCustomerReminder(key, id, {'status': done ? 'Pending' : 'Completed'});
      await onChanged();
      if (context.mounted) showSnack(context, done ? 'Task reopened as pending' : 'Task marked as completed');
    } catch (e) {
      if (context.mounted) {
        showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to update task');
      }
    }
  }

  Future<void> _delete(BuildContext context, Json t) async {
    final ok = await confirmAction(
      context,
      title: 'Delete this task?',
      message: '',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      final key = _customerKey(customer);
      final id = jsText(t['_id']);
      if (key.isEmpty || id.isEmpty) throw ApiException('Customer or task ID is missing');
      await CrmRecordsRepository.of(context).deleteCustomerReminder(key, id);
      await onChanged();
      if (context.mounted) showSnack(context, 'Task deleted successfully');
    } catch (e) {
      if (context.mounted) showSnack(context, _serverText(e, 'Failed to delete task'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = customer.reminders;
    return RefreshIndicator(
      onRefresh: onReload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _addButton(
              context,
              label: 'Add Task',
              enabled: manage,
              reason: 'Only the assigned staff member or an administrator can manage customer tasks.',
              onPressed: () => _open(context),
            ),
          ),
          const SizedBox(height: 10),
          if (tasks.isEmpty)
            const TabMessage(icon: Icons.schedule_rounded, title: 'No active tasks found for this customer.')
          else
            for (final t in tasks) ...[
              _TaskCard(
                task: t,
                canEdit: manage,
                onEdit: () => _open(context, t),
                onDelete: () => _delete(context, t),
                onToggle: () => _toggle(context, t),
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.task,
    required this.canEdit,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });
  final Json task;
  final bool canEdit;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final t = task;
    final status = jsText(t['status']);
    final done = status.toLowerCase() == 'completed';
    final due = jsDate(jsTruthy(t['dueDateTime']) ? t['dueDateTime'] : t['date']);
    final overdue = !done && due != null && due.isBefore(DateTime.now());
    final priority = jsText(t['priority']);
    final high = priority == 'High';
    final accent = high ? const Color(0xFFEF4444) : const Color(0xFFF59E0B);
    final validator = jsText(t['taskValidator']);
    final description = jsText(t['description']);
    final by = jsText(t['createdByName']);
    final small = AppFonts.panel(size: 11.5, color: c.textMuted);
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Icon(Icons.notifications_active_outlined, size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      jsText(t['title']),
                      style: AppFonts.panel(
                        size: 14,
                        weight: FontWeight.w600,
                        color: done ? c.textSubtle : c.textPrimary,
                      ).copyWith(decoration: done ? TextDecoration.lineThrough : null),
                    ),
                    if (validator.isNotEmpty) CustomerTagChip(validator, color: tagBlue),
                  ],
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(description, style: AppFonts.panel(size: 12, color: c.textSecondary)),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (due != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 13,
                            color: overdue ? const Color(0xFFEF4444) : c.textMuted,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${Fmt.dateTime(due)}${overdue ? ' (Overdue)' : ''}',
                            style: AppFonts.panel(
                              size: 11.5,
                              weight: overdue ? FontWeight.w600 : FontWeight.w400,
                              color: overdue ? const Color(0xFFEF4444) : c.textMuted,
                            ),
                          ),
                        ],
                      ),
                    CustomerTagChip(
                      '${priority.isEmpty ? 'Medium' : priority} Priority',
                      color: high
                          ? tagRed
                          : priority == 'Medium'
                          ? tagGold
                          : tagGrey,
                    ),
                    if (jsTruthy(t['notified']))
                      const CustomerTagChip('🔔 Alert Sent', color: tagPurple)
                    else if (!done)
                      const CustomerTagChip('⏱ Scheduled', color: tagCyan),
                    if (by.isNotEmpty) Text('By: $by', style: small),
                  ],
                ),
                const SizedBox(height: 8),
                Tooltip(
                  message: done ? 'Mark as Pending' : 'Mark as Completed',
                  child: CustomerTagChip(
                    status.isEmpty ? 'Pending' : status,
                    color: done ? tagGreen : tagBlue,
                    icon: done ? Icons.check_circle_outline_rounded : Icons.radio_button_unchecked_rounded,
                    onTap: jsText(t['_id']).isEmpty ? null : onToggle,
                  ),
                ),
              ],
            ),
          ),
          crmMenu(context, [
            if (canEdit) CrmMenuItem('Edit Task', Icons.edit_outlined, onEdit),
            CrmMenuItem('Delete Task', Icons.delete_outline_rounded, onDelete, destructive: true),
          ]),
        ],
      ),
    );
  }
}

// ─── Task sheet (web B0, customer target) ─────────────────────────────────────

/// Task validator presets (web `z0`): title, subtitle, icon, default name and
/// description.
const customerTaskPresets = <(String, String, IconData, String)>[
  (
    'Online Demo Meeting',
    'Online meeting',
    Icons.videocam_outlined,
    'Schedule an online demo meeting to:\n- Walk through product catalog and specifications\n'
        '- Present pricing and order terms\n- Address technical and delivery requirements',
  ),
  (
    'On-site Client Visit',
    'Onsite meeting',
    Icons.location_on_outlined,
    'Schedule an on-site visit to:\n- Inspect site construction requirements and access\n'
        '- Verify material quantity and delivery logistics\n- Meet site engineer or purchase supervisor',
  ),
  (
    'WhatsApp Appointment Reminder',
    'WhatsApp',
    RpcIcons.whatsapp,
    'Send WhatsApp confirmation and material catalog for scheduled appointment.',
  ),
  (
    'Follow-up Call',
    'Call',
    RpcIcons.call,
    'Schedule a follow-up call to discuss:\n- Previous conversation outcomes\n- Next steps\n'
        '- Any questions or concerns',
  ),
  (
    'Follow-up Email',
    'Email',
    RpcIcons.mail,
    'Send a follow-up email summarizing:\n- Quotation details and itemized pricing\n'
        '- Payment terms and delivery timeline\n- Action items for order finalization',
  ),
];

/// The body the web sends when saving a customer task. The due date is only
/// sent for a new task or when it changed (compared to the minute).
Json customerTaskBody({
  required String validator,
  required String title,
  required String description,
  required DateTime? date,
  required String status,
  Json? original,
}) {
  final previous = original == null
      ? null
      : jsDate(jsTruthy(original['dueDateTime']) ? original['dueDateTime'] : original['date']);
  DateTime? minute(DateTime? d) => d == null ? null : DateTime(d.year, d.month, d.day, d.hour, d.minute);
  final changed = previous == null || date == null || minute(previous.toLocal()) != minute(date.toLocal());
  return {
    'title': title.trim().isNotEmpty ? title.trim() : (validator.isNotEmpty ? validator : 'Task Reminder'),
    'taskValidator': validator.isNotEmpty ? validator : 'Follow-up Call',
    'description': description.trim(),
    'priority': original == null ? 'Medium' : jsOr(original, const ['priority'], 'Medium'),
    'status': status.isNotEmpty ? status : (original == null ? 'Pending' : jsOr(original, const ['status'], 'Pending')),
    if (original == null || changed) 'date': (date ?? DateTime.now()).toUtc().toIso8601String(),
  };
}

/// "Create New Task" / "Edit Task" for a customer. Returns true when saved.
Future<bool?> showCustomerTaskSheet(BuildContext context, {required CustomerRecord customer, Json? task}) {
  return showPanelSheet<bool>(
    context,
    title: task == null ? 'Create New Task' : 'Edit Task',
    builder: (_) => _CustomerTaskForm(customer: customer, task: task),
  );
}

class _CustomerTaskForm extends StatefulWidget {
  const _CustomerTaskForm({required this.customer, this.task});
  final CustomerRecord customer;
  final Json? task;

  @override
  State<_CustomerTaskForm> createState() => _CustomerTaskFormState();
}

class _CustomerTaskFormState extends State<_CustomerTaskForm> {
  final _form = GlobalKey<FormState>();
  late String _validator;
  late final TextEditingController _title;
  late final TextEditingController _description;
  DateTime? _date;
  late String _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final o = widget.task;
    if (o != null) {
      _validator = jsOr(o, const ['taskValidator', 'type'], 'Follow-up Call');
      _title = TextEditingController(text: jsOr(o, const ['title', 'taskName']));
      _date =
          jsDate(jsTruthy(o['dueDateTime']) ? o['dueDateTime'] : o['date'])?.toLocal() ??
          DateTime.now().add(const Duration(hours: 1));
      _description = TextEditingController(text: jsOr(o, const ['description', 'notes']));
      _status = jsOr(o, const ['status'], 'Pending');
    } else {
      final preset = customerTaskPresets[3];
      _validator = preset.$1;
      _title = TextEditingController(text: preset.$1);
      _date = DateTime.now().add(const Duration(hours: 1));
      _description = TextEditingController(text: preset.$4);
      _status = 'Pending';
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  void _onValidator(String? v) {
    if (v == null) return;
    final preset = customerTaskPresets.where((p) => p.$1 == v).firstOrNull;
    setState(() {
      _validator = v;
      if (preset == null) return;
      if (_title.text.isEmpty || customerTaskPresets.any((p) => p.$1 == _title.text)) _title.text = preset.$1;
      if (_description.text.isEmpty || customerTaskPresets.any((p) => p.$4 == _description.text)) {
        _description.text = preset.$4;
      }
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _date;
    final day = await showDatePicker(
      context: context,
      initialDate: current == null || current.isBefore(today) ? today : current,
      firstDate: today,
      lastDate: DateTime(now.year + 10),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current ?? now.add(const Duration(hours: 1))),
    );
    if (time == null || !mounted) return;
    final picked = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    final nowMinute = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    if (picked.isBefore(nowMinute)) {
      showSnack(context, 'Please pick a time later than now.');
      return;
    }
    setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final customerId = _customerKey(widget.customer);
    if (customerId.isEmpty) {
      showSnack(context, 'Please select a customer');
      return;
    }
    final body = customerTaskBody(
      validator: _validator,
      title: _title.text,
      description: _description.text,
      date: _date,
      status: _status,
      original: widget.task,
    );
    setState(() => _busy = true);
    final repo = CrmRecordsRepository.of(context);
    try {
      final o = widget.task;
      if (o != null) {
        await repo.updateCustomerReminder(customerId, jsOr(o, const ['_id', 'id']), body);
      } else {
        await repo.addCustomerReminder(customerId, body);
      }
      if (!mounted) return;
      showSnack(context, o != null ? 'Task updated successfully!' : 'Task created successfully!');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to save task');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final validators = [
      for (final p in customerTaskPresets) p.$1,
      if (!customerTaskPresets.any((p) => p.$1 == _validator)) _validator,
    ];
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebDropdownField<String>(
            initialValue: _validator,
            isExpanded: true,
            itemHeight: null,
            decoration: const InputDecoration(labelText: 'Task Validator *', hintText: 'Select validator'),
            selectedItemBuilder: (_) => [for (final v in validators) Text(v, overflow: TextOverflow.ellipsis)],
            items: [
              for (final v in validators)
                DropdownMenuItem(
                  value: v,
                  child: Builder(
                    builder: (_) {
                      final p = customerTaskPresets.where((p) => p.$1 == v).firstOrNull;
                      if (p == null) return Text(v);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(8)),
                              child: Center(child: RpcIcon(p.$3, size: 16, color: const Color(0xFF4F46E5))),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    p.$1,
                                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                                  ),
                                  Text(p.$2, style: AppFonts.panel(size: 11, color: c.textMuted)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
            onChanged: _onValidator,
            validator: (v) => (v ?? '').isEmpty ? 'Please select a task validator' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Task Name *', hintText: 'e.g. Follow-up Call'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter task name' : null,
          ),
          const SizedBox(height: 14),
          FormField<DateTime>(
            key: ValueKey(_date),
            initialValue: _date,
            validator: (_) => _date == null ? 'Please select due date and time' : null,
            builder: (state) => InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                isEmpty: _date == null,
                decoration: InputDecoration(
                  labelText: 'Due Date *',
                  hintText: 'Due Date & Time*',
                  prefixIcon: const Icon(Icons.event_outlined, size: 20),
                  errorText: state.errorText,
                ),
                child: Text(
                  _date == null ? '' : Fmt.dateTime(_date),
                  style: AppFonts.panel(size: 14.5, color: c.textPrimary),
                ),
              ),
            ),
          ),
          if (widget.task != null) ...[
            const SizedBox(height: 14),
            WebDropdownField<String>(
              initialValue: const ['Pending', 'Completed'].contains(_status) ? _status : null,
              decoration: const InputDecoration(labelText: 'Status'),
              items: const [
                DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                DropdownMenuItem(value: 'Completed', child: Text('Completed')),
              ],
              onChanged: (v) => setState(() => _status = v ?? _status),
            ),
          ],
          const SizedBox(height: 14),
          TextFormField(
            controller: _description,
            minLines: 4,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'Description',
              alignLabelWithHint: true,
              hintText:
                  'Schedule a follow-up call to discuss:\n- Previous conversation outcomes\n- Next steps\n- Any questions or concerns',
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: tagBlue),
                  onPressed: _busy ? null : _save,
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                        )
                      : Text(widget.task != null ? 'Update Task' : 'Create Task'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Notes ────────────────────────────────────────────────────────────────────

class CustomerNotesTab extends StatelessWidget {
  const CustomerNotesTab({
    super.key,
    required this.customer,
    required this.manage,
    required this.onReload,
    required this.onChanged,
  });
  final CustomerRecord customer;
  final bool manage;
  final Future<void> Function() onReload;
  final Future<void> Function() onChanged;

  String get _assigned => customer.assignedTo.trim();

  Future<void> _open(BuildContext context, [Json? note]) async {
    if (!manage) return;
    final saved = await showCustomerNoteSheet(context, customer: customer, note: note);
    if (saved == true) await onChanged();
  }

  Future<void> _delete(BuildContext context, Json note, int index) async {
    if (!manage) {
      showSnack(context, 'You do not have permission to delete notes on this customer.');
      return;
    }
    final ok = await confirmAction(
      context,
      title: 'Delete this note?',
      message: 'This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      final repo = CrmRecordsRepository.of(context);
      final key = _customerKey(customer);
      final noteId = jsText(note['_id']);
      if (noteId.isNotEmpty) {
        await repo.deleteCustomerNote(key, noteId);
      } else {
        final rest = [
          for (final (i, n) in customer.notes.indexed)
            if (i != index) n,
        ];
        await repo.updateCustomer(key, {'notes': rest});
      }
      await onChanged();
      if (context.mounted) showSnack(context, 'Note deleted.');
    } catch (_) {
      if (context.mounted) showSnack(context, 'Failed to delete note.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final notes = customer.notes;
    final assigned = _assigned.isNotEmpty;
    return RefreshIndicator(
      onRefresh: onReload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _addButton(
              context,
              label: 'Add Note',
              enabled: manage,
              reason: assigned
                  ? 'This customer is assigned to $_assigned. Only $_assigned or an administrator can add notes.'
                  : 'Please assign this customer to a Sales and Purchase staff member before creating notes.',
              onPressed: () => _open(context),
            ),
          ),
          const SizedBox(height: 10),
          if (!assigned)
            const _Alert(
              'This customer is currently unassigned. Please assign a Sales and Purchase staff member to enable '
              'follow-ups and notes.',
              warning: false,
            )
          else if (!manage)
            _Alert(
              'This customer is assigned to $_assigned. Only $_assigned or an administrator can manage notes.',
              warning: true,
            ),
          if (notes.isEmpty)
            const TabMessage(icon: Icons.sticky_note_2_outlined, title: 'No private notes attached to this customer.')
          else
            for (final (i, n) in notes.indexed) ...[
              PanelCard(
                padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: tagOrange,
                      child: Text(
                        (jsText(n['author']).isEmpty ? 'C' : jsText(n['author']))[0].toUpperCase(),
                        style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                jsOr(n, const ['author'], 'Staff'),
                                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                              ),
                              Text(
                                jsDate(n['createdAt']) == null ? '—' : Fmt.dateTime(jsDate(n['createdAt'])!.toLocal()),
                                style: AppFonts.panel(size: 12, color: c.textMuted),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(jsText(n['content']), style: AppFonts.panel(size: 13, color: c.textSecondary)),
                        ],
                      ),
                    ),
                    if (manage)
                      crmMenu(context, [
                        CrmMenuItem('Edit note', Icons.edit_outlined, () => _open(context, n)),
                        CrmMenuItem(
                          'Delete note',
                          Icons.delete_outline_rounded,
                          () => _delete(context, n, i),
                          destructive: true,
                        ),
                      ]),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

// ─── Note sheet (web V0) ──────────────────────────────────────────────────────

/// "Add Note — name" / "Edit Note — name". Returns true when saved.
Future<bool?> showCustomerNoteSheet(BuildContext context, {required CustomerRecord customer, Json? note}) {
  final name = jsOr(customer.raw, const ['name', 'customerName']);
  return showPanelSheet<bool>(
    context,
    title: '${note == null ? 'Add Note' : 'Edit Note'}${name.isEmpty ? '' : ' — $name'}',
    builder: (_) => _CustomerNoteForm(customer: customer, note: note),
  );
}

class _CustomerNoteForm extends StatefulWidget {
  const _CustomerNoteForm({required this.customer, this.note});
  final CustomerRecord customer;
  final Json? note;

  @override
  State<_CustomerNoteForm> createState() => _CustomerNoteFormState();
}

class _CustomerNoteFormState extends State<_CustomerNoteForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _content = TextEditingController(text: jsText(widget.note?['content']));
  late final TextEditingController _authorText;
  List<String> _options = const [];
  String? _author;
  bool _busy = false;

  String get _assigned => widget.customer.assignedTo.trim();

  String get _me {
    final raw = context.read<AuthController>().user?.raw ?? const <String, dynamic>{};
    return jsOr(raw, const ['fullName', 'name', 'email']);
  }

  @override
  void initState() {
    super.initState();
    final noteAuthor = jsText(widget.note?['author']);
    _author = noteAuthor.isNotEmpty ? noteAuthor : (_assigned.isNotEmpty ? _assigned : _me);
    _authorText = TextEditingController(text: _author);
    _loadAuthors();
  }

  Future<void> _loadAuthors() async {
    try {
      final users = await CrmRecordsRepository.of(context).userDocuments();
      if (!mounted) return;
      final options = noteAuthorOptions(users, _assigned);
      setState(() {
        _options = options;
        final current = _authorText.text.trim();
        final match = options.where((o) => o.toLowerCase() == current.toLowerCase()).firstOrNull;
        _author = match ?? (current.isNotEmpty ? current : options.firstOrNull);
      });
    } catch (_) {
      // Without the staff list the author stays a free-text field (as on the web).
    }
  }

  @override
  void dispose() {
    _content.dispose();
    _authorText.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final picked = (_options.isNotEmpty ? _author : _authorText.text)?.trim() ?? '';
    final author = picked.isNotEmpty ? picked : (_assigned.isNotEmpty ? _assigned : (_me.isNotEmpty ? _me : 'Admin'));
    final content = _content.text.trim();
    final key = _customerKey(widget.customer);
    final noteId = jsText(widget.note?['_id']);
    setState(() => _busy = true);
    final repo = CrmRecordsRepository.of(context);
    try {
      if (noteId.isNotEmpty) {
        await repo.updateCustomerNote(key, noteId, content, author: author);
      } else {
        await repo.addCustomerNote(key, content, author);
      }
      if (!mounted) return;
      showSnack(context, noteId.isNotEmpty ? 'Note updated!' : 'Note added!');
      Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'Failed to save note.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = [
      ..._options,
      if (_options.isNotEmpty && (_author ?? '').isNotEmpty && !_options.contains(_author)) _author!,
    ];
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _content,
            minLines: 4,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'Note Content',
              alignLabelWithHint: true,
              hintText: 'Add confidential notes, client background, special terms, site observations...',
            ),
            validator: (v) => (v ?? '').isEmpty ? 'Please enter note content' : null,
          ),
          const SizedBox(height: 14),
          if (options.isNotEmpty)
            WebDropdownField<String>(
              key: ValueKey(options.length),
              initialValue: options.contains(_author) ? _author : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Author / Staff Name', hintText: 'Select staff'),
              items: [
                for (final o in options)
                  DropdownMenuItem(
                    value: o,
                    child: Text(o, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _author = v),
              validator: (v) => (v ?? '').isEmpty ? 'Please select or enter note author' : null,
            )
          else
            TextFormField(
              controller: _authorText,
              decoration: const InputDecoration(
                labelText: 'Author / Staff Name',
                hintText: 'Author name',
                prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
              ),
              validator: (v) => (v ?? '').isEmpty ? 'Please select or enter note author' : null,
            ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: tagOrange),
                  onPressed: _busy ? null : _save,
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                        )
                      : Text(widget.note != null ? 'Update Note' : 'Save Note'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Activity Logs ────────────────────────────────────────────────────────────

class CustomerActivityTab extends StatelessWidget {
  const CustomerActivityTab({super.key, required this.data, required this.onReload});
  final CustomerDetailData data;
  final Future<void> Function() onReload;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final log = customerActivityLog(data.customer, data.orders, data.rfqs);
    return RefreshIndicator(
      onRefresh: onReload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          if (log.isEmpty)
            const TabMessage(icon: Icons.history_rounded, title: 'No system activity recorded yet.')
          else
            for (final (i, e) in log.indexed)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 30,
                      child: Column(
                        children: [
                          Builder(
                            builder: (_) {
                              final (color, icon) = activityStyle(e.action);
                              return Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                                child: Icon(icon, size: 14, color: color),
                              );
                            },
                          ),
                          if (i < log.length - 1) Expanded(child: Container(width: 2, color: c.borderSubtle)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  e.action,
                                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                                ),
                                CustomerTagChip(
                                  e.performedBy.isEmpty ? 'System' : e.performedBy,
                                  color: activityStyle(e.action).$1,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(e.description, style: AppFonts.panel(size: 13, color: c.textSecondary)),
                            const SizedBox(height: 4),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'Logged by: ',
                                    style: AppFonts.panel(size: 11, color: c.textMuted),
                                  ),
                                  TextSpan(
                                    text: e.performedBy.isEmpty ? 'System' : e.performedBy,
                                    style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              Fmt.dateTime(e.timestamp.toLocal()),
                              style: AppFonts.panel(size: 12, color: c.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
