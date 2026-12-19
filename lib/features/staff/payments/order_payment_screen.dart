import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/models/order.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../orders/order_models.dart';
import '../orders/order_widgets.dart';
import '../orders/orders_repository.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'payment_calc.dart';
import 'payment_sheets.dart' show paymentActorName;

/// utils/paymentMethods.js
const paymentMethods = {'credit': 'Credit', 'cash': 'Cash', 'online': 'Online Payment'};
const onlineModes = {'card': 'Card', 'upi': 'UPI', 'bank transfer': 'Bank Transfer', 'cheque': 'Cheque'};

String paymentMethodOfMode(String mode) {
  final m = mode.toLowerCase().trim();
  if (m.contains('credit')) return 'credit';
  if (m == 'cash') return 'cash';
  return 'online';
}

String? onlineModeOf(String mode) {
  final m = mode.toLowerCase().trim();
  if (onlineModes.containsKey(m)) return m;
  if (m == 'gpay') return 'upi';
  if (m == 'check') return 'cheque';
  return null;
}

/// Credit figures of the payment modal: the limit (customer, else the order's
/// credit terms) and what is still available.
({num limit, num available}) paymentCreditOf(Order o, PayCustomer? customer) {
  final terms = jsNum(pick(o.raw, 'creditTerms.creditLimit'));
  if (customer == null) return (limit: terms, available: terms);
  final limit = jsTruthy(customer.raw['creditLimit']) ? jsNum(customer.raw['creditLimit']) : terms;
  final available = customer.raw['availableCredit'] != null
      ? jsNum(customer.raw['availableCredit'])
      : jsNum(customer.raw['creditLimit']);
  return (limit: limit, available: available);
}

/// `M/D/YYYY` of a payment's `date || paymentDate` (the history Date column).
String paymentHistoryDate(LedgerPayment p) {
  final raw = jsStr(p.raw, const ['date', 'paymentDate']);
  if (raw.isEmpty) return '—';
  final d = DateTime.tryParse(raw)?.toLocal();
  return d == null ? raw : '${d.month}/${d.day}/${d.year}';
}

/// Record / edit / delete payment installments for one order — the live
/// "Update Payment Status" modal (`C2`). Every change is sent to Accounts for
/// approval.
class OrderPaymentScreen extends StatefulWidget {
  const OrderPaymentScreen({super.key, required this.orderId});
  final String orderId;

  @override
  State<OrderPaymentScreen> createState() => _OrderPaymentScreenState();
}

