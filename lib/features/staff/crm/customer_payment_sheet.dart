import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';

// The customer-level payment sheet opened from the Customers list "Update
// Payment" action and the Customer RFQ credit tabs (it is not part of the
// Customer detail page itself, whose order rows open the order payment
// screen). Moved out of customer_detail_screen.dart, which re-exports it.

/// UpdatePaymentStatusModal.jsx: an order payment (queued for Accounts
/// approval), a direct customer payment when there are no orders, or a
/// credit settlement. Returns true when recorded.
Future<bool?> showCustomerPaymentSheet(
  BuildContext context, {
  required CustomerRecord customer,
  required List<OrderRecord>? orders,
  required bool canPayOrders,
  bool settleOnly = false,
}) {
  return showPanelSheet<bool>(
    context,
    title: settleOnly ? 'Record Credit Settlement' : 'Update Payment',
    builder: (ctx) =>
        _PaymentForm(customer: customer, orders: orders, canPayOrders: canPayOrders, settleOnly: settleOnly),
  );
}

class _PaymentForm extends StatefulWidget {
  const _PaymentForm({
    required this.customer,
    required this.orders,
    required this.canPayOrders,
    this.settleOnly = false,
  });
  final CustomerRecord customer;
  final List<OrderRecord>? orders;
  final bool canPayOrders;
  final bool settleOnly;

  @override
  State<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<_PaymentForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  late final Map<String, String> _targets = _buildTargets();
  late String? _target = _targets.keys.firstOrNull;
  String _method = 'cash';
  String _onlineMode = 'upi';
  DateTime _date = DateTime.now();
  List<PickedUpload> _bill = const [];
  bool _saving = false;

  Map<String, String> _buildTargets() {
    final t = <String, String>{};
    if (widget.settleOnly) {
      if (widget.customer.usedCredit > 0) {
        t['settle'] = 'Settle used credit (${Fmt.inr(widget.customer.usedCredit)})';
      }
      return t;
    }
    final orders = widget.orders ?? const <OrderRecord>[];
    if (widget.canPayOrders) {
      final open = orders.where((o) => !o.isCancelled && o.balanceAmount > 0).toList();
      for (final o in open) {
        t['order:${o.id}'] = 'Order ${o.number} · balance ${Fmt.inr(o.balanceAmount)}';
      }
    }
    if (orders.isEmpty) t['direct'] = 'Customer account (no orders)';
    if (widget.customer.usedCredit > 0) {
      t['settle'] = 'Settle used credit (${Fmt.inr(widget.customer.usedCredit)})';
    }
    return t;
  }

  OrderRecord? get _order {
    final t = _target;
    if (t == null || !t.startsWith('order:')) return null;
    return widget.orders?.where((o) => 'order:${o.id}' == t).firstOrNull;
  }

  num get _due {
    final o = _order;
    if (o != null) return o.balanceAmount;
    if (_target == 'settle') return widget.customer.usedCredit;
    return widget.customer.balanceAmount;
  }

