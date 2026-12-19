import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/repositories/customer_repository.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../widgets/web_format.dart';
import 'customer_orders.dart';
import '../../../widgets/web_dropdown.dart';

const _emerald700 = Color(0xFF047857);
const _rose700 = Color(0xFFBE123C);
const _amber500 = Color(0xFFF59E0B);

IconData orderStatusIcon(OrderStatusConfig c) => switch (c.kind) {
      'done' => Icons.check_circle_rounded,
      'truck' => Icons.local_shipping_rounded,
      'cancelled' => Icons.cancel_rounded,
      _ => Icons.schedule_rounded,
    };

/// `user.name || user.fullName || 'Customer'` — sent as cancelledBy / customerName.
String customerDisplayName(BuildContext context) {
  final raw = context.read<AuthController>().user?.raw ?? const <String, dynamic>{};
  return str(raw, const ['name', 'fullName'], 'Customer');
}

/// Status pill (sT label + icon).
class OrderStatusPill extends StatelessWidget {
  const OrderStatusPill({super.key, required this.order});
  final CustomerOrderView order;

  @override
  Widget build(BuildContext context) {
    final c = order.statusConfig;
    return StatusBadge(label: c.label, tone: c.tone, icon: orderStatusIcon(c));
  }
}

/// "Payment: pending / partial / paid" pill.
class PaymentStatusPill extends StatelessWidget {
  const PaymentStatusPill({super.key, required this.status, this.prefix = true});
  final String status;
  final bool prefix;

  static Tone toneOf(String status) => switch (status) {
        'paid' => Tone.emerald,
        'partial' => Tone.amber,
        _ => Tone.rose,
      };

  @override
  Widget build(BuildContext context) {
    final label = '${status[0].toUpperCase()}${status.substring(1)}';
    return StatusBadge(
      label: prefix ? 'Payment: $label' : status.toUpperCase(),
      tone: toneOf(status),
      icon: prefix ? Icons.credit_card_rounded : null,
    );
  }
}

/// "Order Progress — Stage n of 6" with the six-stage track.
class OrderStageTrack extends StatelessWidget {
  const OrderStageTrack({super.key, required this.rawStatus});
  final String rawStatus;

