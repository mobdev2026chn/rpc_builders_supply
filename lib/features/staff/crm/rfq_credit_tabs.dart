import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_repository.dart';
import 'crm_records_widgets.dart';
import 'customer_detail_screen.dart';

// Customer RFQ → "Credit" and "Settle Credit" tabs (CustomerRFQ page), both
// fed by GET /rfqs/credit-transactions (`customerId` when one customer is
// picked, `search`): the credit ledger with its customer and status filters,
// and the customers with credit to settle.

const _purple = Color(0xFF9333EA);

/// The Credit tab's filters, kept by the RFQ screen so they survive switching
/// between tabs. [customerId] and [searchParam] are the query the web sends.
class CreditLedgerFilters {
  final customers = <String>{};
  final search = TextEditingController();
  final statuses = <String>{};

  /// 'order-payments' (Order Payment Details) or 'credit-updates'.
  String view = 'order-payments';
  int page = 1;

  bool get active => customers.isNotEmpty || search.text.trim().isNotEmpty || statuses.isNotEmpty;

  /// `customerId` sent to the server: only when exactly one customer is picked.
  String? get customerId => customers.length == 1 ? customers.first : null;
  String? get searchParam => search.text.isEmpty ? null : search.text;

  void reset() {
    customers.clear();
    search.clear();
    statuses.clear();
    page = 1;
  }

  void dispose() => search.dispose();
}

/// "Credit" with the badge count: the server's transaction count, else the
/// RFQs in credit alert.
String creditTabLabel(Json? data, {int alerts = 0}) {
  final count = data == null ? 0 : numOr(data, const ['count']);
  final n = count > 0 ? count : alerts;
  return n > 0 ? 'Credit (${Fmt.number(n)})' : 'Credit';
}

/// Customers with outstanding credit (the Settle Credit rows).
List<Json> settleCustomers(Json? data) => [
  for (final x in asJsonList(data?['customers']))
    if (numOr(x, const ['usedCredit']) > 0) x,
];

String settleTabLabel(Json? data) => 'Settle Credit (${settleCustomers(data).length})';

/// The ledger rows left by the customer (more than one picked) and status
/// filters; the server already applied `search` and a single `customerId`.
List<Json> creditLedgerRows(Json? data, CreditLedgerFilters f) => [
  for (final t in asJsonList(data?['transactions']))
    if (!(f.customers.length > 1 && !f.customers.contains(str(t, const ['customerId']))) &&
        !(f.statuses.isNotEmpty && !f.statuses.contains(str(t, const ['paymentStatus']).toLowerCase().trim())))
      t,
];

/// A ledger row or customer id as the web matches them.
String _customerKey(Json x) => str(x, const ['customerId', '_id']);

/// Rows tied to an order go under "Order Payment Details", the rest under
/// "Credit Updated".
bool isOrderPaymentRow(Json t) {
  final number = str(t, const ['orderNumber']).trim();
  return str(t, const ['orderId']).trim().isNotEmpty || (number.isNotEmpty && number != '—');
}

String _rupees(Object? value) => Fmt.inr(value is num ? value : num.tryParse('$value') ?? 0);

/// A customer whose credit is in alert: flagged by the server, or at or below
/// the alert threshold.
bool _inAlert(Json c) {
  final status = str(c, const ['creditStatus']);
  final limit = numOr(c, const ['creditLimit']);
  return status == 'Alert' ||
      status == 'Exceeded' ||
      (limit > 0 && numOr(c, const ['availableCredit']) <= numOr(c, const ['creditAlertThreshold']));
}

/// The order payment modal saves only with payments create / update.
bool _canRecordPayments(BuildContext context) {
  final p = staffPermissions(context, listen: false);
  return p.canCreate(ModuleKeys.payments, 'payments') || p.canUpdate(ModuleKeys.payments, 'payments');
}

