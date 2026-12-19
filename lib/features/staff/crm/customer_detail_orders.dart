import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_records_models.dart';
import 'crm_records_widgets.dart';
import 'customer_detail_logic.dart';
import 'order_quotation_sheet.dart';

// Customer detail "Orders & RFQs" tab — the web's three inner tabs: Customer
// RFQs (pages of 5, "View" opens the quotation request details), Current
// Orders (pages of 5) and Order History (pages of 6, with "Invoice"). Order
// rows expand into the payment section, order lines, payment logs and
// dispatch details, like the web's expandable rows.

const _subTabs = ['customer-rfqs', 'current-orders', 'order-history'];

class CustomerOrdersTab extends StatefulWidget {
  const CustomerOrdersTab({super.key, required this.data, required this.onReload});
  final CustomerDetailData data;
  final Future<void> Function() onReload;

  @override
  State<CustomerOrdersTab> createState() => _CustomerOrdersTabState();
}

class _CustomerOrdersTabState extends State<CustomerOrdersTab> {
  String _sub = 'customer-rfqs';

  /// One search box shared by Current Orders and Order History (web `Wn`).
  final _search = TextEditingController();
  int _rfqPage = 0;
  int _currentPage = 0;
  int _historyPage = 0;
  final _expanded = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _subLabel(String key) {
    final d = widget.data;
    final (label, count) = switch (key) {
      'customer-rfqs' => ('Customer RFQs', d.rfqs.length),
      'current-orders' => ('Current Orders', d.currentOrders.length),
      _ => ('Order History', d.historyOrders.length),
    };
    return count > 0 ? '$label ($count)' : label;
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: widget.onReload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
        children: [
          ChipFilterBar(
            options: _subTabs,
            selected: _sub,
            labelOf: _subLabel,
            onSelected: (v) => setState(() => _sub = v),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: switch (_sub) {
                'customer-rfqs' => _rfqs(context),
                'current-orders' => _current(context),
                _ => _history(context),
              },
            ),
          ),
        ],
      ),
    );
  }

  // ─── Customer RFQs ──────────────────────────────────────────────────────────

  List<Widget> _rfqs(BuildContext context) {
    final d = widget.data;
    final rfqs = d.rfqs;
    final (page, pages, shown) = _paged(rfqs, _rfqPage, 5);
    return [
      Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          onPressed: () => context.push('/staff/rfqs'),
          icon: const Icon(Icons.description_outlined, size: 18),
          label: const Text('RFQ Portal'),
        ),
      ),
      const SizedBox(height: 8),
      if (rfqs.isEmpty)
        TabMessage(
          icon: Icons.request_quote_outlined,
          title: d.rfqsError ?? 'No RFQs submitted by ${jsText(d.customer.raw['name'])} yet.',
        )
      else ...[
        for (final r in shown) ...[_RfqCard(rfq: r, customer: d.customer), const SizedBox(height: 8)],
        _Pager(page: page, pages: pages, onChanged: (p) => setState(() => _rfqPage = p)),
      ],
    ];
  }

  // ─── Current orders / history ───────────────────────────────────────────────

  Widget _searchField(String hint) => TextField(
    controller: _search,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(Icons.search_rounded, size: 20),
      suffixIcon: _search.text.isEmpty
          ? null
          : IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () => setState(() {
                _search.clear();
                _currentPage = 0;
                _historyPage = 0;
              }),
            ),
    ),
    onChanged: (_) => setState(() {
      _currentPage = 0;
      _historyPage = 0;
    }),
  );

  /// The web's order filter (`Xr`): the search box, newest first by
  /// `orderDate || createdAt` (its sort and date-range state has no control).
  List<OrderRecord> _filterAndSortOrders(List<OrderRecord> all) {
    DateTime when(OrderRecord o) {
      final raw = jsText(o.raw['orderDate']).isNotEmpty ? o.raw['orderDate'] : o.raw['createdAt'];
      return jsDate(raw) ?? DateTime.fromMillisecondsSinceEpoch(0);
    }

    return [...searchCustomerOrders(all, _search.text)]..sort((a, b) => when(b).compareTo(when(a)));
  }

  List<Widget> _current(BuildContext context) {
    final d = widget.data;
    final all = d.currentOrders;
    if (all.isEmpty) {
      return [
        TabMessage(icon: Icons.shopping_cart_outlined, title: d.ordersError ?? 'No active orders for this customer.'),
        if (d.rfqs.isNotEmpty)
          Center(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: context.panel.action),
              onPressed: () => setState(() => _sub = 'customer-rfqs'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Check Customer RFQs to Move to Order'),
            ),
          ),
      ];
    }
    final list = _filterAndSortOrders(all);
    final (page, pages, shown) = _paged(list, _currentPage, 5);
    return [
      _searchField('Search current orders...'),
      const SizedBox(height: 10),
      if (list.isEmpty) const TabMessage(icon: Icons.search_off_rounded, title: 'No data'),
      for (final (i, o) in shown.indexed) ...[
        _OrderCard(
          order: o,
          serial: i + 1, // antd numbers rows within the page
          history: false,
          customer: d.customer,
          expanded: _expanded.contains(o.id),
          onToggle: () => setState(() => _expanded.contains(o.id) ? _expanded.remove(o.id) : _expanded.add(o.id)),
          onReload: widget.onReload,
        ),
        const SizedBox(height: 8),
      ],
      _Pager(page: page, pages: pages, onChanged: (p) => setState(() => _currentPage = p)),
    ];
  }

  List<Widget> _history(BuildContext context) {
    final d = widget.data;
    final all = d.historyOrders;
    final list = _filterAndSortOrders(all);
    final (page, pages, shown) = _paged(list, _historyPage, 6);
    return [
      _searchField('Search order history...'),
      const SizedBox(height: 10),
      if (all.isEmpty)
        TabMessage(
          icon: Icons.history_rounded,
          title:
              d.ordersError ??
              'No completed or settled orders in history yet. Orders move here once both delivery and payment are completed.',
        )
      else if (list.isEmpty)
        const TabMessage(icon: Icons.search_off_rounded, title: 'No data'),
      for (final (i, o) in shown.indexed) ...[
        _OrderCard(
          order: o,
          serial: i + 1,
          history: true,
          customer: d.customer,
          expanded: _expanded.contains(o.id),
          onToggle: () => setState(() => _expanded.contains(o.id) ? _expanded.remove(o.id) : _expanded.add(o.id)),
          onReload: widget.onReload,
          onInvoice: () => showOrderQuotationSheet(
            context,
            customer: d.customer,
            order: o,
            rfqs: d.allRfqs,
            onCreated: widget.onReload,
          ),
        ),
        const SizedBox(height: 8),
      ],
      _Pager(page: page, pages: pages, onChanged: (p) => setState(() => _historyPage = p)),
    ];
  }
}

