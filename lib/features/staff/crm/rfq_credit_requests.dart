import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'rfq_credit_tabs.dart';
import 'rfq_detail_screen.dart' show rfqSourceColor, rfqSourceLabel;
import 'rfq_sheets.dart';
import 'rfq_web_logic.dart';

// Credit Requests (super admin) — the live web modal `oQe`: Pending /
// Approved / Rejected RFQ credit requests and the Expired credits (GET
// /rfqs/credit-expired), one search box, 8 rows a page.

class RfqCreditRequestsScreen extends StatefulWidget {
  const RfqCreditRequestsScreen({super.key});

  @override
  State<RfqCreditRequestsScreen> createState() => _RfqCreditRequestsScreenState();
}

class _RfqCreditRequestsScreenState extends State<RfqCreditRequestsScreen> {
  static const _tabs = ['pending', 'approved', 'declined', 'expired'];
  String _tab = 'pending';
  String _query = '';
  int _page = 1;
  List<RfqRecord>? _rfqs;
  List<Json> _customers = const [];
  List<Json> _orders = const [];
  List<Json>? _expired;
  Object? _error;
  String? _releasing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = CrmRecordsRepository.of(context);
    final customers = loadRfqCustomers(context);
    final orders = loadRfqOrders(context);
    final expired = repo.expiredCredits().then<List<Json>?>((v) => v, onError: (_) => null);
    try {
      final rfqs = await repo.rfqs();
      _customers = await customers;
      _orders = await orders;
      final rows = rfqWebRows([for (final r in rfqs) r.raw], orders: _orders, customers: _customers);
      final exp = await expired;
      if (!mounted) return;
      setState(() {
        _rfqs = rows;
        _expired = exp ?? _expired ?? const [];
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rfqs == null) {
        setState(() => _error = e);
      } else {
        showCrmError(context, e);
      }
    }
  }

  Future<void> _review(RfqRecord r) async {
    final ok = await showRfqReviewCreditSheet(context, r, customers: _customers, orders: _orders);
    if (ok == true) _load();
  }

  Future<void> _reject(RfqRecord r) async {
    final reason = await promptText(
      context,
      title: 'Reject this credit request?',
      label: 'Reason (optional)',
      required: false,
      confirmLabel: 'Reject',
    );
    if (reason == null || !mounted) return;
    final ok = await crmRun(
      context,
      () => CrmRecordsRepository.of(context).resolveCreditApproval(
        r.id,
        accept: false,
        remarks: reason.trim().isEmpty ? 'Rejected by SuperAdmin' : reason.trim(),
      ),
      success: 'Credit request for RFQ #${str(r.raw, const ['rfqNumber'])} rejected.',
    );
    if (ok) _load();
  }

  Future<void> _view(RfqRecord r) async {
    await context.push('/staff/rfqs/${r.id}', extra: r);
    _load();
  }

  Future<void> _release(Json e) async {
    final name = str(e, const ['name']);
    final ok = await confirmAction(
      context,
      title: 'Release $name?',
      message:
          'They can place orders again. A new ${Fmt.number(numOr(e, const ['creditDays']) > 0 ? numOr(e, const ['creditDays']) : 30)}-day credit period starts today.',
      confirmLabel: 'Release',
    );
    if (!ok || !mounted) return;
    setState(() => _releasing = str(e, const ['partyId']));
    String msg = '';
    final done = await crmRun(context, () async {
      msg = await CrmRecordsRepository.of(
        context,
      ).releaseCredit(str(e, const ['partyType']), str(e, const ['partyId']));
    });
    if (!mounted) return;
    setState(() => _releasing = null);
    if (done) {
      showSnack(context, msg == 'Credit released.' ? '$name released — orders can be placed again.' : msg);
      _load();
    }
  }

