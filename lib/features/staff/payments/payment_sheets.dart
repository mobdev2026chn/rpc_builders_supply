import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/models/order.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../orders/order_models.dart';
import '../orders/order_widgets.dart';
import '../orders/orders_repository.dart';
import '../widgets/panel_form.dart';
import 'payment_calc.dart';

/// The signed-in staff member's name as the web modals use it
/// (`admin.fullName || admin.name || 'Staff'`).
String paymentActorName(BuildContext context) {
  final raw = context.read<AuthController>().user?.raw ?? const <String, dynamic>{};
  final n = jsStr(raw, const ['fullName', 'name']);
  return n.isEmpty ? 'Staff' : n;
}

/// Bottom sheet styled like [showPanelSheet] whose content draws its own title
/// (the title follows the task / note toggle).
Future<T?> _showSheet<T>(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: context.panel.bgCard,
  builder: (ctx) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
    child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), child: builder(ctx)),
  ),
);

Widget _sheetTitle(BuildContext context, IconData icon, String title) {
  final c = context.panel;
  return Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        Icon(icon, size: 20, color: c.action),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary)),
        ),
      ],
    ),
  );
}

// ─── Settle / Complete Excess Amount ─────────────────────────────────────────

/// "Complete / Settle" for an active excess payment. Returns true when the
/// record was settled.
Future<bool> settleExcessFlow(BuildContext context, ExcessRecord record) async {
  final done = await _showSheet<bool>(context, (_) => _SettleExcessForm(record: record));
  return done ?? false;
}

/// Body of POST /excess-payments/:id/settle as the web form submits it: the
/// refund fields only exist while "Refund to Customer" is chosen.
Json settleExcessBody({
  required String type,
  required String refundMode,
  required String refundRef,
  required String notes,
}) => {
  'settlementType': type,
  if (type == 'refund') ...{'refundMode': refundMode, 'refundRef': refundRef},
  'settlementNotes': notes,
};

class _SettleExcessForm extends StatefulWidget {
  const _SettleExcessForm({required this.record});
  final ExcessRecord record;

  @override
  State<_SettleExcessForm> createState() => _SettleExcessFormState();
}

class _SettleExcessFormState extends State<_SettleExcessForm> {
  static const _modes = {
    'UPI': 'UPI Transfer',
    'Cash': 'Cash Handover',
    'Bank Transfer': 'Bank Transfer / NEFT',
    'Cheque': 'Cheque',
  };

  final _ref = TextEditingController();
  final _notes = TextEditingController();
  String _type = 'refund';
  String _mode = 'UPI';
  bool _saving = false;

  @override
  void dispose() {
    _ref.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      await OrdersRepository.of(context).settleExcess(
        widget.record.id,
        settleExcessBody(type: _type, refundMode: _mode, refundRef: _ref.text, notes: _notes.text),
      );
      if (!mounted) return;
      showSnack(
        context,
        _type == 'refund'
            ? 'Excess payment refunded and removed from active list!'
            : 'Excess payment settled and marked completed!',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = widget.record;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sheetTitle(context, Icons.check_circle_outline_rounded, 'Settle / Complete Excess Amount'),
        NoticeBanner(
          color: c.info,
          icon: Icons.info_outline_rounded,
          title: 'Customer: ${r.customerName} (${r.customerPhone.isEmpty ? 'N/A' : r.customerPhone})',
          message:
              'Active Excess Amount: ${inrWhole(excessShown(r))}\n'
              'Order Ref: ${r.orderNumber.isEmpty ? 'Direct Deposit' : r.orderNumber} · Date: ${r.paymentDate}',
        ),
        const SizedBox(height: 14),
        Text(
          'Settlement Action *',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'refund', label: Text('Refund to Customer')),
            ButtonSegment(value: 'direct_settlement', label: Text('Mark Settled / Cleared')),
          ],
          selected: {_type},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _type = s.first),
        ),
        if (_type == 'refund') ...[
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Refund Mode',
            required: true,
            value: _mode,
            items: _modes.keys.toList(),
            itemLabel: (k) => _modes[k]!,
            onChanged: (v) => setState(() => _mode = v ?? 'UPI'),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _ref,
            label: 'Refund Ref / Transaction ID',
            hint: 'e.g. UPI Ref # or Cheque #',
            icon: Icons.tag_rounded,
          ),
        ],
        const SizedBox(height: 12),
        PanelTextField(
          controller: _notes,
          label: 'Settlement Notes & Reason',
          hint: 'Add refund reason, customer approval, or settlement explanation...',
          maxLines: 3,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c.action),
          onPressed: _saving ? null : _submit,
          icon: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check_circle_outline_rounded),
          label: const Text('Confirm & Mark Completed'),
        ),
      ],
    );
  }
}

