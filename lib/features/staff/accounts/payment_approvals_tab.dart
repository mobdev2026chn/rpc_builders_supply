import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../hr/hr_widgets.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'accounts_models.dart';
import 'accounts_repository.dart';
import 'accounts_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Payment Approvals (live web: t2e)
// Payments recorded on orders (and credit settlements) wait here. Approving
// applies the payment to the order; rejecting closes the request.
// ═══════════════════════════════════════════════════════════════════════════

const _settlementPurple = Color(0xFF7C3AED);
const _holdGold = Color(0xFFCA8A04);

class PaymentApprovalsTab extends StatefulWidget {
  const PaymentApprovalsTab({super.key, this.onPendingCount});

  /// Reports the number of pending requests after each load of the pending view.
  final ValueChanged<int>? onPendingCount;

  @override
  State<PaymentApprovalsTab> createState() => _PaymentApprovalsTabState();
}

class _PaymentApprovalsTabState extends State<PaymentApprovalsTab>
    with AutomaticKeepAliveClientMixin
    implements AccountsTabActions {
  String _view = 'pending';
  String _query = '';
  List<PaymentApproval>? _rows;
  Object? _error;
  bool _loading = false;
  String? _busy;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// GET /orders/payment-approvals?status=pending|history (refetched on every switch).
  Future<void> _load() async {
    final view = _view;
    setState(() => _loading = true);
    try {
      final rows = await AccountsRepository.of(context).paymentApprovals(view);
      if (!mounted || view != _view) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
      if (view == 'pending') widget.onPendingCount?.call(rows.length);
    } catch (e) {
      if (!mounted || view != _view) return;
      if (_rows != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted && view == _view) setState(() => _loading = false);
    }
  }

  void _setView(String v) {
    if (v == _view) return;
    setState(() {
      _view = v;
      _rows = null;
      _error = null;
    });
    _load();
  }

  /// M: the rows matching the search box.
  List<PaymentApproval> get _visible => (_rows ?? const <PaymentApproval>[]).where((r) => r.matches(_query)).toList();

  @override
  Future<void> refresh() => _load();

  /// The web exports the searched rows without a success toast.
  @override
  Future<void> export({required bool csv}) async {
    await exportAccountsRows<PaymentApproval>(
      context,
      fileBase: 'RPC_Payment_Approvals_$_view',
      csv: csv,
      rows: _visible,
      columns: [
        ('Order #', (r) => str(r.raw, const ['orderNumber'])),
        ('Customer', (r) => str(r.raw, const ['customer'])),
        ('Request', (r) => r.actionTag.$1),
        ('Previous Amount (₹)', (r) => r.action == 'edit' ? jsNum(r.previousAmount) : ''),
        ('Amount (₹)', (r) => jsNum(r.amount)),
        ('Payment Method', (r) => r.methodLabel),
        ('Reference ID', (r) => r.referenceId),
        ('Remarks', (r) => r.comments),
        ('Type', (r) => str(r.raw, const ['type'])),
        ('Recorded By', (r) => str(r.raw, const ['requestedByName'])),
        ('Recorded At', (r) => r.requestedAt == null ? '' : Fmt.dateTime(r.requestedAt!.toLocal())),
        ('Status', (r) => r.statusExportLabel),
        ('Credit Check', (r) => r.creditInsufficient ? 'FAILED — not enough credit' : ''),
        ('Proof', (r) => r.billImage),
        ('Reviewed By', (r) => str(r.raw, const ['reviewedByName'])),
        ('Rejection Reason', (r) => r.rejectionReason),
      ],
    );
  }

  Future<void> _approve(PaymentApproval r) async {
    final yes = await confirmAction(
      context,
      title: 'Approve this request?',
      message: approvalConfirmText(r),
      confirmLabel: 'Approve',
    );
    if (!yes || !mounted) return;
    final repo = AccountsRepository.of(context);
    setState(() => _busy = r.requestId);
    try {
      final msg = await repo.approve(r);
      if (mounted) showSnack(context, msg ?? 'Payment approved.');
      await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to approve payment.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _reject(PaymentApproval r) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RejectDialog(request: r),
    );
    if (reason == null || !mounted) return;
    final repo = AccountsRepository.of(context);
    setState(() => _busy = r.requestId);
    try {
      final msg = await repo.reject(r, reason);
      if (mounted) showSnack(context, msg ?? 'Payment request rejected.');
      await _load();
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to reject payment.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _openProof(PaymentApproval r) async {
    final url = r.billImage;
    if (url.isEmpty) return;
    if (r.proofIsPdf) {
      if (url.startsWith('data:')) {
        showSnack(context, 'This PDF proof is embedded and cannot be opened on this device.');
        return;
      }
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok && mounted) showSnack(context, 'Could not open the proof file.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.panel;
        return Dialog(
          clipBehavior: Clip.antiAlias,
          backgroundColor: c.bgCard,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Payment proof — ${r.orderNumber} • ${rupees(r.amount)}',
                        style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
              ),
              Flexible(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: _ProofImage(url: url, fit: BoxFit.contain),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    // t2e: isSuperAdmin || canUpdate('account-management'), pending view only.
    final canDecide = staffPermissions(context).canUpdate(ModuleKeys.accounts) && _view == 'pending';
    final top = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'pending',
                  label: Text('Waiting for Approval'),
                  icon: Icon(Icons.hourglass_top_rounded),
                ),
                ButtonSegment(value: 'history', label: Text('History'), icon: Icon(Icons.history_rounded)),
              ],
              selected: {_view},
              showSelectedIcon: false,
              onSelectionChanged: (s) => _setView(s.first),
            ),
          ),
          const SizedBox(height: 10),
          PanelSearchField(
            hint: 'Search order, customer, staff...',
            onChanged: (v) => setState(() => _query = v),
          ),
        ],
      ),
    );
    if (_rows == null && _error != null && !_loading) {
      return Column(
        children: [
          top,
          Expanded(child: MessageView.error(_error!, onRetry: _load)),
        ],
      );
    }
    final rows = _visible;
    final summary = ApprovalSummary(rows);
    return AccountsList<PaymentApproval>(
      rows: rows,
      loading: _rows == null,
      top: top,
      onRefresh: _load,
      noun: 'request',
      emptyIcon: Icons.verified_user_outlined,
      emptyTitle: _view == 'pending' ? 'No payments waiting for approval.' : 'No approved or rejected payments yet.',
      header: _view != 'pending'
          ? null
          : Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Pill('${summary.waiting} waiting • ${rupees(summary.waitingAmount)}', color: c.action),
                if (summary.failed > 0) Pill('${summary.failed} failed (needs credit)', color: c.danger),
              ],
            ),
      itemBuilder: (context, r) => _ApprovalCard(
        request: r,
        canDecide: canDecide,
        busy: _busy == r.requestId,
        onApprove: () => _approve(r),
        onReject: () => _reject(r),
        onProof: () => _openProof(r),
      ),
    );
  }
}