/// POST /rfqs/notify-superadmin-credit for a ledger row or a customer.
Future<void> _notifySuperAdmin(BuildContext context, Json e) async {
  final name = str(e, const ['customerName', 'name'], 'Customer');
  final staff = context.read<AuthController>().user?.fullName ?? '';
  await crmRun(
    context,
    () => CrmRecordsRepository.of(context).notifySuperAdminCredit({
      'customerName': name,
      'customerId': str(e, const ['customerId', '_id']),
      'orderNumber': str(e, const ['orderNumber']),
      'rfqNumber': str(e, const ['rfqNumber']),
      'paymentAmount': numOr(e, const ['amount', 'usedCredit']),
      'currentCreditBalance': e['updatedBalance'] == null
          ? numOr(e, const ['availableCredit'])
          : numOr(e, const ['updatedBalance']),
      'availableCredit': ?numOrNull(e, const ['availableCredit']),
      'creditLimit': numOrNull(asJson(e['creditTerms']), const ['creditLimit']) ?? numOr(e, const ['creditLimit']),
      'notes':
          'Credit notification flagged directly from Customer RFQ Credit Ledger by ${staff.isEmpty ? 'Staff' : staff}.',
    }),
    success: 'Notification sent to SuperAdmin for $name!',
  );
}

Future<void> _openReceipt(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) showSnack(context, 'Could not open the receipt.');
}