  @override
  Widget build(BuildContext context) {
    final i = orderProgressIndex(rawStatus);
    final label = i >= 0 ? orderProgressLabels[i] : orderStatusConfig(rawStatus).label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('ORDER PROGRESS',
                style: AppFonts.body(size: 10.5, weight: FontWeight.w700, letterSpacing: 0.8, color: WebColors.slate400)),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'Stage ${i + 1 < 1 ? 1 : i + 1} of 6: ',
                  style: AppFonts.body(size: 11.5, weight: FontWeight.w600, color: WebColors.slate700),
                  children: [
                    TextSpan(
                        text: label, style: AppFonts.body(size: 11.5, weight: FontWeight.w700, color: WebColors.safety600)),
                  ],
                ),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Stack(
          children: [
            Positioned(
              left: 12,
              right: 12,
              top: 11,
              child: LayoutBuilder(
                builder: (context, c) => Stack(
                  children: [
                    Container(height: 4, color: WebColors.slate200),
                    Container(height: 4, width: c.maxWidth * orderProgressFraction(rawStatus), color: WebColors.safety500),
                  ],
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var n = 0; n < orderProgressLabels.length; n++) Expanded(child: _step(n)),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _step(int n) {
    final state = orderStepState(n, rawStatus);
    final done = state == OrderStepState.done;
    final current = state == OrderStepState.current;
    return Column(
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? const Color(0xFF10B981) : Colors.white,
            border: Border.all(
              color: done
                  ? const Color(0xFF10B981)
                  : current
                  ? WebColors.safety500
                  : const Color(0xFFCBD5E1),
              width: 2,
            ),
            boxShadow: current ? const [BoxShadow(color: WebColors.safety100, spreadRadius: 3)] : null,
          ),
          child: done
              ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
              : Text('${n + 1}',
                  style: AppFonts.body(
                    size: 11,
                    weight: FontWeight.w700,
                    color: current ? WebColors.safety600 : WebColors.slate400,
                  )),
        ),
        const SizedBox(height: 4),
        Text(
          orderProgressLabels[n],
          textAlign: TextAlign.center,
          maxLines: 2,
          style: AppFonts.body(
            size: 9.5,
            weight: current ? FontWeight.w700 : FontWeight.w500,
            color: current
                ? WebColors.safety600
                : done
                ? WebColors.slate700
                : WebColors.slate400,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}

/// Red "Cancellation Notice" strip.
class CancellationNotice extends StatelessWidget {
  const CancellationNotice({super.key, required this.reason});
  final String reason;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFECDD3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 16, color: Color(0xFFE11D48)),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: 'Cancellation Notice: ',
                style: AppFonts.body(size: 12, weight: FontWeight.w700, color: const Color(0xFF9F1239)),
                children: [
                  TextSpan(text: reason, style: AppFonts.body(size: 12, color: const Color(0xFF9F1239))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Total Order Value + payment mode, Paid Amount / Remaining.
class OrderValuePanel extends StatelessWidget {
  const OrderValuePanel({super.key, required this.order});
  final CustomerOrderView order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('TOTAL ORDER VALUE',
                  style: AppFonts.body(size: 10.5, letterSpacing: 0.8, color: WebColors.slate400)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: WebColors.slate100, borderRadius: BorderRadius.circular(5)),
              child: Text(o.paymentMode,
                  style: AppFonts.body(size: 11, weight: FontWeight.w600, color: WebColors.slate700)),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(WebFmt.rupees(o.total),
            style: AppFonts.display(size: 24, weight: FontWeight.w800, color: WebColors.slate900, height: 1.15)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: WebColors.slate50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: WebColors.slate100),
          ),
          child: Row(
            children: [
              Expanded(child: _amount('Paid Amount', o.paid, _emerald700)),
              Expanded(child: _amount('Remaining', o.balance, o.balance > 0 ? WebColors.safety600 : _emerald700)),
            ],
          ),
        ),
        if (o.expectedDelivery != null) ...[
          const SizedBox(height: 6),
          Text.rich(TextSpan(
            text: 'Expected by: ',
            style: AppFonts.body(size: 12, color: WebColors.slate500),
            children: [
              TextSpan(text: webDayMonth(o.expectedDelivery!), style: AppFonts.body(size: 12, weight: FontWeight.w700)),
            ],
          )),
        ],
      ],
    );
  }

  Widget _amount(String label, num value, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.body(size: 11, color: WebColors.slate500)),
          Text(WebFmt.rupees(value), style: AppFonts.body(size: 13, weight: FontWeight.w700, color: color)),
        ],
      );
}

// ── Receipts ────────────────────────────────────────────────────────────────

bool _isPdf(String url) => url.startsWith('data:application/pdf') || RegExp(r'\.pdf($|[?#])', caseSensitive: false).hasMatch(url);

/// "View Receipt": PDFs open outside the app; images open in the
/// "Payment Receipt Preview".
Future<void> openReceipt(BuildContext context, String url) async {
  if (url.isEmpty) {
    showSnack(context, 'No receipt document is attached to this record.');
    return;
  }
  if (_isPdf(url) && !url.startsWith('data:')) {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    return;
  }
  await showDialog<void>(context: context, builder: (_) => _ReceiptPreview(url: url));
}

class _ReceiptPreview extends StatelessWidget {
  const _ReceiptPreview({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    Widget image;
    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      image = comma < 0
          ? const SizedBox()
          : Image.memory(base64Decode(url.substring(comma + 1)), fit: BoxFit.contain, errorBuilder: _broken);
    } else {
      image = Image.network(url, fit: BoxFit.contain, errorBuilder: _broken);
    }
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Payment Receipt Preview',
                          style: AppFonts.body(size: 14, weight: FontWeight.w700, color: WebColors.slate900)),
                      Text('Official material payment document',
                          style: AppFonts.body(size: 11, color: WebColors.slate500)),
                    ],
                  ),
                ),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(child: InteractiveViewer(child: image)),
            if (!url.startsWith('data:')) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open in New Tab'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _broken(BuildContext context, Object _, StackTrace? _) => Padding(
        padding: const EdgeInsets.all(24),
        child: Text('This receipt could not be shown here.',
            textAlign: TextAlign.center, style: AppFonts.body(size: 12.5, color: WebColors.slate500)),
      );
}

// ── Payment Status & Receipts ───────────────────────────────────────────────

Future<void> showPaymentStatusSheet(BuildContext context, CustomerOrderView order) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PaymentStatusSheet(order: order),
    );