class _OrderPaymentScreenState extends State<OrderPaymentScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _remarks = TextEditingController();

  Order? _order;
  PayCustomer? _customer;
  Object? _error;
  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  bool _changed = false;

  String _status = 'pending';
  String _method = 'online';
  String? _onlineMode;
  String _receipt = '';
  LedgerPayment? _editing;
  int _editingIndex = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final repo = OrdersRepository.of(context);
    try {
      final order = await repo.order(widget.orderId);
      PayCustomer? customer;
      try {
        customer = modalCustomerFor(order, await repo.customers());
      } catch (_) {
        customer = null; // Credit / excess helpers need CRM access; payments still work.
      }
      if (!mounted) return;
      setState(() {
        _order = order;
        _customer = customer;
        _error = null;
        _resetForm(order);
      });
    } catch (e) {
      if (!mounted) return;
      if (_order == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setMode(String mode) {
    _method = paymentMethodOfMode(mode);
    _onlineMode = _method == 'online' ? onlineModeOf(mode) : null;
  }

  void _resetForm(Order o) {
    final raw = '${o.raw['paymentStatus'] ?? ''}'.toLowerCase();
    _status = o.payBalance <= 0 && (o.payTotal > 0 || o.payPaid > 0)
        ? 'paid'
        : (o.payPaid > 0 || raw == 'partial')
        ? 'partial'
        : raw == 'paid'
        ? 'paid'
        : 'pending';
    final mode = jsStr(o.raw, const ['paymentMode', 'mode']);
    _setMode(mode.isEmpty ? 'online payment' : mode.toLowerCase().trim());
    _amount.clear();
    _reference.clear();
    _remarks.clear();
    _receipt = '';
    _editing = null;
  }

  num get _total => _order?.payTotal ?? 0;
  num get _paid => _order?.payPaid ?? 0;
  num get _remaining => _order?.payBalance ?? 0;
  num get _newAmount => num.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;

  /// Fully paid: ₹0 balance (with a total, payments or a stored balance) or
  /// payment status "paid".
  bool get _fullyPaid {
    final o = _order;
    if (o == null) return false;
    return (_remaining <= 0 && (_total > 0 || _paid > 0 || o.raw.containsKey('balanceAmount'))) ||
        '${o.raw['paymentStatus'] ?? ''}'.toLowerCase() == 'paid';
  }

  bool get _disabled => _fullyPaid && _editing == null;

  ({num limit, num available}) get _credit =>
      _order == null ? (limit: 0, available: 0) : paymentCreditOf(_order!, _customer);

  String get _paymentMode {
    final m = _method == 'online' ? (_onlineMode ?? '') : _method;
    return m.isEmpty ? 'online payment' : m;
  }

  void _onAmountChanged(String _) {
    final a = _newAmount;
    final rem = _remaining;
    setState(() {
      if (a >= rem && rem > 0) {
        _status = 'paid';
      } else if (a > 0 && a < rem) {
        _status = 'partial';
      } else if (a == 0) {
        _status = _paid > 0 ? 'partial' : 'pending';
      }
    });
  }

  void _onStatusChanged(String? v) {
    if (v == null) return;
    setState(() {
      _status = v;
      if (v == 'paid') _amount.text = _remaining > 0 ? _fmt(_remaining) : '0';
      if (v == 'pending') _amount.text = '0';
    });
  }

  static String _fmt(num v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

  void _useCredit() {
    if (_disabled) return;
    final credit = _credit;
    if (credit.limit <= 0) return showSnack(context, 'No credit limit has been set for this customer.');
    if (credit.available <= 0) {
      return showSnack(context, 'Customer has exhausted their available credit limit.');
    }
    final amt = math.min(_remaining, credit.available);
    setState(() {
      _amount.text = _fmt(amt);
      _method = 'credit';
      _onlineMode = null;
    });
    _onAmountChanged(_amount.text);
    showSnack(context, 'Applied ₹${groupWhole(amt)} from customer credit limit.');
  }

  void _useExcess() {
    final amt = math.min(_remaining, _excessCredit);
    setState(() {
      _amount.text = _fmt(amt);
      _method = 'online';
      _onlineMode = null;
    });
    _onAmountChanged(_amount.text);
    showSnack(context, 'Filled ₹${groupWhole(amt)} from customer excess credit.');
  }

  num get _excessCredit => jsNum(jsOr(_customer?.raw ?? const {}, const ['excessCredit']));

  Future<void> _pickReceipt(String source) async {
    try {
      final files = source == 'file'
          ? await pickDocuments(extensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'])
          : await pickImages(camera: source == 'camera');
      if (files.isEmpty) return;
      final f = files.first;
      if (!(f.isImage || f.extension == 'pdf')) {
        if (mounted) showSnack(context, 'Please upload an image file (PNG, JPG, WEBP) or PDF receipt.');
        return;
      }
      if (await f.length() > 10 * 1024 * 1024) {
        if (mounted) showSnack(context, 'Receipt must be smaller than 10MB.');
        return;
      }
      if (!mounted) return;
      setState(() => _uploading = true);
      try {
        final url = await OrdersRepository.of(context).uploadReceipt(f);
        if (url.isEmpty) throw StateError('no url');
        if (!mounted) return;
        setState(() => _receipt = url);
        showSnack(context, 'Bill receipt uploaded to S3 successfully!');
      } catch (_) {
        // Same fallback as the web: send the file inline; the server stores it on save.
        final bytes = await f.file.readAsBytes();
        if (!mounted) return;
        setState(() => _receipt = 'data:${mimeTypeFor(f.extension)};base64,${base64Encode(bytes)}');
        showSnack(context, 'Receipt attached! It will be stored in S3 upon saving.');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Failed to read receipt file.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// `_id || id || sno ?? index + 1` — the id the payment routes take.
  static String paymentKey(LedgerPayment p, int index) {
    if (p.id.isNotEmpty) return p.id;
    final sno = p.raw['sno'];
    return sno != null ? '$sno' : '${index + 1}';
  }

  void _startEdit(LedgerPayment p, int index) {
    final mode = jsStr(p.raw, const ['paymentMode', 'mode']);
    final lower = mode.isEmpty ? 'online payment' : mode.toLowerCase().trim();
    setState(() {
      _editing = p;
      _editingIndex = index;
      _amount.text = _fmt(p.amount);
      _setMode(p.method == 'online' && onlineModeOf(lower) == null ? 'online payment' : lower);
      _reference.text = p.referenceId;
      _remarks.text = p.comments;
      _receipt = jsStr(p.raw, const ['billImage', 'receiptImage', 'receipt', 'receiptUrl', 'bill', 'billUrl']);
      final s = jsStr(p.raw, const ['paymentStatus']).toLowerCase();
      _status = const ['pending', 'partial', 'paid'].contains(s)
          ? s
          : ((p.balanceAfter ?? 1) <= 0 ? 'paid' : 'partial');
    });
  }

  String? _validateMethod() {
    if (!paymentMethods.containsKey(_method)) return 'Choose a payment method.';
    if (_method == 'online') {
      if (_onlineMode == null) return 'Choose the payment mode: Card, UPI, Bank Transfer or Cheque.';
      if (_reference.text.trim().isEmpty) {
        return 'Enter the Reference ID (transaction / UTR / cheque number).';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final o = _order;
    if (o == null || !_form.currentState!.validate()) return;
    final amount = _newAmount;
    final remaining = _remaining;
    if (_editing == null && (remaining <= 0 || _fullyPaid) && amount <= 0) {
      return showSnack(
        context,
        'This order is already fully settled (₹0 balance). Enter an amount if recording an advance or excess deposit.',
      );
    }
    final methodError = _validateMethod();
    if (methodError != null) return showSnack(context, methodError);

    final me = paymentActorName(context);
    final mode = _paymentMode;
    final isCredit = mode == 'credit' || mode.contains('credit');
    final remarks = _remarks.text.trim();
    final proof = _method == 'online' || _editing != null ? _receipt : '';
    final common = <String, dynamic>{
      'paymentMode': mode,
      'paymentMethod': _method,
      'referenceId': _method == 'online' ? _reference.text.trim() : '',
      'remarks': remarks,
      'billImage': proof,
      'receiptImage': proof,
      'receipt': proof,
      'collectedBy': me,
    };
    final repo = OrdersRepository.of(context);

    setState(() => _saving = true);
    try {
      String message;
      if (_editing != null) {
        if (amount <= 0) {
          showSnack(context, 'Please enter a valid payment amount greater than 0.');
          return;
        }
        await repo.updatePayment(o.id, paymentKey(_editing!, _editingIndex), {
          ...common,
          'amount': amount,
          'type': isCredit ? 'Credit Payment' : (_editing!.type.isEmpty ? 'Order Payment' : _editing!.type),
          'paymentStatus': _status,
          'comments': remarks.isNotEmpty ? remarks : 'Updated installment ($mode)',
        });
        message =
            'Payment change sent to Accounts for approval. The current payment stays until Accounts approves.';
      } else {
        var payAmount = amount;
        if (payAmount <= 0) {
          if (_status == 'paid' && remaining > 0) {
            payAmount = remaining;
          } else {
            showSnack(
              context,
              'Enter the payment amount. Payment status changes automatically once Accounts approves the payment.',
            );
            return;
          }
        }
        final excess = amount <= 0
            ? 0
            : (payAmount > remaining && remaining > 0)
            ? payAmount - remaining
            : (remaining <= 0 ? payAmount : 0);
        final now = DateTime.now();
        String two(int v) => v.toString().padLeft(2, '0');
        await repo.addPayment(o.id, {
          ...common,
          'amount': payAmount,
          'type': excess > 0 ? 'Order Payment & Excess' : (isCredit ? 'Credit Payment' : 'Order Payment'),
          'paymentStatus': amount <= 0 || payAmount >= remaining ? 'paid' : _status,
          'comments': remarks.isNotEmpty
              ? remarks
              : amount <= 0
              ? 'Settled outstanding balance via $mode'
              : excess > 0
              ? 'Payment received with ₹${groupWhole(excess)} excess stored'
              : 'Payment received via $mode',
          'date': '${now.year}-${two(now.month)}-${two(now.day)}',
          'time': '${two(now.hour)}:${two(now.minute)}',
        });
        message = isCredit
            ? '₹${groupWhole(payAmount)} put on credit. It stays in the balance due until the customer settles '
                  'credit (Settle Credit → Accounts approval).'
            : 'Payment of ₹${groupWhole(payAmount)} sent to Accounts for approval. Status shows WAITING until it '
                  'is approved.';
      }
      _changed = true;
      if (!mounted) return;
      showSnack(context, message);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(LedgerPayment p, int index) async {
    final ok = await confirmAction(
      context,
      title: 'Delete payment record?',
      message: 'Are you sure you want to delete this payment installment?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted || _order == null) return;
    final id = paymentKey(p, index);
    final done = await runAction(
      context,
      () => OrdersRepository.of(context).deletePayment(_order!.id, id),
      success:
          'Payment removal sent to Accounts for approval. It stays on the order until Accounts approves.',
    );
    if (done) {
      _changed = true;
      if (_editing != null && paymentKey(_editing!, _editingIndex) == id) {
        setState(() => _resetForm(_order!));
      }
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = OrderRoles.of(context);
    final canWrite = roles.canCreatePayment || roles.canUpdatePayment;
    final ref = _order == null ? '' : jsStr(_order!.raw, const ['orderNumber', 'soNumber', '_id', 'id']);
    return RequireAccess(
      module: ModuleKeys.payments,
      title: 'Payment Details',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) Navigator.of(context).pop(_changed);
        },
        child: Scaffold(
          appBar: AppBar(
            title: LiveTitle(Text(_order == null ? 'Update Payment Status' : 'Update Payment Status - $ref')),
flexibleSpace: const AppBarSkyline(),
          ),
          body: _order == null
              ? (_loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load))
              : RefreshIndicator(onRefresh: _load, child: _body(context, _order!, roles, canWrite)),
          bottomNavigationBar: _order == null || !canWrite
              ? null
              : SubmitBar(
                  label: _disabled ? 'Order Fully Paid' : 'Save Payment Status',
                  icon: _disabled ? Icons.verified_rounded : Icons.send_rounded,
                  loading: _saving || _uploading,
                  onPressed: _disabled ? null : _save,
                ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Order o, OrderRoles roles, bool canWrite) {
    final c = context.panel;
    final open = asJsonList(o.raw['pendingPayments']).where((r) => r['status'] == 'pending').map(PaymentRequest.new);
    final ledger = o.ledger;
    final remaining = _remaining;
    final excessCredit = _excessCredit;
    final credit = _credit;
    final newRemaining = math.max(0, remaining - _newAmount);
    final overpay = _newAmount > remaining && remaining > 0;
    final collector = paymentActorName(context);
    return Form(
      key: _form,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (credit.limit > 0) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: 'Credit Limit: ₹${groupWhole(credit.limit)}  |  '),
                              TextSpan(
                                text: 'Available: ₹${groupWhole(credit.available)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: credit.available <= (_customer?.creditAlertThreshold ?? 0)
                                      ? c.danger
                                      : c.success,
                                ),
                              ),
                            ],
                          ),
                          style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                        ),
                      ),
                      if (canWrite)
                        TextButton(
                          onPressed: _disabled || credit.available <= 0 ? null : _useCredit,
                          child: const Text('Use Credit Limit'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: MiniStat(label: 'Total Amount', value: '₹${groupWhole(_total)}'),
                    ),
                    Expanded(
                      child: MiniStat(label: 'Paid Amount', value: '₹${groupWhole(_paid)}', color: c.success),
                    ),
                    Expanded(
                      child: MiniStat(
                        label: 'Remaining',
                        value: '₹${groupWhole(remaining)}',
                        color: remaining <= 0 ? c.success : c.warning,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_fullyPaid && _editing == null) ...[
            const SizedBox(height: 10),
            NoticeBanner(
              color: c.success,
              icon: Icons.verified_rounded,
              title: 'Order Fully Settled — Outstanding Balance is ₹0',
              message:
                  'All payment installments have been received and verified. The payment status is marked as PAID '
                  'and new payment submissions or receipt uploads are disabled.',
            ),
          ],
          if (canWrite && !_disabled) ...[
            const SizedBox(height: 12),
            FormSection(
              title: _editing == null
                  ? 'Record Payment / Installment'
                  : 'Editing installment #${_editing!.sno > 0 ? _editing!.sno : _editingIndex + 1}',
              icon: _editing == null ? Icons.currency_rupee_rounded : Icons.edit_outlined,
              trailing: _editing == null
                  ? null
                  : TextButton(
                      onPressed: () => setState(() => _resetForm(o)),
                      child: const Text('Cancel Edit'),
                    ),
              children: [
                PanelDropdown<String>(
                  key: ValueKey('status-$_status'),
                  label: 'Payment Status',
                  required: true,
                  value: _status,
                  items: const ['pending', 'partial', 'paid'],
                  itemLabel: Fmt.label,
                  onChanged: _onStatusChanged,
                ),
                if (excessCredit > 0 && remaining > 0)
                  NoticeBanner(
                    color: c.info,
                    icon: Icons.info_outline_rounded,
                    title: 'Customer has ₹${groupWhole(excessCredit)} active Excess Balance available.',
                    trailing: TextButton(
                      onPressed: _useExcess,
                      child: Text('Use ₹${groupWhole(math.min(remaining, excessCredit))} from Excess'),
                    ),
                  ),
                PanelTextField(
                  controller: _amount,
                  label: 'New Payment',
                  hint: 'e.g. ₹${groupWhole(remaining)}',
                  icon: Icons.currency_rupee_rounded,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    if (_editing == null && _status == 'paid' && _remaining > 0 && v.trim().isEmpty) {
                      return null;
                    }
                    return Validators.positive(v);
                  },
                  onChanged: _onAmountChanged,
                  suffix: credit.limit > 0
                      ? TextButton(onPressed: _useCredit, child: const Text('Use Credit'))
                      : null,
                ),
                Text(
                  'New Remaining: ₹${groupWhole(newRemaining)}',
                  style: AppFonts.panel(
                    size: 13,
                    weight: FontWeight.w600,
                    color: newRemaining <= 0 ? c.success : c.textSecondary,
                  ),
                ),
                Text(
                  'Payment Method *',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final e in paymentMethods.entries)
                      ChoiceChip(
                        label: Text(
                          e.key == 'credit' && credit.available <= 0 && _method != 'credit'
                              ? 'Credit (not available)'
                              : e.value,
                        ),
                        selected: _method == e.key,
                        onSelected: e.key == 'credit' && credit.available <= 0 && _method != 'credit'
                            ? null
                            : (_) => setState(() {
                                _method = e.key;
                                if (e.key != 'online') {
                                  _onlineMode = null;
                                  _reference.clear();
                                }
                              }),
                      ),
                  ],
                ),
                if (_method == 'online') ...[
                  PanelDropdown<String>(
                    label: 'Payment Mode',
                    required: true,
                    hint: 'Card / UPI / Bank Transfer / Cheque',
                    value: _onlineMode,
                    items: onlineModes.keys.toList(),
                    itemLabel: (k) => onlineModes[k]!,
                    onChanged: (v) => setState(() => _onlineMode = v),
                  ),
                  PanelTextField(
                    controller: _reference,
                    label: 'Reference ID',
                    hint: _onlineMode == 'cheque' ? 'Cheque number' : 'Transaction / UTR ID',
                    icon: Icons.tag_rounded,
                    required: true,
                    maxLength: 80,
                  ),
                  _ReceiptField(
                    receipt: _receipt,
                    uploading: _uploading,
                    onPick: _pickReceipt,
                    onRemove: () => setState(() => _receipt = ''),
                  ),
                ],
                PanelTextField(
                  controller: _remarks,
                  label: 'Remarks',
                  hint: _method == 'credit'
                      ? 'e.g. credit terms agreed with the customer'
                      : 'Notes about this payment',
                  maxLines: 2,
                  maxLength: 500,
                ),
                if (overpay)
                  NoticeBanner(
                    color: c.success,
                    icon: Icons.check_circle_outline_rounded,
                    title: 'Customer Overpayment: ₹${groupWhole(_newAmount - remaining)} Excess Amount',
                    message:
                        '• ₹${groupWhole(remaining)} will be applied to settle the outstanding balance (Order will be '
                        'marked PAID).\n'
                        "• ₹${groupWhole(_newAmount - remaining)} will be stored separately in Customer's Excess "
                        'Balance and listed under the Excess Amount tab in Payment Details.',
                  ),
              ],
            ),
          ],
          if (open.isNotEmpty) ...[
            const SizedBox(height: 10),
            NoticeBanner(
              color: c.warning,
              icon: Icons.hourglass_top_rounded,
              title: 'Waiting for Accounts approval',
              message: open
                  .map((r) => '${r.summary} (${r.mode.isEmpty ? '—' : r.mode}) by ${r.requestedBy}')
                  .join('\n'),
            ),
          ],
          const SizedBox(height: 12),
          PanelSectionTitle(
            'Payment History (${ledger.length})',
            trailing: Text(
              'Total Paid: ₹${groupWhole(_paid)}',
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.success),
            ),
          ),
          if (ledger.isEmpty)
            PanelCard(
              child: Text(
                'No payment history recorded yet.',
                style: AppFonts.panel(size: 13, color: c.textMuted),
              ),
            )
          else
            for (var i = 0; i < ledger.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _InstallmentCard(
                  payment: ledger[i],
                  index: i,
                  total: _total,
                  fallbackCollector: collector,
                  onEdit: roles.canUpdatePayment ? () => _startEdit(ledger[i], i) : null,
                  onDelete: roles.canDeletePayment ? () => _delete(ledger[i], i) : null,
                ),
              ),
        ],
      ),
    );
  }
}

class _ReceiptField extends StatelessWidget {
  const _ReceiptField({
    required this.receipt,
    required this.uploading,
    required this.onPick,
    required this.onRemove,
  });
  final String receipt;
  final bool uploading;
  final ValueChanged<String> onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final pdf = receipt.toLowerCase().contains('.pdf') || receipt.startsWith('data:application/pdf');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Attach Proof',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 8),
        if (uploading)
          const Row(
            children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Text('Uploading to S3...'),
            ],
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => onPick('camera'),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Camera'),
              ),
              OutlinedButton.icon(
                onPressed: () => onPick('gallery'),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(receipt.isEmpty ? 'Upload File' : 'Change Receipt'),
              ),
              OutlinedButton.icon(
                onPressed: () => onPick('file'),
                icon: const Icon(Icons.attach_file_rounded, size: 18),
                label: const Text('PDF'),
              ),
            ],
          ),
          if (receipt.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                pdf
                    ? OutlinedButton.icon(
                        onPressed: () => openFileUrl(context, receipt),
                        icon: Icon(Icons.picture_as_pdf_rounded, color: c.danger, size: 18),
                        label: const Text('Receipt.pdf'),
                      )
                    : ProofThumb(url: receipt, size: 52),
                const Spacer(),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: c.danger),
                  onPressed: onRemove,
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
        ],
        const SizedBox(height: 4),
        Text(
          'Screenshot / receipt (image or PDF, max 5 MB)',
          style: AppFonts.panel(size: 11.5, color: c.textMuted),
        ),
      ],
    );
  }
}