  String _label(String tab) {
    final rfqs = _rfqs ?? const <RfqRecord>[];
    return switch (tab) {
      'expired' => 'Expired (${(_expired ?? const []).length})',
      _ => '${rfqCreditStatusLabels[tab]} (${rfqCreditRequestCount(rfqs, tab)})',
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    if (!p.isSuperAdmin) {
      return Scaffold(
        appBar: AppBar(title: const LiveTitle(Text('Credit Requests')), flexibleSpace: const AppBarSkyline()),
        body: const MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'Super admin only',
          message: 'Only a super admin reviews credit requests.',
        ),
      );
    }
    final c = context.panel;
    Widget body;
    if (_rfqs == null) {
      body = _error != null ? MessageView.error(_error!, onRetry: _load) : const LoadingView();
    } else {
      final expired = _tab == 'expired';
      final rows = expired
          ? rfqExpiredCredits(_expired ?? const [], _query)
          : rfqCreditRequests(_rfqs!, _tab, _query);
      final page = _page.clamp(1, rfqPageCount(rows.length, 8));
      final start = (page - 1) * 8;
      final shown = rows.sublist(start.clamp(0, rows.length), (start + 8).clamp(0, rows.length));
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 32),
          children: [
            if (expired)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Customers / companies whose credit period has passed with credit still unpaid. They cannot place '
                  'orders until the credit is settled or you release them.',
                  style: AppFonts.panel(size: 12, color: c.textMuted, height: 1.4),
                ),
              ),
            if (rows.isEmpty)
              TabMessage(
                icon: expired ? Icons.event_available_outlined : Icons.credit_score_outlined,
                title: switch (_tab) {
                  'expired' => 'No expired credit — everyone is within their credit period.',
                  'pending' => 'No credit requests waiting for approval.',
                  _ => 'No ${rfqCreditStatusLabels[_tab]!.toLowerCase()} credit requests.',
                },
              ),
            for (final row in shown) ...[
              if (expired) _expiredCard(context, row as Json) else _requestCard(context, row as RfqRecord),
              const SizedBox(height: 8),
            ],
            if (rows.length > 8)
              RfqPager(
                total: rows.length,
                page: page,
                size: 8,
                summary: rfqRangeText(rows.length, page, 'items', prefix: '', size: 8),
                onPage: (v) => setState(() => _page = v),
              ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const LiveTitle(Text('Credit Requests')),
flexibleSpace: const AppBarSkyline(),
        actions: [IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: Column(
        children: [
          ChipFilterBar(
            options: _tabs,
            selected: _tab,
            labelOf: _label,
            onSelected: (t) => setState(() {
              _tab = t;
              _page = 1;
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: PanelSearchField(
              hint: 'Search RFQ, customer, staff...',
              onChanged: (v) => setState(() {
                _query = v;
                _page = 1;
              }),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _requestCard(BuildContext context, RfqRecord r) {
    final c = context.panel;
    final t = r.raw;
    final req = r.creditRequest;
    final dec = r.creditDecision;
    final status = r.creditApprovalStatus;
    final source = r.computedSource;
    final small = AppFonts.panel(size: 12, color: c.textSecondary);
    final requested = numOr(req, const ['requestedCreditLimit']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => _view(r),
                  child: Text(
                    str(t, const ['rfqNumber'], '—'),
                    style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: const Color(0xFFEA580C)),
                  ),
                ),
              ),
              Pill(
                rfqCreditStatusLabels[status] ?? status,
                color: switch (status) {
                  'approved' => c.success,
                  'declined' => c.danger,
                  _ => c.action,
                },
                dense: true,
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                str(t, const ['customerName', 'companyName'], '—'),
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
              ),
              Pill(rfqSourceLabel(source), color: rfqSourceColor(context, source), dense: true),
            ],
          ),
          const SizedBox(height: 6),
          if (requested > 0)
            Text(
              'Limit requested: ${rfqRupees(requested)}'
              '${numOr(req, const ['requestedCreditDays']) > 0 ? ' for ${Fmt.number(numOr(req, const ['requestedCreditDays']))} days' : ''}'
              '${numOr(req, const ['currentCreditLimit']) > 0 ? ' (now ${rfqRupees(req['currentCreditLimit'])})' : ''}',
              style: small.copyWith(color: const Color(0xFF2563EB), fontWeight: FontWeight.w600),
            ),
          Text('RFQ value: ${rfqRupees(rfqValue(t))}', style: small),
          Text('Outstanding: ${rfqRupees(req['totalOutstanding'])}', style: small),
          Text('Available credit: ${rfqRupees(req['availableCredit'])}', style: small),
          const SizedBox(height: 6),
          Text(
            '${str(req, const ['requestedBy'], 'Staff')} · '
            '${dateOrNull(req, const ['requestedAt']) == null ? '—' : Fmt.dateTime(dateOrNull(req, const ['requestedAt']))}',
            style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
          ),
          if (str(req, const ['notes']).isNotEmpty) Text(str(req, const ['notes']), style: small),
          if (status != 'pending') ...[
            const SizedBox(height: 6),
            Text(
              '${str(dec, const ['resolvedBy'], 'SuperAdmin')}'
              '${dateOrNull(dec, const ['resolvedAt']) == null ? '' : ' • ${DateFormat('dd MMM, hh:mm a').format(dateOrNull(dec, const ['resolvedAt'])!)}'}',
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
            if (status == 'approved' && numOr(dec, const ['creditGranted']) != 0)
              Text('Credit granted: ${rfqRupees(dec['creditGranted'])}', style: small),
            if (str(dec, const ['remarks']).isNotEmpty) Text('Remarks: ${str(dec, const ['remarks'])}', style: small),
          ],
          const SizedBox(height: 8),
          if (status == 'pending')
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: c.success),
                    onPressed: () => _review(r),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Review & Approve'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                  onPressed: () => _reject(r),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Reject'),
                ),
              ],
            )
          else
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _view(r),
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('View RFQ'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _expiredCard(BuildContext context, Json e) {
    final c = context.panel;
    final company = str(e, const ['partyType']) == 'company';
    final small = AppFonts.panel(size: 12, color: c.textSecondary);
    final overdue = numOr(e, const ['daysOverdue']);
    final released = dateOrNull(e, const ['lastReleasedAt']);
    final busy = _releasing == str(e, const ['partyId']);
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                str(e, const ['name'], '—'),
                style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
              Pill(company ? 'Company' : 'Customer', color: company ? const Color(0xFF9333EA) : c.info, dense: true),
            ],
          ),
          Text(
            '${str(e, const ['code'])}'
            '${str(e, const ['phone']).isEmpty ? '' : ' · ${str(e, const ['phone'])}'}'
            '${str(e, const ['assignedTo']).isEmpty ? '' : ' · Staff: ${str(e, const ['assignedTo'])}'}',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Unpaid: '),
                TextSpan(
                  text: rfqRupees(e['usedCredit']),
                  style: TextStyle(fontWeight: FontWeight.w700, color: c.danger),
                ),
                const TextSpan(text: '   Limit: '),
                TextSpan(text: rfqRupees(e['creditLimit']), style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            style: small,
          ),
          Text(
            'Due: ${Fmt.date(dateOrNull(e, const ['creditDueDate']))}'
            '${numOr(e, const ['creditDays']) > 0 ? ' (${Fmt.number(numOr(e, const ['creditDays']))} days)' : ''}',
            style: small,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Pill('${Fmt.number(overdue)} day${overdue == 1 ? '' : 's'} overdue', color: c.danger, dense: true),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.success),
                onPressed: busy ? null : () => _release(e),
                child: Text(busy ? 'Releasing…' : 'Release'),
              ),
            ],
          ),
          if (released != null) Text('Last released ${Fmt.date(released)}', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
        ],
      ),
    );
  }
}