/// (page, pages, rows of the page) with the page clamped to the range.
(int, int, List<T>) _paged<T>(List<T> list, int page, int size) {
  final pages = (list.length / size).ceil();
  final p = pages == 0 ? 0 : page.clamp(0, pages - 1);
  return (p, pages, list.skip(p * size).take(size).toList());
}

class _Pager extends StatelessWidget {
  const _Pager({required this.page, required this.pages, required this.onChanged});
  final int page;
  final int pages;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (pages <= 1) return const SizedBox.shrink();
    final c = context.panel;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: page > 0 ? () => onChanged(page - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text(
          '${page + 1} / $pages',
          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
        ),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: page < pages - 1 ? () => onChanged(page + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Small antd-style tag.
class CustomerTagChip extends StatelessWidget {
  const CustomerTagChip(this.label, {super.key, required this.color, this.icon, this.onTap});
  final String label;
  final Color color;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = context.panel.isDark;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 3)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
    return onTap == null ? chip : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(6), child: chip);
  }
}

// ─── RFQ card + details sheet ─────────────────────────────────────────────────

class _RfqCard extends StatelessWidget {
  const _RfqCard({required this.rfq, required this.customer});
  final RfqRecord rfq;
  final CustomerRecord customer;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = rfq.raw;
    final items = asJsonList(r['items']);
    final first = items.firstOrNull ?? const <String, dynamic>{};
    final product = items.isNotEmpty && jsOr(first, const ['name', 'productName']).isNotEmpty
        ? jsOr(first, const ['name', 'productName'])
        : jsOr(r, const ['material', 'product'], jsOr(customer.raw, const ['productCategory'], 'Requested Material'));
    final more = items.length > 1 ? items.length - 1 : 0;
    final qty = items.isNotEmpty && jsTruthy(first['quantity'])
        ? '(${jsText(first['quantity'])} ${jsOr(first, const ['unit'], 'Units')})'
        : '';
    final amount = rfqEstimate(r);
    final status = jsOr(r, const ['status'], 'Pending');
    final created = jsDate(r['createdAt']);
    final location = jsOr(r, const ['location', 'deliveryAddress'], jsOr(customer.raw, const ['location'], '—'));
    return PanelCard(
      onTap: () => showCustomerRfqDetails(context, rfq, customer),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  jsOr(r, const ['rfqNumber', '_id', 'id'], 'RFQ-2026'),
                  style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: tagOrange),
                ),
              ),
              CustomerTagChip(status, color: rfqStatusColor(status)),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                product,
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
              ),
              if (more > 0) CustomerTagChip('+$more more', color: tagGeekBlue),
              if (qty.isNotEmpty) Text(qty, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.location_on_outlined, size: 15, color: tagOrange),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  location,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(created == null ? '—' : Fmt.date(created), style: AppFonts.panel(size: 11.5, color: c.textSubtle)),
              const Spacer(),
              Text(
                amount > 0 ? rupees(amount) : 'To Be Quoted',
                style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: amount > 0 ? tagGreen : tagGrey),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => showCustomerRfqDetails(context, rfq, customer),
              icon: const Icon(Icons.visibility_outlined, size: 16),
              label: const Text('View'),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Quotation Request Details — RFQ-…" (the web's RFQ View modal).
