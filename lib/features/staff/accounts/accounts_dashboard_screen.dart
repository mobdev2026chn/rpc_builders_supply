import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/motion.dart';
import '../hr/charts.dart';
import '../hr/hr_widgets.dart';
import '../staff_nav.dart';
import '../widgets/chart_kit.dart' show chartAxisMoney;
import '../widgets/date_preset_filter.dart';
import '../widgets/staff_widgets.dart';
import 'accounts_models.dart';
import 'accounts_repository.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Account Management dashboard (live web: n8)
// Everything is derived from GET /orders for the date preset (default
// "today"), like the web page.
// ═══════════════════════════════════════════════════════════════════════════

const _salesGreen = Color(0xFF10B981);
const _procurementOrange = Color(0xFFEA580C);
const _expenseAmber = Color(0xFFF59E0B);
const _navy = Color(0xFF163B8A);

/// t8: the Expense Breakdown bar colours.
const _barPalette = [
  Color(0xFF163B8A),
  Color(0xFFEA580C),
  Color(0xFFF59E0B),
  Color(0xFF2563EB),
  Color(0xFF10B981),
  Color(0xFF0284C7),
  Color(0xFF8B5CF6),
  Color(0xFFEF4444),
];

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

class AccountsDashboardScreen extends StatelessWidget {
  const AccountsDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.accounts,
      submodule: AccountsKeys.dashboard,
      title: 'Accounts',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context) ? null : AppBar(
          title: const LiveTitle(Text('Accounts')),
          flexibleSpace: const AppBarSkyline(),
          actions: const [NotificationBell()],
        ),
        body: AsyncBuilder<List<AccountOrder>>(
          load: () => AccountsRepository.of(context).orders(),
          builder: (context, orders, reload) => RefreshIndicator(
            onRefresh: reload,
            child: _DashboardBody(orders: orders),
          ),
        ),
      ),
    );
  }
}

class _DashboardBody extends StatefulWidget {
  const _DashboardBody({required this.orders});
  final List<AccountOrder> orders;

  @override
  State<_DashboardBody> createState() => _DashboardBodyState();
}

class _DashboardBodyState extends State<_DashboardBody> {
  DatePresetValue _range = DatePresetValue.today;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final canManage = staffPermissions(context).hasAccess(ModuleKeys.accounts, AccountsKeys.manage);
    void openTab(String tab) => context.push('/staff/accounts/manage?tab=$tab');
    VoidCallback? tabAction(String tab) => canManage ? () => openTab(tab) : null;