class _PaymentStatusSheet extends StatelessWidget {
  const _PaymentStatusSheet({required this.order});
  final CustomerOrderView order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final rows = o.paymentRows;
    Widget tile(String label, num value, Color color, Color border, Color bg) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
            child: Column(
              children: [
                Text(label,
                    textAlign: TextAlign.center,
                    style: AppFonts.body(size: 10, weight: FontWeight.w600, letterSpacing: 0.5, color: WebColors.slate500)),
                const SizedBox(height: 3),
                FittedBox(
                  child: Text(WebFmt.rupees(value), style: AppFonts.body(size: 15, weight: FontWeight.w800, color: color)),
                ),
              ],
            ),
          ),
        );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        children: [
          Text('Payment Status — ${o.soNumber.isEmpty ? o.id : o.soNumber}',
              style: AppFonts.body(size: 16, weight: FontWeight.w700, color: WebColors.slate900)),
          const SizedBox(height: 12),
          Row(
            children: [
              tile('TOTAL AMOUNT', o.total, WebColors.slate900, WebColors.slate200, Colors.white),
              const SizedBox(width: 8),
              tile('PAID AMOUNT', o.paid, const Color(0xFF059669), const Color(0xFFA7F3D0), const Color(0xFFF5FDF9)),
              const SizedBox(width: 8),
              tile('REMAINING', o.balance, const Color(0xFFEF4444), WebColors.safety200, const Color(0xFFFFFBF7)),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: WebColors.slate50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: WebColors.slate100),
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Payment Status: ', style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.slate500)),
                  PaymentStatusPill(status: o.payStatus, prefix: false),
                ]),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Payment Mode: ', style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.slate500)),
                  Text(o.paymentMode.isEmpty ? 'Online Payment' : o.paymentMode,
                      style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.slate800)),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text('Payment History (${o.paymentHistoryCount})',
                    style: AppFonts.body(size: 13.5, weight: FontWeight.w700, color: WebColors.slate800)),
              ),
              Text('Total Paid: ${WebFmt.rupees(o.paid)}',
                  style: AppFonts.body(size: 12, weight: FontWeight.w700, color: _emerald700)),
            ],
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: WebColors.slate200),
              ),
              child: Text('No payment entries recorded yet.',
                  textAlign: TextAlign.center,
                  style: AppFonts.body(size: 12.5, color: WebColors.slate400).copyWith(fontStyle: FontStyle.italic)),
            )
          else
            for (var i = 0; i < rows.length; i++) _paymentRow(context, i + 1, rows[i]),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _paymentRow(BuildContext context, int n, PaymentRow p) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: WebColors.slate200),
        ),
        child: Row(
          children: [
            Text('#$n', style: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.slate500)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(WebFmt.rupees(p.amount),
                          style: AppFonts.body(size: 14, weight: FontWeight.w700, color: const Color(0xFF059669))),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: WebColors.slate100, borderRadius: BorderRadius.circular(5)),
                          child: Text(p.mode,
                              overflow: TextOverflow.ellipsis,
                              style: AppFonts.body(size: 10.5, weight: FontWeight.w500, color: WebColors.slate700)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text('${webShortDate(p.date)} · Collected by ${p.collectedBy}',
                      style: AppFonts.body(size: 11.5, color: WebColors.slate500)),
                ],
              ),
            ),
            if (p.receipt.isNotEmpty)
              TextButton.icon(
                onPressed: () => openReceipt(context, p.receipt),
                icon: const Icon(Icons.receipt_long_rounded, size: 15),
                label: const Text('View Receipt'),
                style: TextButton.styleFrom(foregroundColor: WebColors.safety700, textStyle: AppFonts.body(size: 12, weight: FontWeight.w600)),
              )
            else
              Text('—', style: AppFonts.body(size: 12, color: WebColors.slate400)),
          ],
        ),
      );
}

// ── Cancel Order ────────────────────────────────────────────────────────────

/// "Cancel Order" form. Returns true when the order was cancelled.
Future<bool> showCancelOrderSheet(BuildContext context, CustomerOrderView order) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CancelSheet(order: order),
  );
  return done == true;
}

class _CancelSheet extends StatefulWidget {
  const _CancelSheet({required this.order});
  final CustomerOrderView order;