Future<void> showCustomerRfqDetails(BuildContext context, RfqRecord rfq, CustomerRecord customer) {
  final r = rfq.raw;
  return showPanelSheet<void>(
    context,
    title: 'Quotation Request Details — ${jsOr(r, const ['rfqNumber', '_id', 'id'])}',
    builder: (ctx) {
      final c = ctx.panel;
      final bulk = jsText(r['quotationType']) == 'bulk';
      final status = jsOr(r, const ['status'], 'Pending');
      final items = asJsonList(r['items']);
      final notes = jsText(r['notes']);
      Widget info(String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 130,
              child: Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ),
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: value),
            ),
          ],
        ),
      );
      Text strong(String s, {bool mono = false}) => Text(
        s,
        style: mono
            ? AppFonts.mono(size: 13, weight: FontWeight.w700, color: c.textPrimary)
            : AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelCard(
            child: Column(
              children: [
                info('Quotation Reference:', strong(jsOr(r, const ['rfqNumber', '_id', 'id']), mono: true)),
                info(
                  'Quotation Type:',
                  CustomerTagChip(
                    bulk ? 'Bulk Project Quotation' : 'Single Quotation',
                    color: bulk ? tagPurple : tagCyan,
                  ),
                ),
                info(
                  'Delivery Location:',
                  strong(
                    jsOr(r, const [
                      'location',
                      'deliveryAddress',
                    ], jsOr(customer.raw, const ['location'], 'Tamil Nadu')),
                  ),
                ),
                info(
                  'Current Status:',
                  CustomerTagChip(status, color: status == 'Quoted' || status == 'Approved' ? tagGreen : tagOrange),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Requested Items & Materials:',
            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 8),
          if (items.isNotEmpty)
            for (final e in items) ...[
              PanelCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: strong(jsOr(e, const ['productName', 'name'], 'Construction Item'))),
                        CustomerTagChip(jsOr(e, const ['category'], 'General'), color: tagBlue),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Quantity: ${jsOr(e, const ['quantity'], '1')} ${jsOr(e, const ['unit'], 'Units')}',
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                    Text(
                      'Target / Est Price: ${jsTruthy(e['targetPrice']) || jsTruthy(e['price']) ? rupees(jsNum(jsTruthy(e['targetPrice']) ? e['targetPrice'] : e['price'])) : '—'}',
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                    Text(
                      'Notes: ${jsOr(e, const ['notes'], '—')}',
                      style: AppFonts.panel(size: 12.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ]
          else
            PanelCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  strong(jsOr(r, const ['material', 'product'], 'Standard Materials')),
                  if (jsTruthy(r['quantity']))
                    Text(
                      'Quantity: ${jsText(r['quantity'])}',
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                ],
              ),
            ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Customer Remarks / Special Instructions:', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(8)),
              child: Text(notes, style: AppFonts.panel(size: 13, color: c.textPrimary)),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    context.push('/staff/rfqs');
                  },
                  child: const Text('Manage in RFQ Portal'),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}

// ─── Order card (row + expanded details) ──────────────────────────────────────

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.serial,
    required this.history,
    required this.customer,
    required this.expanded,
    required this.onToggle,
    required this.onReload,
    this.onInvoice,
  });
  final OrderRecord order;
  final int serial;
  final bool history;
  final CustomerRecord customer;
  final bool expanded;
  final VoidCallback onToggle;
  final Future<void> Function() onReload;
  final VoidCallback? onInvoice;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order.raw;
    final total = orderTotal(o);
    final paid = orderPaid(o);
    final balance = orderBalance(o);
    final pay = orderPaymentTag(o);
    final status = jsText(o['status']);
    final statusTag = history
        ? CustomerTag(status.isEmpty ? 'Completed' : status, historyStatusColor(status))
        : currentOrderStatusTag(status);
    Widget money(String label, num v, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 11, color: c.textMuted)),
          Text(
            rupees(v),
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
    return PanelCard(
      onTap: onToggle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('$serial.', style: AppFonts.panel(size: 12, color: c.textMuted)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  jsOr(o, const ['orderNumber', '_id', 'id'], 'ORD-2026'),
                  style: AppFonts.mono(size: 13, weight: FontWeight.w700, color: tagOrange),
                ),
              ),
              Icon(expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: c.textMuted),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.event_outlined, size: 13, color: c.textMuted),
              const SizedBox(width: 4),
              Text(orderDateText(o), style: AppFonts.panel(size: 12, color: c.textSecondary)),
            ],
          ),
          if (history) ...[
            const SizedBox(height: 4),
            Text(
              orderProductsText(o),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 12.5, color: c.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              money(history ? 'Total Amount' : 'Total', total, c.textPrimary),
              money(history ? 'Paid Amount' : 'Paid', paid, tagGreen),
              money(history ? 'Balance Amount' : 'Outstanding Amount', balance, balance > 0 ? tagOrange : tagGreen),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    CustomerTagChip(
                      statusTag.label,
                      color: statusTag.color,
                      icon: !history && statusTag.label == 'Delivered'
                          ? Icons.check_circle_outline_rounded
                          : (!history && statusTag.label == 'Cancelled' ? Icons.cancel_outlined : null),
                    ),
                    CustomerTagChip(pay.label, color: pay.color),
                  ],
                ),
              ),
              if (onInvoice != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: tagBlue),
                  onPressed: onInvoice,
                  icon: const Icon(Icons.description_outlined, size: 16),
                  label: const Text('Invoice'),
                ),
            ],
          ),
          if (expanded) ...[
            Divider(height: 22, color: c.borderSubtle),
            _OrderDetails(order: order, customer: customer, history: history, onReload: onReload),
          ],
        ],
      ),
    );
  }
}