// ─── Payment task / note ─────────────────────────────────────────────────────

/// Defaults of the task / note modal for [order]: the task title and
/// description ("Follow-up for payment balance (₹30,000)").
({String title, String description}) paymentTaskDefaults(Order order) {
  final raw = order.raw;
  final number = jsStr(raw, const ['orderNumber', 'soNumber']);
  final ref = number.isNotEmpty ? number : (order.id.isNotEmpty ? 'Order #${order.id}' : '');
  final balance = order.payBalance;
  final formatted = balance != 0 ? inrLocale(balance) : '';
  return (
    title: balance > 0 ? 'Follow-up for payment balance ($formatted)' : 'Payment Follow-up - $ref',
    description: 'Payment follow-up for $ref${formatted.isNotEmpty ? ', Outstanding Balance: $formatted' : ''}.',
  );
}

/// "Add Payment Task / Reminder" and "Add Customer Payment Note" (live modal
/// `i0e`). [mode] is `task` or `note`. Returns true on save.
Future<bool> paymentTaskNoteFlow(
  BuildContext context, {
  required Order order,
  required PayCustomer? customer,
  required String mode,
}) async {
  final done = await _showSheet<bool>(
    context,
    (_) => _TaskNoteForm(order: order, customer: customer, initialMode: mode),
  );
  return done ?? false;
}

class _TaskNoteForm extends StatefulWidget {
  const _TaskNoteForm({required this.order, required this.customer, required this.initialMode});
  final Order order;
  final PayCustomer? customer;
  final String initialMode;

  @override
  State<_TaskNoteForm> createState() => _TaskNoteFormState();
}

class _TaskNoteFormState extends State<_TaskNoteForm> {
  final _form = GlobalKey<FormState>();
  late final _defaults = paymentTaskDefaults(widget.order);
  late final _title = TextEditingController(text: _defaults.title);
  late final _description = TextEditingController(text: _defaults.description);
  final _note = TextEditingController();
  late String _mode = widget.initialMode == 'note' ? 'note' : 'task';
  late DateTime _date;
  TimeOfDay _time = const TimeOfDay(hour: 11, minute: 0);
  String _priority = 'High';
  String? _validator;
  List<StaffOption> _staff = const [];
  bool _saving = false;

  /// `orderNumber || soNumber || id`.
  String get _orderRef => jsStr(widget.order.raw, const ['orderNumber', 'soNumber', '_id', 'id']);