  @override
  State<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends State<_CancelSheet> {
  final _reason = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      showSnack(context, 'Please enter a cancellation reason.');
      return;
    }
    final o = widget.order;
    setState(() => _busy = true);
    try {
      await context.read<CustomerRepository>().cancelOrder(o.id, reason: reason, cancelledBy: customerDisplayName(context));
      if (!mounted) return;
      showSnack(context, 'Order ${o.soNumber} has been cancelled.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message.isEmpty ? 'Failed to cancel order.' : e.message);
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to cancel order.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const Icon(Icons.cancel_outlined, size: 20, color: Color(0xFFE11D48)),
              const SizedBox(width: 8),
              Text('CANCEL ORDER', style: AppFonts.display(size: 17, weight: FontWeight.w700, color: WebColors.slate900)),
            ]),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: WebColors.slate50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: WebColors.slate100),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _line('Order Number: ', o.soNumber, WebColors.slate800),
                  _line('Product: ', o.product.isEmpty ? 'Construction Materials' : o.product, WebColors.slate500),
                  _line('Value: ', WebFmt.rupees(o.cancelValue), WebColors.slate500),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text.rich(TextSpan(
              text: 'Reason for Cancellation ',
              style: AppFonts.body(size: 12.5, weight: FontWeight.w600, color: WebColors.slate700),
              children: [TextSpan(text: '*', style: AppFonts.body(size: 12.5, color: const Color(0xFFF43F5E)))],
            )),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final r in cancelReasonChips)
                  ActionChip(
                    label: Text(r, style: AppFonts.body(size: 11.5, color: WebColors.slate700)),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: WebColors.slate200),
                    shape: const StadiumBorder(),
                    onPressed: () => setState(() => _reason.text = r),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reason,
              minLines: 3,
              maxLines: 5,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Please type your reason for cancelling this order...'),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep Order')),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
                    onPressed: _busy || _reason.text.trim().isEmpty ? null : _submit,
                    child: Text(_busy ? 'Cancelling...' : 'Confirm Cancellation'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(String label, String value, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text.rich(TextSpan(
          text: label,
          style: AppFonts.body(size: 12, color: color),
          children: [TextSpan(text: value, style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.slate800))],
        )),
      );
}

// ── Rate & Review / complaint ───────────────────────────────────────────────