/// The expanded order row (web `ti`).
class _OrderDetails extends StatelessWidget {
  const _OrderDetails({required this.order, required this.customer, required this.history, required this.onReload});
  final OrderRecord order;
  final CustomerRecord customer;
  final bool history;
  final Future<void> Function() onReload;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order.raw;
    final total = orderTotal(o);
    final paid = orderPaid(o);
    final balance = orderBalance(o);
    final pay = orderPaymentTag(o);
    final logs = orderPaymentLogs(o, customer);
    final lines = orderLineItems(o);
    final mode = jsOr(o, const [
      'paymentMode',
      'mode',
    ], logs.isEmpty ? 'GPAY' : jsOr(logs.first, const ['paymentMode'], 'GPAY'));
    final delivery = jsText(o['deliveryLocation']);
    final vehicle = jsText(o['vehicle']);
    final dispatch = asJson(o['dispatchDetails']);
    final title = AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary);
    final muted = AppFonts.panel(size: 11.5, color: c.textMuted);
    Widget kpi(String label, Widget value) => Expanded(
      child: Container(
        margin: const EdgeInsets.all(3),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: c.borderSubtle),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: muted),
            const SizedBox(height: 2),
            value,
          ],
        ),
      ),
    );
    Text amount(num v, Color color) => Text(
      rupees(v),
      style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: color),
    );
    final footer = <(String, String)>[
      (
        'Order Placed: ',
        jsTruthy(o['orderDate'])
            ? jsText(o['orderDate'])
            : (jsDate(o['createdAt']) == null ? '—' : Fmt.dateTime(jsDate(o['createdAt']))),
      ),
      if (jsDate(dispatch['dispatchedAt']) != null) ('Dispatched: ', Fmt.dateTime(jsDate(dispatch['dispatchedAt']))),
      if (jsTruthy(o['driver']))
        (
          'Driver: ',
          '${jsText(o['driver'])} ${jsTruthy(dispatch['mobileNumber']) ? '(${jsText(dispatch['mobileNumber'])})' : ''}'
              .trim(),
        ),
      if (jsOr(o, const ['deliveryPersonName']).isNotEmpty ||
          jsOr(dispatch, const ['deliveryPersonName']).isNotEmpty ||
          jsOr(o, const ['deliveryBoy']).isNotEmpty)
        (
          'Delivery Person: ',
          [
            jsOr(o, const [
              'deliveryPersonName',
            ], jsOr(dispatch, const ['deliveryPersonName'], jsText(o['deliveryBoy']))),
            if (jsOr(o, const ['deliveryPersonPhone'], jsText(dispatch['deliveryPersonPhone'])).isNotEmpty)
              ' (${jsOr(o, const ['deliveryPersonPhone'], jsText(dispatch['deliveryPersonPhone']))})',
          ].join(),
        ),
      if (jsTruthy(asJson(o['customerRating'])['overall']))
        ('Customer Rating: ', '⭐ ${jsText(asJson(o['customerRating'])['overall'])} / 5'),
    ];
    final showFooter =
        jsTruthy(o['dispatchDetails']) ||
        jsTruthy(o['driver']) ||
        jsTruthy(o['customerRating']) ||
        jsTruthy(o['cancelReason']) ||
        history;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('💳 Payment Section — ${jsOr(o, const ['orderNumber', '_id', 'id'])}', style: title),
            CustomerTagChip(pay.label, color: pay.color),
            if (balance <= 0)
              const CustomerTagChip('Outstanding Settled', color: tagGreen, icon: Icons.check_circle_outline_rounded),
          ],
        ),
        const SizedBox(height: 8),
        if (balance <= 0)
          OutlinedButton.icon(
            onPressed: () => _openPayments(context),
            icon: const Icon(Icons.visibility_outlined, size: 18),
            label: const Text('View Payments'),
          )
        else
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: c.action),
            onPressed: () => _openPayments(context),
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: const Text('Update Payment Status'),
          ),
        const SizedBox(height: 8),
        Row(children: [kpi('Total Amount', amount(total, c.textPrimary)), kpi('Paid Amount', amount(paid, tagGreen))]),
        Row(
          children: [
            kpi('Balance Amount', amount(balance, balance > 0 ? tagOrange : tagGreen)),
            kpi('Payment Mode', CustomerTagChip(mode.toUpperCase(), color: tagBlue)),
          ],
        ),
        const SizedBox(height: 12),
        Text('📦 Complete Order Details', style: title),
        if ((delivery.isNotEmpty && delivery != '—') || vehicle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (delivery.isNotEmpty && delivery != '—') Text('📍 $delivery', style: muted),
                if (vehicle.isNotEmpty) CustomerTagChip('Vehicle: $vehicle', color: tagCyan),
              ],
            ),
          ),
        const SizedBox(height: 6),
        for (final (i, e) in lines.indexed) _lineRow(context, i, e, total),
        const SizedBox(height: 12),
        Text('📑 Related Payment Logs (${logs.length})', style: title),
        const SizedBox(height: 6),
        if (logs.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
            decoration: BoxDecoration(
              border: Border.all(color: c.borderSubtle),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'No payment transactions recorded for this order yet.',
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 12.5, color: c.textMuted),
            ),
          )
        else
          for (final (i, p) in logs.indexed) _logRow(context, i, p),
        if (showFooter) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              border: Border.all(color: c.borderSubtle),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, value) in footer)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: label, style: muted),
                        TextSpan(
                          text: value,
                          style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                      ],
                    ),
                  ),
                if (jsTruthy(o['cancelReason']))
                  Text(
                    'Cancellation Reason: ${jsText(o['cancelReason'])} (${jsOr(o, const ['cancelledBy'], 'Customer')})',
                    style: AppFonts.panel(size: 12, color: tagRed),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _openPayments(BuildContext context) async {
    await context.push<bool>('/staff/payments/order/${order.id}');
    await onReload();
  }

  Widget _lineRow(BuildContext context, int i, Json e, num orderTotalAmount) {
    final c = context.panel;
    final qty = jsNum(e['quantity']) == 0 ? 1 : jsNum(e['quantity']);
    final price = jsNum(e['price']);
    final name = jsOr(e, const ['name'], jsOr(e, const ['productName'], jsOr(order.raw, const ['product'], '—')));
    final specs = jsText(e['specs']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            child: Text('${i + 1}', style: AppFonts.panel(size: 12, color: c.textMuted)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                ),
                if (specs.isNotEmpty) Text(specs, style: AppFonts.panel(size: 11, color: c.textMuted)),
                Text(
                  '${jsOr(e, const ['quantity'], '1')} ${jsOr(e, const ['unit'], 'unit')} × ${rupees(price)}',
                  style: AppFonts.panel(size: 11.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          Text(
            rupees(price > 0 ? qty * price : orderTotalAmount),
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _logRow(BuildContext context, int i, Json p) {
    final c = context.panel;
    final date = jsDate(jsOr(p, const ['date', 'paymentDate']));
    final time = jsOr(p, const ['time', 'paymentTime']);
    final mode = paymentModeText(jsOr(p, const ['paymentMode', 'mode']), jsText(p['type']));
    final amount = p['amount'] ?? (jsTruthy(p['paidAmount']) ? p['paidAmount'] : 0);
    final bill = jsOr(p, const ['billImage', 'receiptImage']);
    final comment = jsOr(p, const ['comments', 'notes', 'transactionId']);
    final status = jsOr(p, const ['paymentStatus', 'type'], 'paid').toLowerCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: c.borderSubtle),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            child: Text(
              jsTruthy(p['sno']) ? jsText(p['sno']) : '${i + 1}',
              style: AppFonts.panel(size: 12, color: c.textMuted),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      rupees(jsNum(amount)),
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: tagGreen),
                    ),
                    const SizedBox(width: 6),
                    CustomerTagChip(mode, color: paymentModeColor(mode)),
                    const Spacer(),
                    CustomerTagChip(
                      cssCapitalize(status),
                      color: status == 'paid'
                          ? tagGreen
                          : status == 'partial'
                          ? tagOrange
                          : tagRed,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    date == null ? '—' : Fmt.date(date),
                    if (time.isNotEmpty) time,
                    'Collected by ${jsOr(p, const ['collectedBy', 'recordedBy'], 'Staff')}',
                  ].join(' · '),
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
                Text(comment.isEmpty ? '—' : comment, style: AppFonts.panel(size: 12, color: c.textSecondary)),
              ],
            ),
          ),
          if (bill.isNotEmpty)
            IconButton(
              tooltip: 'View Receipt',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: () => openFileUrl(context, bill),
            ),
        ],
      ),
    );
  }
}