class _InstallmentCard extends StatelessWidget {
  const _InstallmentCard({
    required this.payment,
    required this.index,
    required this.total,
    required this.fallbackCollector,
    this.onEdit,
    this.onDelete,
  });
  final LedgerPayment payment;
  final int index;
  final num total;
  final String fallbackCollector;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final p = payment;
    final mode = paymentModeLabel(jsStr(p.raw, const ['paymentMode', 'mode']), p.type);
    final paidSoFar = p.raw.containsKey('paidAmount') ? jsNum(p.raw['paidAmount']) : p.amount;
    final balance = p.raw.containsKey('balanceAmount')
        ? jsNum(p.raw['balanceAmount'])
        : math.max(0, total - jsNum(jsOr(p.raw, const ['paidAmount', 'amount'])));
    final collector = jsStr(p.raw, const ['collectedBy', 'recordedBy']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${index + 1}',
                style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textMuted),
              ),
              const SizedBox(width: 8),
              Text(
                '₹${groupWhole(p.amount)}',
                style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: c.success),
              ),
              const SizedBox(width: 8),
              StatusBadge(label: mode, tone: paymentModeTone(mode), dense: true),
              const Spacer(),
              if (onEdit != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Edit this installment',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 19),
                ),
              if (onDelete != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Delete installment',
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: c.danger),
                ),
            ],
          ),
          Text(
            [
              paymentHistoryDate(p),
              if (p.referenceId.isNotEmpty) 'Ref: ${p.referenceId}',
            ].join(' • '),
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: MiniStat(label: 'Paid So Far', value: '₹${groupWhole(paidSoFar)}'),
              ),
              Expanded(
                child: MiniStat(label: 'Balance', value: '₹${groupWhole(balance)}'),
              ),
              if (p.receipt.isNotEmpty) ...[
                ProofThumb(url: p.receipt, size: 40),
                if (p.receipt.startsWith('http'))
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Tooltip(
                      message: 'Securely stored in AWS S3',
                      child: Icon(Icons.verified_user_outlined, size: 16, color: c.success),
                    ),
                  ),
              ] else
                Text('—', style: AppFonts.panel(size: 12, color: c.textMuted)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Collected By: ${collector.isNotEmpty ? collector : fallbackCollector}',
            style: AppFonts.panel(size: 11.5, color: c.textSubtle),
          ),
        ],
      ),
    );
  }
}