/// A small coloured label (the web's table tags).
class _Tag extends StatelessWidget {
  const _Tag(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Pill(label, color: color, dense: true);
}

/// "1-10 of 42 …" with ‹ › (the web table pagination, 10 rows a page).
class RfqPager extends StatelessWidget {
  const RfqPager({
    super.key,
    required this.total,
    required this.page,
    required this.onPage,
    required this.summary,
    this.size = 10,
  });
  final int total;
  final int page;
  final ValueChanged<int> onPage;
  final String summary;
  final int size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final pages = rfqPageCount(total, size);
    return Row(
      children: [
        Expanded(child: Text(summary, style: AppFonts.panel(size: 12.5, color: c.textMuted))),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: page > 1 ? () => onPage(page - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text('$page / $pages', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: page < pages ? () => onPage(page + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

int rfqPageCount(int total, [int size = 10]) => total <= 0 ? 1 : (total + size - 1) ~/ size;

/// The rows of 1-based [page] (clamped).
List<T> rfqPageSlice<T>(List<T> all, int page, [int size = 10]) {
  final p = page.clamp(1, rfqPageCount(all.length, size));
  final start = (p - 1) * size;
  return all.sublist(start.clamp(0, all.length), (start + size).clamp(0, all.length));
}

/// "Showing 1-10 of 42 order payments" (the ledger's showTotal).
String rfqRangeText(int total, int page, String noun, {String prefix = 'Showing ', int size = 10}) {
  if (total <= 0) return '${prefix}0 of 0 $noun';
  final p = page.clamp(1, rfqPageCount(total, size));
  final end = (p * size).clamp(0, total);
  return '$prefix${(p - 1) * size + 1}-$end of $total $noun';
}

// ─── Credit ─────────────────────────────────────────────────────────────────

class RfqCreditLedger extends StatefulWidget {
  const RfqCreditLedger({
    super.key,
    required this.data,
    required this.error,
    required this.filters,
    required this.header,
    required this.onRefresh,
    this.onQuery,
    this.orders,
  });

  final Json? data;
  final Object? error;
  final CreditLedgerFilters filters;
  final Widget? header;

  /// "Refresh": the ledger, the RFQs and the customers.
  final Future<void> Function() onRefresh;

  /// Refetches the ledger with the filters' `customerId` / `search`.
  final Future<void> Function()? onQuery;

  /// Orders, to open a row's order for "Update Payment Status".
  final List<OrderRecord>? orders;

  @override
  State<RfqCreditLedger> createState() => _RfqCreditLedgerState();
}

class _RfqCreditLedgerState extends State<RfqCreditLedger> {
  CreditLedgerFilters get _f => widget.filters;
  Timer? _debounce;

  List<Json> get _customers => asJsonList(widget.data?['customers']);

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _query() async => (widget.onQuery ?? widget.onRefresh)();

  void _searchChanged() {
    setState(() => _f.page = 1);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _query);
  }

  Future<void> _pickCustomers() async {
    final picked = await showPanelSheet<Set<String>>(
      context,
      title: 'Credit Customers',
      builder: (ctx) => _MultiPick(
        initial: _f.customers,
        options: [
          for (final c in _customers)
            (
              _customerKey(c),
              str(c, const ['name']),
              '(${str(c, const ['customerId', 'phone'], 'Customer')}) - Avail: ${_rupees(numOr(c, const ['availableCredit']))}',
            ),
        ],
        searchable: _customers.length > 8,
      ),
    );
    if (picked == null) return;
    final before = _f.customerId;
    setState(() {
      _f.customers
        ..clear()
        ..addAll(picked);
      _f.page = 1;
    });
    if (_f.customerId != before) _query();
  }

  Future<void> _pickStatuses() async {
    final picked = await showPanelSheet<Set<String>>(
      context,
      title: 'Payment Status',
      builder: (ctx) => _MultiPick(
        initial: _f.statuses,
        options: const [('paid', 'Paid', ''), ('partial', 'Partial', ''), ('pending', 'Pending', '')],
      ),
    );
    if (picked == null) return;
    setState(() {
      _f.statuses
        ..clear()
        ..addAll(picked);
      _f.page = 1;
    });
  }

  void _reset() {
    final query = _f.customerId != null || _f.searchParam != null;
    setState(_f.reset);
    if (query) _query();
  }

  /// The row's order payment, or the customer's payments when it has no order.
  Future<void> _updatePayment(Json t) async {
    final ref = str(t, const ['orderId']);
    final number = str(t, const ['orderNumber']);
    final order = (widget.orders ?? const <OrderRecord>[])
        .where(
          (o) =>
              (ref.isNotEmpty && (o.id == ref || o.number == ref)) ||
              (number.isNotEmpty && number != '—' && o.number == number),
        )
        .firstOrNull;
    final orderId = order?.id ?? (RegExp(r'^[a-f0-9]{24}$').hasMatch(ref) ? ref : null);
    final customer = str(t, const ['customerId']);
    if (orderId != null) {
      await context.push('/staff/payments/order/$orderId');
    } else if (customer.isNotEmpty) {
      await context.push('/staff/customers/$customer?pay=1');
    } else {
      showSnack(context, 'This entry has no order or customer to update.');
      return;
    }
    widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data == null) {
      if (widget.error != null) return MessageView.error(widget.error!, onRetry: widget.onRefresh);
      return const LoadingView();
    }
    final c = context.panel;
    final rows = creditLedgerRows(data, _f);
    final orderRows = rows.where(isOrderPaymentRow).toList();
    final updateRows = rows.where((t) => !isOrderPaymentRow(t)).toList();
    final orders = _f.view == 'order-payments';
    final shown = orders ? orderRows : updateRows;
    final page = _f.page.clamp(1, rfqPageCount(shown.length));
    final selected = _f.customers.length == 1
        ? _customers.where((x) => str(x, const ['customerId']) == _f.customers.first || str(x, const ['_id']) == _f.customers.first).firstOrNull
        : null;
    final noun = orders ? 'order payments' : 'credit updates';

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
        children: [
          if (widget.header != null) ...[widget.header!, const SizedBox(height: 10)],
          _filtersCard(context),
          if (selected != null) ...[const SizedBox(height: 10), _CustomerSummary(customer: selected)],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (key, label) in [
                ('order-payments', 'Order Payment Details (${orderRows.length})'),
                ('credit-updates', 'Credit Updated (${updateRows.length})'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _f.view == key,
                  showCheckmark: false,
                  selectedColor: c.actionSoft,
                  side: BorderSide(color: _f.view == key ? c.actionBorder : c.border),
                  labelStyle: AppFonts.panel(
                    size: 12.5,
                    weight: _f.view == key ? FontWeight.w700 : FontWeight.w500,
                    color: _f.view == key ? c.action : c.textSecondary,
                  ),
                  onSelected: (_) => setState(() {
                    _f.view = key;
                    _f.page = 1;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            TabMessage(
              icon: Icons.receipt_long_outlined,
              title: orders ? 'No order payment details found.' : 'No customer credit updates found.',
            )
          else ...[
            for (final t in rfqPageSlice(shown, page)) ...[
              _LedgerCard(
                row: t,
                showReference: orders,
                onUpdate: () => _updatePayment(t),
                onNotify: () => _notifySuperAdmin(context, t),
              ),
              const SizedBox(height: 8),
            ],
            RfqPager(
              total: shown.length,
              page: page,
              summary: rfqRangeText(shown.length, page, noun),
              onPage: (p) => setState(() => _f.page = p),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filtersCard(BuildContext context) {
    final names = {for (final x in _customers) _customerKey(x): str(x, const ['name'], 'Customer')};
    final customerLabel = switch (_f.customers.length) {
      0 => 'All Credit Customers',
      1 => names[_f.customers.first] ?? '1 customer',
      final n => '$n customers',
    };
    final statusLabel = _f.statuses.isEmpty
        ? 'All Status'
        : [
            for (final s in ['paid', 'partial', 'pending'])
              if (_f.statuses.contains(s)) Fmt.label(s),
          ].join(', ');
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _f.search,
            textInputAction: TextInputAction.search,
            onChanged: (_) => _searchChanged(),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search order #, RFQ #, customer, notes...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _f.search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      onPressed: () {
                        _f.search.clear();
                        _searchChanged();
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _FilterButton(
                  icon: Icons.people_alt_outlined,
                  label: customerLabel,
                  active: _f.customers.isNotEmpty,
                  onTap: _pickCustomers,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _FilterButton(
                  icon: Icons.filter_list_rounded,
                  label: statusLabel,
                  active: _f.statuses.isNotEmpty,
                  onTap: _pickStatuses,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _f.active ? _reset : null,
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Reset'),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.icon, required this.label, required this.active, required this.onTap});
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 42),
        foregroundColor: active ? c.action : c.textSecondary,
        side: BorderSide(color: active ? c.actionBorder : c.border),
        backgroundColor: active ? c.actionSoft : null,
      ),
      child: Row(
        children: [
          Icon(icon, size: 17),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 12.5, weight: active ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
          const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
        ],
      ),
    );
  }
}

/// A checklist sheet; pops the chosen values (null when dismissed).
class _MultiPick extends StatefulWidget {
  const _MultiPick({required this.initial, required this.options, this.searchable = false});

  final Set<String> initial;

  /// (value, title, subtitle).
  final List<(String, String, String)> options;
  final bool searchable;

  @override
  State<_MultiPick> createState() => _MultiPickState();
}

class _MultiPickState extends State<_MultiPick> {
  late final Set<String> _picked = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final o in widget.options)
        if (q.isEmpty || '${o.$2} ${o.$3}'.toLowerCase().contains(q)) o,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.searchable)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Search',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        if (widget.options.isEmpty)
          const TabMessage(icon: Icons.people_outline_rounded, title: 'No credit customers yet')
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final (value, title, subtitle) in shown)
                  CheckboxListTile(
                    value: _picked.contains(value),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: c.action,
                    title: Text(
                      title,
                      style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    subtitle: subtitle.isEmpty
                        ? null
                        : Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                    onChanged: (on) => setState(() => on == true ? _picked.add(value) : _picked.remove(value)),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => setState(_picked.clear), child: const Text('Clear')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(onPressed: () => Navigator.pop(context, _picked), child: const Text('Apply')),
            ),
          ],
        ),
      ],
    );
  }
}

/// The chosen customer's credit position, with "Notify SuperAdmin".
class _CustomerSummary extends StatelessWidget {
  const _CustomerSummary({required this.customer});
  final Json customer;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final alert = _inAlert(customer);
    final available = numOr(customer, const ['availableCredit']);
    final due = dateOrNull(customer, const ['creditDueDate']);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: alert ? c.actionLight : c.bgCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: alert ? c.actionBorder : c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  str(customer, const ['name']),
                  style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ),
              _Tag(str(customer, const ['creditStatus'], alert ? 'Alert' : 'Normal'), alert ? c.danger : c.success),
            ],
          ),
          Text(
            '${str(customer, const ['phone'])} • ID: ${str(customer, const ['customerId'])}',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 6),
          AmountRow('Credit Limit', _rupees(numOr(customer, const ['creditLimit']))),
          AmountRow('Used', _rupees(numOr(customer, const ['usedCredit'])), color: c.action),
          AmountRow('Available', _rupees(available), color: available <= 0 ? c.danger : c.success),
          if (due != null) AmountRow('Due Date', Fmt.date(due)),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () => _notifySuperAdmin(context, customer),
              icon: const Icon(Icons.notification_important_outlined, size: 18),
              label: const Text('Notify SuperAdmin'),
            ),
          ),
        ],
      ),
    );
  }
}