    final s = AccountsDashboardStats.from(widget.orders, _range);
    final summary = [
      ChartDatum('Sales Revenue', s.totalSales.toDouble(), _salesGreen),
      ChartDatum('Procurement', s.totalPurchase.toDouble(), _procurementOrange),
      ChartDatum('Operating Expenses', s.totalExpenses.toDouble(), _expenseAmber),
    ].where((d) => d.value > 0).toList();
    final bars = s.expenseBars;
    final rp = [
      ChartDatum('Receivables', s.receivables.toDouble(), _salesGreen),
      ChartDatum('Payables', s.payables.toDouble(), _procurementOrange),
    ].where((d) => d.value > 0).toList();
    final invoices = s.latestInvoices;
    String money(double v) => rupees(v);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Text(
          'Account Management Dashboard',
          style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 2),
        Text(
          'Financial ledger, sales invoices, supplier purchase orders, operating expenses and cashflow statements.',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: DatePresetButton(value: _range, onChanged: (v) => setState(() => _range = v)),
        ),
        const SizedBox(height: 12),
        StatGrid(
          items: [
            StatItem(
              'Total Sales Billed',
              rupees(s.totalSales),
              Icons.trending_up_rounded,
              _salesGreen,
              caption: 'Revenue from sales orders',
              onTap: tabAction('sales'),
            ),
            StatItem(
              'Procurement Spend',
              rupees(s.totalPurchase),
              Icons.shopping_cart_outlined,
              _procurementOrange,
              caption: 'Supplier purchases & raw materials',
              onTap: tabAction('purchase'),
            ),
            StatItem(
              'Operating Expenses',
              rupees(s.totalExpenses),
              Icons.account_balance_wallet_outlined,
              _expenseAmber,
              caption: 'Transport, payroll & overheads',
              onTap: tabAction('expense'),
            ),
            StatItem(
              'Net Operating Cash',
              rupees(s.netCash),
              Icons.savings_outlined,
              _navy,
              caption: 'Operating profit balance',
              onTap: tabAction('payments'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Financial Summary',
          subtitle: 'Revenue vs Costs breakdown',
          empty: summary.isEmpty ? 'No financial data available' : null,
          child: DonutChart(data: summary, format: money),
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Expense Breakdown',
          subtitle: 'By expense category',
          trailing: Pill('${s.expenseByCategory.length} Categories', color: c.action, dense: true),
          empty: bars.isEmpty ? 'No expense data available' : null,
          child: HBarChart(
            data: [
              for (var i = 0; i < bars.length; i++)
                ChartDatum(bars[i].$1, bars[i].$2.toDouble(), _barPalette[i % _barPalette.length]),
            ],
            format: money,
            seriesName: 'Amount (₹)',
            showShare: true,
          ),
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Receivables vs Payables',
          subtitle: 'Outstanding balances',
          empty: rp.isEmpty ? 'No outstanding balances' : null,
          child: DonutChart(data: rp, format: money),
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Monthly Revenue & Expenses Trend',
          subtitle: 'Year-to-date financial performance',
          trailing: Pill('YTD', color: _navy, dense: true),
          child: TrendChart(
            labels: _months,
            series: [
              ChartSeries('Sales Revenue', _salesGreen, s.monthlySales),
              ChartSeries('Expenses', _procurementOrange, s.monthlyExpenses),
            ],
            format: money,
            axisFormat: chartAxisMoney,
          ),
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Accounts Sales Invoices',
          subtitle: 'Latest customer bills entered into accounts ledger',
          trailing: canManage
              ? TextButton(onPressed: () => openTab('sales'), child: const Text('All Invoices'))
              : null,
          empty: invoices.isEmpty ? 'No sales invoices available' : null,
          child: Column(
            children: [
              for (var i = 0; i < invoices.length; i++) ...[
                if (i > 0) Divider(height: 18, color: c.borderSubtle),
                DashboardInvoiceRow(order: invoices[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final (tab, icon, color, title, subtitle) in const [
          ('sales', Icons.description_outlined, Color(0xFF10B981), 'Sales Ledger', 'Customer billing'),
          ('purchase', Icons.shopping_cart_outlined, Color(0xFFEA580C), 'Purchase Ledger', 'Vendor PO bills'),
          ('expense', Icons.account_balance_wallet_outlined, Color(0xFFF59E0B), 'Expenses', 'Petty cash & fleet'),
          ('payments', Icons.swap_horiz_rounded, Color(0xFF163B8A), 'Ledger Payments', 'Reconciliation'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PanelCard(
              onTap: tabAction(tab),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.textSubtle),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One row of "Accounts Sales Invoices": Invoice #, Order Ref, Customer,
/// Amount and Collection (Collected when the balance is 0, else Pending).
class DashboardInvoiceRow extends StatelessWidget {
  const DashboardInvoiceRow({super.key, required this.order});
  final AccountOrder order;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = order;
    final collected = o.balance == 0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                o.customer,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                '${o.invoiceNumber}  ·  ${o.orderNumber}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.mono(size: 11.5, color: c.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(rupees(o.amount), style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary)),
            const SizedBox(height: 4),
            Pill(collected ? 'Collected' : 'Pending', color: collected ? c.success : c.warning, dense: true),
          ],
        ),
      ],
    );
  }
}