/// "Order Rating & Review" form; submits the rating (and the vendor rating
/// when the delivering vendor is known).
Future<void> showReviewSheet(BuildContext context, CustomerOrderView order) async {
  final review = await showModalBottomSheet<OrderReview>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReviewSheet(order: order),
  );
  if (review == null || !context.mounted) return;
  showSnack(
    context,
    review.isComplaint
        ? 'Complaint registered successfully! Our vendor management team has been notified.'
        : 'Thank you! Your product and delivery rating has been submitted successfully.',
  );
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({required this.order});
  final CustomerOrderView order;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  int _overall = 5;
  int _quality = 5;
  int _delivery = 5;
  int _behaviour = 5;
  bool _complaint = false;
  bool _busy = false;
  String? _complaintType; // null = the form's initial "Damaged Material"
  final _comment = TextEditingController();
  final _complaintText = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    _complaintText.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_complaint && _complaintText.text.trim().isEmpty) {
      showSnack(context, 'Please describe the complaint details.');
      return;
    }
    final review = OrderReview(
      overall: _overall,
      productQuality: _quality,
      deliveryService: _delivery,
      behaviour: _behaviour,
      comment: _comment.text,
      isComplaint: _complaint,
      complaintType: _complaintType ?? defaultComplaintType,
      complaintText: _complaintText.text,
    );
    setState(() => _busy = true);
    await CustomerOrdersApi(context.read<ApiClient>()).submitReview(widget.order, review, customerDisplayName(context));
    if (mounted) Navigator.pop(context, review);
  }

  Widget _stars(int value, ValueChanged<int> onChanged, double size) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            GestureDetector(
              onTap: () => setState(() => onChanged(i)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Icon(Icons.star_rounded, size: size, color: i <= value ? const Color(0xFFFBBF24) : WebColors.slate200),
              ),
            ),
        ],
      );

  Widget _criterion(String label, int value, ValueChanged<int> onChanged) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: AppFonts.body(size: 12, color: WebColors.slate500))),
            _stars(value, onChanged, 22),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final label = AppFonts.body(size: 11.5, weight: FontWeight.w600, letterSpacing: 0.4, color: WebColors.slate700);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_complaint ? 'FILE COMPLAINT & REVIEW' : 'ORDER RATING & REVIEW',
                style: AppFonts.display(size: 17, weight: FontWeight.w700, color: WebColors.slate900)),
            Text.rich(TextSpan(
              text: 'Order ID: ',
              style: AppFonts.body(size: 11.5, color: WebColors.slate500),
              children: [
                TextSpan(text: o.soNumber, style: AppFonts.body(size: 11.5, weight: FontWeight.w700, color: WebColors.slate800)),
                if (o.deliveryVendor.isNotEmpty) ...[
                  const TextSpan(text: ' · Vendor: '),
                  TextSpan(
                      text: o.deliveryVendor,
                      style: AppFonts.body(size: 11.5, weight: FontWeight.w700, color: WebColors.safety600)),
                ],
              ],
            )),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: WebColors.slate50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: WebColors.slate100),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('PURCHASED MATERIAL',
                      style: AppFonts.body(size: 10.5, weight: FontWeight.w600, letterSpacing: 0.6, color: WebColors.slate400)),
                  Text(o.product.isEmpty ? 'Construction Material Supplies' : o.product,
                      style: AppFonts.body(size: 12.5, weight: FontWeight.w700, color: WebColors.slate800)),
                  Text('Quantity: ${o.quantity.isEmpty ? 'Bulk' : o.quantity}',
                      style: AppFonts.body(size: 12, color: WebColors.slate500)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text.rich(TextSpan(
                    text: 'OVERALL SATISFACTION RATING ',
                    style: label,
                    children: [TextSpan(text: '*', style: AppFonts.body(size: 11.5, color: const Color(0xFFF43F5E)))],
                  )),
                ),
                Text(overallRatingText(_overall),
                    style: AppFonts.body(size: 11.5, weight: FontWeight.w700, color: WebColors.safety600)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _stars(_overall, (v) => _overall = v, 34),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(6)),
                  child: Text('$_overall / 5.0',
                      style: AppFonts.body(size: 12, weight: FontWeight.w700, color: const Color(0xFF92400E))),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: WebColors.slate200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('PERFORMANCE CRITERIA',
                      style: AppFonts.body(size: 11, weight: FontWeight.w600, letterSpacing: 0.6, color: WebColors.slate500)),
                  const SizedBox(height: 4),
                  _criterion('Product Quality:', _quality, (v) => _quality = v),
                  _criterion('Delivery Punctuality:', _delivery, (v) => _delivery = v),
                  _criterion('Driver / Vendor Communication:', _behaviour, (v) => _behaviour = v),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text('CUSTOMER REVIEW & COMMENTS', style: label),
            const SizedBox(height: 4),
            TextField(
              controller: _comment,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'Share your experience about material quality, unloading, and timeliness...',
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7F8),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFECDD3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () => setState(() => _complaint = !_complaint),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Checkbox(
                          value: _complaint,
                          activeColor: const Color(0xFFE11D48),
                          visualDensity: VisualDensity.compact,
                          onChanged: (v) => setState(() => _complaint = v ?? false),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 6),
                              Text('I want to register a Complaint against this order / vendor',
                                  style: AppFonts.body(size: 12, weight: FontWeight.w700, color: const Color(0xFF881337))),
                              Text(
                                'Complaints are flagged immediately in the Vendor Management Complaints tab for administrative action.',
                                style: AppFonts.body(size: 11, color: _rose700),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_complaint) ...[
                    const Divider(height: 18, color: Color(0xFFFECDD3)),
                    Text('Complaint Category *',
                        style: AppFonts.body(size: 12, weight: FontWeight.w600, color: const Color(0xFF881337))),
                    const SizedBox(height: 4),
                    WebDropdownField<String>(
                      initialValue: _complaintType,
                      isExpanded: true,
                      hint: Text(complaintCategories.first, style: AppFonts.body(size: 12.5, color: WebColors.slate900)),
                      items: [
                        for (final c in complaintCategories)
                          DropdownMenuItem(value: c, child: Text(c, style: AppFonts.body(size: 12.5))),
                      ],
                      onChanged: (v) => setState(() => _complaintType = v),
                    ),
                    const SizedBox(height: 10),
                    Text('Complaint Description *',
                        style: AppFonts.body(size: 12, weight: FontWeight.w600, color: const Color(0xFF881337))),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _complaintText,
                      minLines: 3,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        hintText: 'Please explain the exact issue in detail so our team can resolve it...',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    style: _complaint ? ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE11D48)) : null,
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _busy
                          ? 'Submitting…'
                          : _complaint
                          ? 'Submit Complaint & Review'
                          : 'Submit Review',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Star icon colour used by the Rate buttons.
const rateStarColor = _amber500;