  @override
  void initState() {
    super.initState();
    if (_due > 0) _amount.text = _due.toString();
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate() || _target == null) return;
    final repo = CrmRecordsRepository.of(context);
    final me = context.read<AuthController>().user;
    final amount = num.parse(_amount.text.replaceAll(',', ''));
    setState(() => _saving = true);
    try {
      var billUrl = '';
      if (_bill.isNotEmpty) billUrl = await repo.uploadReceipt(_bill.first);
      final mode = _method == 'online' ? _onlineMode : _method;
      final settle = _target == 'settle';
      final type = settle
          ? 'Credit Repayment'
          : _method == 'credit'
          ? 'Credit Payment'
          : 'Order Payment';
      final body = <String, dynamic>{
        'amount': amount,
        'paymentMode': mode,
        'type': type,
        'paymentType': type,
        'paymentMethod': _method,
        'paymentStatus': amount >= _due ? 'Paid' : 'Partial',
        if (_method == 'online') 'referenceId': _reference.text.trim(),
        'remarks': _notes.text.trim(),
        'notes': _notes.text.trim(),
        'comments': _notes.text.trim(),
        'date': DateFormat('yyyy-MM-dd').format(_date),
        'billImage': billUrl,
        'recordedBy': me?.fullName ?? 'Staff',
        'collectedBy': me?.fullName ?? 'Staff',
        if (settle) 'creditSettlement': true,
      };
      final order = _order;
      final res = order != null
          ? await repo.addOrderPayment(order.id, body)
          : await repo.recordCustomerPayment(widget.customer.id, body);
      if (!mounted) return;
      showSnack(context, str(res, const ['message'], 'Payment recorded'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showCrmError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (_targets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Text(
          widget.orders == null
              ? 'Orders could not be loaded, so order payments cannot be recorded here.'
              : 'Nothing is due: every order of this customer is fully paid.',
          style: AppFonts.panel(size: 13.5, color: c.textSecondary),
        ),
      );
    }
    final settle = _target == 'settle';
    final methods = settle ? const ['cash', 'online'] : const ['cash', 'online', 'credit'];
    if (!methods.contains(_method)) _method = 'cash';
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelDropdown<String>(
            label: 'Payment for',
            required: true,
            value: _target,
            items: _targets.keys.toList(),
            itemLabel: (k) => _targets[k] ?? k,
            onChanged: (v) => setState(() {
              _target = v;
              _amount.text = _due > 0 ? _due.toString() : '';
            }),
          ),
          const SizedBox(height: 8),
          Text(
            'Due ${Fmt.inr(_due)}${settle ? ' · settlements are approved by Accounts' : ''}',
            style: AppFonts.panel(size: 12.5, color: c.textMuted),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [for (final m in methods) ButtonSegment(value: m, label: Text(Fmt.label(m)))],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          if (_method == 'credit')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Available credit ${Fmt.inr(widget.customer.availableCredit)}',
                style: AppFonts.panel(size: 12.5, color: c.info),
              ),
            ),
          const SizedBox(height: 12),
          if (_method == 'online') ...[
            PanelDropdown<String>(
              label: 'Online mode',
              value: _onlineMode,
              items: const ['upi', 'card', 'bank transfer', 'cheque'],
              itemLabel: Fmt.label,
              onChanged: (v) => setState(() => _onlineMode = v ?? 'upi'),
            ),
            const SizedBox(height: 12),
            PanelTextField(controller: _reference, label: 'Reference / UTR / cheque no.', required: true),
            const SizedBox(height: 12),
          ],
          PanelTextField(
            controller: _amount,
            label: 'Amount (₹)',
            required: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) {
              final n = num.tryParse(v.replaceAll(',', ''));
              if (n == null || n <= 0) return 'Enter an amount greater than 0';
              if (_due > 0 && n > _due + 0.5) return 'Cannot exceed ${Fmt.inr(_due)}';
              if (_method == 'credit' && n > widget.customer.availableCredit) {
                return 'Only ${Fmt.inr(widget.customer.availableCredit)} credit is available';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          PanelDateField(
            label: 'Payment date',
            value: _date,
            clearable: false,
            lastDate: DateTime.now(),
            onChanged: (v) => setState(() => _date = v ?? _date),
          ),
          const SizedBox(height: 12),
          PanelTextField(controller: _notes, label: 'Remarks', maxLines: 2),
          const SizedBox(height: 12),
          FilePickField(
            label: 'Bill / receipt (optional)',
            picked: _bill,
            multiple: false,
            onPicked: (f) => setState(() => _bill = f),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: c.action, minimumSize: const Size.fromHeight(48)),
            onPressed: _saving ? null : _submit,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(_order != null || settle ? 'Send for approval' : 'Record Payment'),
          ),
        ],
      ),
    );
  }
}