/// The approve confirmation (same text for order payments and credit settlements).
String approvalConfirmText(PaymentApproval r) => switch (r.action) {
  'delete' => 'The ${rupees(r.amount)} payment will be removed from order ${r.orderNumber}.',
  'edit' =>
    'The payment on order ${r.orderNumber} will change from ${rupees(r.previousAmount)} to ${rupees(r.amount)}.',
  _ => '${rupees(r.amount)} will be applied to order ${r.orderNumber}.',
};

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({
    required this.request,
    required this.canDecide,
    required this.busy,
    required this.onApprove,
    required this.onReject,
    required this.onProof,
  });

  final PaymentApproval request;
  final bool canDecide;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onProof;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = request;
    final (actionLabel, actionColor) = r.actionTag;
    final (statusLabel, statusColor) = r.statusTag;
    final amountStyle = AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.textPrimary);
    final after = r.outstandingCredit - r.amount;

    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.orderNumber.isEmpty ? '—' : r.orderNumber,
                      style: AppFonts.mono(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${r.customer.isEmpty ? '—' : r.customer}'
                      '${r.customerPhone.isEmpty ? '' : ' • ${r.customerPhone}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Pill(statusLabel, color: statusColor, dense: true),
                  if (r.isFailed) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Insufficient Credit',
                      style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: c.danger),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(actionLabel, color: actionColor, dense: true),
              if (r.isSettlement) const Pill('Credit Settlement', color: _settlementPurple, dense: true),
              // The web keeps the credit note in this tag's tooltip.
              if (r.showsCreditFailure)
                Tooltip(
                  message:
                      'Recorded without enough credit (available ${rupees(r.availableCreditAtRequest)}). '
                      'Approve only after credit is re-updated on this RFQ.',
                  child: Pill('FAILED • Not enough credit', color: c.danger, dense: true),
                ),
              if (r.releasesHeldOrders && r.status != 'approved')
                const Tooltip(
                  message: 'This order is not in Order Management until you decide on this payment',
                  child: Pill('Order on hold', color: _holdGold, dense: true),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (r.action == 'edit')
            Text.rich(
              TextSpan(
                style: amountStyle,
                children: [
                  TextSpan(
                    text: rupees(r.previousAmount),
                    style: AppFonts.panel(size: 14, color: c.textSubtle).copyWith(
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                  const TextSpan(text: ' → '),
                  TextSpan(text: rupees(r.amount)),
                ],
              ),
            )
          else
            Text(
              rupees(r.amount),
              style: r.action == 'delete'
                  ? amountStyle.copyWith(decoration: TextDecoration.lineThrough)
                  : amountStyle,
            ),
          const SizedBox(height: 2),
          Text('${r.methodLabel} • ${r.type}', style: AppFonts.panel(size: 12, color: c.textMuted)),
          if (r.referenceId.isNotEmpty) ...[
            const SizedBox(height: 2),
            SelectableText(
              'Ref: ${r.referenceId}',
              style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
            ),
          ],
          const SizedBox(height: 10),
          AccountsAmountStrip(
            r.isSettlement
                ? [
                    ('CREDIT LIMIT', rupees(r.creditLimit), null),
                    ('OUTSTANDING', rupees(r.outstandingCredit), c.action),
                    if (r.status == 'pending') ('AFTER APPROVAL', rupees(after < 0 ? 0 : after), c.success),
                  ]
                : [
                    ('TOTAL', rupees(r.orderTotal), null),
                    ('PAID', rupees(r.orderPaid), c.success),
                    ('BALANCE', rupees(r.orderBalance), c.action),
                  ],
          ),
          const SizedBox(height: 10),
          MetaLine(
            Icons.person_outline_rounded,
            '${r.requestedBy} • ${r.requestedAt == null ? '—' : Fmt.dateTime(r.requestedAt!.toLocal())}',
          ),
          if (r.comments.isNotEmpty) ...[
            const SizedBox(height: 4),
            MetaLine(Icons.notes_rounded, 'Remarks: ${r.comments}'),
          ],
          if (r.status != 'pending' && r.status != 'failed') ...[
            const SizedBox(height: 4),
            MetaLine(
              Icons.verified_outlined,
              '${r.reviewedBy}'
              '${r.reviewedAt == null ? '' : ' • ${DateFormat('dd MMM, hh:mm a').format(r.reviewedAt!.toLocal())}'}',
            ),
            if (r.rejectionReason.isNotEmpty) ...[
              const SizedBox(height: 4),
              MetaLine(Icons.info_outline_rounded, 'Reason: ${r.rejectionReason}', color: c.danger),
            ],
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Text('Proof', style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted)),
              const SizedBox(width: 10),
              if (r.billImage.isEmpty)
                Text('—', style: AppFonts.panel(size: 13, color: c.textSubtle))
              else if (r.proofIsPdf)
                OutlinedButton.icon(
                  onPressed: onProof,
                  icon: const Icon(Icons.attach_file_rounded, size: 18),
                  label: const Text('View PDF'),
                )
              else
                InkWell(
                  onTap: onProof,
                  borderRadius: BorderRadius.circular(8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(width: 64, height: 48, child: _ProofImage(url: r.billImage)),
                  ),
                ),
            ],
          ),
          if (canDecide) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                    onPressed: busy ? null : onReject,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Tooltip(
                    message: r.isFailed
                        ? 'Payment is marked Failed due to insufficient credit. Re-update the credit limit on this '
                              'RFQ first to change status to Waiting.'
                        : '',
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: c.success),
                      onPressed: busy || r.isFailed ? null : onApprove,
                      icon: busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Approve'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Network image, or an inline `data:image/...;base64,` proof.
class _ProofImage extends StatelessWidget {
  const _ProofImage({required this.url, this.fit = BoxFit.cover});
  final String url;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (url.startsWith('data:image')) {
      try {
        return Image.memory(base64Decode(url.substring(url.indexOf(',') + 1)), fit: fit);
      } catch (_) {
        return const Icon(Icons.broken_image_outlined);
      }
    }
    return AppNetworkImage(url, fit: fit);
  }
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog({required this.request});
  final PaymentApproval request;

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = widget.request;
    return AlertDialog(
      title: const Text('Reject payment'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${rupees(r.amount)} ${r.isSettlement ? 'credit settlement for' : 'on order'} '
            '${r.isSettlement ? r.customer : r.orderNumber} recorded by '
            '${str(r.raw, const ['requestedByName'], 'staff')} will not be applied.',
            style: AppFonts.panel(size: 14, height: 1.45, color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _reason,
            label: 'Reason (optional, shown to the staff member)',
            maxLines: 3,
            maxLength: 300,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: () => Navigator.pop(context, _reason.text.trim()),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}