  @override
  void initState() {
    super.initState();
    final t = DateTime.now().add(const Duration(days: 1));
    _date = DateTime(t.year, t.month, t.day);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStaff());
  }

  Future<void> _loadStaff() async {
    final me = paymentActorName(context);
    setState(() => _validator = me);
    try {
      final users = await OrdersRepository.of(context).users();
      if (mounted) setState(() => _staff = staffOptionsFrom(users));
    } catch (_) {
      // The staff list needs Users access; the current user stays the validator.
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final customerId = widget.customer?.id ?? '';
    if (customerId.isEmpty) {
      showSnack(context, 'Could not match customer profile to record payment task/note.');
      return;
    }
    final repo = OrdersRepository.of(context);
    final me = paymentActorName(context);
    final ref = _orderRef;
    setState(() => _saving = true);
    try {
      if (_mode == 'note') {
        await repo.addCustomerNote(customerId, {
          'content': '[Payment Note - ${ref.isNotEmpty ? 'Order $ref' : 'Payment Details'}] ${_note.text}',
          'author': me,
        });
        if (mounted) showSnack(context, 'Payment note recorded and added to Customer Activity Logs!');
      } else {
        String two(int v) => v.toString().padLeft(2, '0');
        await repo.addCustomerReminder(customerId, {
          'date': '${DateFormat('yyyy-MM-dd').format(_date)} ${two(_time.hour)}:${two(_time.minute)}',
          'title': '[Payment Task] ${_title.text}',
          'priority': _priority,
          'taskValidator': _validator ?? me,
          'description': '${_description.text}${ref.isNotEmpty ? ' (Ref: Order $ref)' : ''}'.trim(),
          'performedBy': me,
        });
        if (mounted) {
          showSnack(context, 'Payment task scheduled and reflected in Customer Activities & Logs!');
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = widget.order;
    final cust = widget.customer;
    final name = jsStr(o.raw, const ['customer']).isNotEmpty
        ? jsStr(o.raw, const ['customer'])
        : (cust == null || str(cust.raw, const ['name']).isEmpty ? 'Customer' : str(cust.raw, const ['name']));
    final phone = jsStr(o.raw, const ['customerPhone']).isNotEmpty
        ? jsStr(o.raw, const ['customerPhone'])
        : (cust == null || str(cust.raw, const ['mobile']).isEmpty ? '—' : str(cust.raw, const ['mobile']));
    final now = DateTime.now();
    final me = _validator ?? paymentActorName(context);
    final staffValues = <String>{me, for (final s in _staff) s.value}.toList();
    final task = _mode == 'task';
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sheetTitle(
            context,
            task ? Icons.event_note_outlined : Icons.description_outlined,
            task ? 'Create Payment Task & Reminder' : 'Add Customer Payment Note',
          ),
          NoticeBanner(
            color: c.info,
            icon: Icons.person_outline_rounded,
            title: '$name · $phone',
            message:
                'Order #${_orderRef.isEmpty ? '—' : _orderRef} · Balance Due: ${inrLocale(o.payBalance)}',
            trailing: const StatusBadge(label: 'Reflects in CRM Activity Log', tone: Tone.blue, dense: true),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'task',
                label: Text('Payment Task / Reminder'),
                icon: Icon(Icons.event_note_outlined),
              ),
              ButtonSegment(
                value: 'note',
                label: Text('Payment Note'),
                icon: Icon(Icons.description_outlined),
              ),
            ],
            selected: {_mode},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 14),
          if (task) ...[
            PanelTextField(
              controller: _title,
              label: 'Task / Reminder Title',
              hint: 'e.g. Follow-up for balance payment, Cheque collection',
              required: true,
            ),
            const SizedBox(height: 12),
            PanelDateField(
              label: 'Due Date',
              value: _date,
              required: true,
              clearable: false,
              firstDate: DateTime(now.year, now.month, now.day),
              onChanged: (d) => setState(() => _date = d ?? _date),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickTime,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Due Time *',
                  prefixIcon: Icon(Icons.schedule_rounded, size: 20),
                ),
                child: Text(
                  DateFormat('hh:mm a').format(DateTime(2000, 1, 1, _time.hour, _time.minute)),
                  style: AppFonts.panel(size: 14.5, color: c.textPrimary),
                ),
              ),
            ),
            const SizedBox(height: 12),
            PanelDropdown<String>(
              label: 'Priority',
              required: true,
              value: _priority,
              items: const ['High', 'Medium', 'Low'],
              itemLabel: (p) => '$p Priority',
              onChanged: (v) => setState(() => _priority = v ?? 'Medium'),
            ),
            const SizedBox(height: 12),
            PanelDropdown<String>(
              key: ValueKey('validator-${staffValues.length}'),
              label: 'Assigned Staff / Validator',
              required: true,
              hint: 'Select Staff',
              value: me,
              items: staffValues,
              itemLabel: (v) => _staff.firstWhere((s) => s.value == v, orElse: () => (value: v, label: v)).label,
              onChanged: (v) => setState(() => _validator = v),
            ),
            const SizedBox(height: 12),
            PanelTextField(
              controller: _description,
              label: 'Task Description / Instructions',
              hint: 'Add payment instructions, customer remarks, or contact notes...',
              maxLines: 3,
            ),
          ] else
            PanelTextField(
              controller: _note,
              label: 'Customer Payment Note',
              hint: 'Record customer payment commitment, discussion details, bank transfer ref, extension requests...',
              required: true,
              maxLines: 5,
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving ? null : _submit,
            icon: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(task ? Icons.alarm_add_rounded : Icons.note_add_outlined),
            label: Text(task ? 'Schedule Payment Task' : 'Save Payment Note'),
          ),
        ],
      ),
    );
  }
}