/// One ledger entry (a row of the web's credit table).
class _LedgerCard extends StatelessWidget {
  const _LedgerCard({required this.row, required this.showReference, required this.onUpdate, required this.onNotify});

  final Json row;
  final bool showReference;
  final VoidCallback onUpdate;
  final VoidCallback onNotify;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final t = row;
    final type = str(t, const ['type'], 'Credit Payment');
    final method = str(t, const ['paymentMode'], 'Credit');
    final status = str(t, const ['paymentStatus'], 'partial');
    final s = status.toLowerCase();
    final updated = numOr(t, const ['updatedBalance']);
    final order = str(t, const ['orderNumber']);
    final rfq = str(t, const ['rfqNumber']);
    final receipt = str(t, const ['billImage', 'receiptImage']);
    final date = dateOrNull(t, const ['date']);
    final time = str(t, const ['time']);
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        str(t, const ['customerName'], 'Customer'),
                        style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _rupees(numOr(t, const ['amount'])),
                      style: AppFonts.panel(size: 14.5, weight: FontWeight.w800, color: c.textPrimary),
                    ),
                  ],
                ),
                Text(
                  str(t, const ['customerPhone', 'customerId'], '—'),
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                if (showReference && ((order.isNotEmpty && order != '—') || rfq.isNotEmpty)) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (order.isNotEmpty && order != '—')
                        InkWell(
                          onTap: onUpdate,
                          child: Text(
                            order,
                            style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.info),
                          ),
                        ),
                      if (rfq.isNotEmpty) Text('RFQ: $rfq', style: AppFonts.panel(size: 12, color: c.textMuted)),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _Tag(type, type.toLowerCase().contains('order') ? _purple : c.action),
                    _Tag(method, method.toLowerCase().contains('credit') ? c.action : c.info),
                    _Tag(status.toUpperCase(), s == 'paid' ? c.success : (s == 'partial' ? c.action : c.danger)),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Prev ${_rupees(numOr(t, const ['previousBalance']))}',
                      style: AppFonts.panel(size: 12, color: c.textMuted),
                    ),
                    Icon(Icons.arrow_forward_rounded, size: 13, color: c.textSubtle),
                    Text(
                      'Updated ${_rupees(updated)}',
                      style: AppFonts.panel(
                        size: 12,
                        weight: FontWeight.w700,
                        color: updated <= 0 ? c.success : c.action,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [if (date != null) Fmt.date(date) else '—', time].where((x) => x.isNotEmpty).join(' · '),
                  style: AppFonts.panel(size: 11.5, color: c.textSubtle),
                ),
              ],
            ),
          ),
          Column(
            children: [
              crmMenu(context, [
                CrmMenuItem('Update Payment Status', Icons.payments_outlined, onUpdate),
                CrmMenuItem('Send Notification to SuperAdmin', Icons.notification_important_outlined, onNotify),
              ]),
              if (receipt.isNotEmpty)
                IconButton(
                  tooltip: 'Receipt',
                  onPressed: () => _openReceipt(context, receipt),
                  icon: Icon(Icons.receipt_long_outlined, color: c.info),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Settle Credit ──────────────────────────────────────────────────────────

class RfqSettleCredit extends StatefulWidget {
  const RfqSettleCredit({
    super.key,
    required this.data,
    required this.error,
    required this.header,
    required this.onRefresh,
  });

  final Json? data;
  final Object? error;
  final Widget? header;
  final Future<void> Function() onRefresh;

  @override
  State<RfqSettleCredit> createState() => _RfqSettleCreditState();
}

class _RfqSettleCreditState extends State<RfqSettleCredit> {
  int _page = 1;

  Future<void> _record(BuildContext context, Json x) async {
    final used = numOr(x, const ['usedCredit']);
    final waiting = numOr(x, const ['pendingSettlementAmount']);
    final left = used - waiting;
    if (used <= 0) return showSnack(context, 'This customer has no outstanding credit to settle.');
    if (left <= 0) return showSnack(context, 'The full outstanding credit is already waiting for Accounts approval.');
    final customer = CustomerRecord({
      '_id': str(x, const ['_id']),
      'customerId': str(x, const ['customerId']),
      'name': str(x, const ['name'], 'Customer'),
      'mobile': str(x, const ['phone', 'mobile']),
      'creditLimit': numOr(x, const ['creditLimit']),
      'usedCredit': left,
      'availableCredit': numOr(x, const ['availableCredit']),
    });
    final done = await showCustomerPaymentSheet(
      context,
      customer: customer,
      orders: const [],
      canPayOrders: false,
      settleOnly: true,
    );
    if (done == true) widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    if (data == null) {
      if (widget.error != null) return MessageView.error(widget.error!, onRetry: widget.onRefresh);
      return const LoadingView();
    }
    final c = context.panel;
    final canPay = _canRecordPayments(context);
    final rows = settleCustomers(data);
    final page = _page.clamp(1, rfqPageCount(rows.length));
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
        children: [
          if (widget.header != null) ...[widget.header!, const SizedBox(height: 10)],
          if (rows.isEmpty)
            const TabMessage(icon: Icons.verified_outlined, title: 'No customers have outstanding credit to settle.'),
          for (final x in rfqPageSlice(rows, page)) ...[
            Builder(
              builder: (context) {
                final used = numOr(x, const ['usedCredit']);
                final waiting = numOr(x, const ['pendingSettlementAmount']);
                final fullyWaiting = used - waiting <= 0;
                return PanelCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        str(x, const ['name'], 'Customer'),
                        style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      Text(
                        '${str(x, const ['phone'], '—')}${str(x, const ['customerId']).isEmpty ? '' : ' • ${str(x, const ['customerId'])}'}',
                        style: AppFonts.panel(size: 12, color: c.textMuted),
                      ),
                      const SizedBox(height: 6),
                      AmountRow('Credit Limit', _rupees(numOr(x, const ['creditLimit']))),
                      AmountRow('Outstanding Credit', _rupees(used), color: c.action),
                      AmountRow('Available Credit', _rupees(numOr(x, const ['availableCredit']))),
                      AmountRow('Due Date', Fmt.date(dateOrNull(x, const ['creditDueDate']))),
                      if (waiting > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Tooltip(
                            message:
                                'Recorded settlement is waiting in Accounts → Payment Approvals. Outstanding credit updates after approval.',
                            child: Pill('Waiting for Accounts • ${_rupees(waiting)}', color: c.warning, dense: true),
                          ),
                        ),
                      if (canPay || fullyWaiting) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: c.action),
                            onPressed: fullyWaiting ? null : () => _record(context, x),
                            icon: Icon(fullyWaiting ? Icons.schedule_rounded : Icons.payments_outlined, size: 18),
                            label: Text(fullyWaiting ? 'Waiting Approval' : 'Record Payment'),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
          ],
          if (rows.length > 10)
            RfqPager(
              total: rows.length,
              page: page,
              summary: rfqRangeText(rows.length, page, 'customers', prefix: ''),
              onPage: (p) => setState(() => _page = p),
            ),
        ],
      ),
    );
  }
}
