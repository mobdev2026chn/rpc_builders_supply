import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/spreadsheet.dart';
import '../../../widgets/common.dart';
import '../orders/order_export.dart' show saveCsvFile;

// Shared pieces of the Accounts Management tabs.

/// What the page header (Export / Refresh) asks of the active tab — the web
/// tabs expose the same through their refs (refetch, exportCsv, exportExcel).
abstract interface class AccountsTabActions {
  Future<void> refresh();
  Future<void> export({required bool csv});
}

/// One export column: header label and the cell text of a row (the web's
/// `{label, key, exportValue}`; every cell is written as text).
typedef ExportColumn<T> = (String, String Function(T));

/// The web's I$ (CSV) / L$ (Excel, sheet "Data") exports: `<base>_YYYY-MM-DD`.
/// Returns false when there was nothing to export or the user cancelled.
Future<bool> exportAccountsRows<T>(
  BuildContext context, {
  required String fileBase,
  required List<ExportColumn<T>> columns,
  required List<T> rows,
  required bool csv,
  String? success,
}) async {
  if (rows.isEmpty) {
    showSnack(context, 'No data to export');
    return false;
  }
  final headers = [for (final c in columns) c.$1];
  final data = [
    for (final r in rows) [for (final c in columns) c.$2(r)],
  ];
  try {
    final saved = csv
        ? await saveCsvFile(fileName: '${fileBase}_${_stamp()}.csv', headers: headers, rows: data)
        : await exportXlsx(fileBase: fileBase, headers: headers, rows: data, sheetName: 'Data');
    if (saved && success != null && context.mounted) showSnack(context, success);
    return saved;
  } catch (e) {
    if (context.mounted) showErrorSnack(context, e);
    return false;
  }
}

String _stamp() {
  final d = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// A tab body: KPI header, the rows as cards, the web's paging footer
/// (10 per page, 10/25/50/100) and pull-to-refresh.
class AccountsList<T> extends StatefulWidget {
  const AccountsList({
    super.key,
    required this.rows,
    required this.itemBuilder,
    required this.onRefresh,
    required this.emptyIcon,
    required this.emptyTitle,
    this.emptyMessage,
    this.header,
    this.top,
    this.loading = false,
    this.noun = 'record',
  });

  final List<T> rows;
  final Widget Function(BuildContext context, T row) itemBuilder;
  final Future<void> Function() onRefresh;
  final IconData emptyIcon;
  final String emptyTitle;
  final String? emptyMessage;

  /// KPI cards above the list.
  final Widget? header;

  /// Pinned above the scroll view (search field, segmented control).
  final Widget? top;
  final bool loading;
  final String noun;

  @override
  State<AccountsList<T>> createState() => _AccountsListState<T>();
}

class _AccountsListState<T> extends State<AccountsList<T>> {
  int _page = 1;
  int _size = 10;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final pages = AccountsPager.pageCount(rows.length, _size);
    final page = _page.clamp(1, pages);
    final start = (page - 1) * _size;
    final visible = rows.sublist(start.clamp(0, rows.length), (start + _size).clamp(0, rows.length));
    final list = RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          if (widget.header != null) ...[widget.header!, const SizedBox(height: 12)],
          if (widget.loading && rows.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 40), child: LoadingView())
          else if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: MessageView(icon: widget.emptyIcon, title: widget.emptyTitle, message: widget.emptyMessage),
            )
          else ...[
            for (final r in visible)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: widget.itemBuilder(context, r)),
            AccountsPager(
              total: rows.length,
              page: page,
              pageSize: _size,
              onPage: (p) => setState(() => _page = p),
              onPageSize: (s) => setState(() {
                _size = s;
                _page = 1;
              }),
            ),
          ],
        ],
      ),
    );
    if (widget.top == null) return list;
    return Column(
      children: [
        widget.top!,
        Expanded(child: list),
      ],
    );
  }
}

/// "1-10 of 42", ‹ page › and rows per page — the antd table pagination.
class AccountsPager extends StatelessWidget {
  const AccountsPager({
    super.key,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.onPage,
    required this.onPageSize,
  });

  final int total;
  final int page;
  final int pageSize;
  final ValueChanged<int> onPage;
  final ValueChanged<int> onPageSize;

  static int pageCount(int total, int size) => total <= 0 ? 1 : (total + size - 1) ~/ size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final count = pageCount(total, pageSize);
    final p = page.clamp(1, count);
    final start = total == 0 ? 0 : (p - 1) * pageSize + 1;
    final end = (p * pageSize).clamp(0, total);
    return Row(
      children: [
        Expanded(
          child: Text('$start-$end of $total', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
        ),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: p > 1 ? () => onPage(p - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text('$p / $count', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: p < count ? () => onPage(p + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
        PopupMenuButton<int>(
          tooltip: 'Rows per page',
          initialValue: pageSize,
          onSelected: onPageSize,
          itemBuilder: (_) => [
            for (final s in const [10, 25, 50, 100]) PopupMenuItem(value: s, child: Text('$s / page')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              '$pageSize / page',
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.action),
            ),
          ),
        ),
      ],
    );
  }
}

/// Square tinted icon used at the start of ledger rows.
class AccountsRowIcon extends StatelessWidget {
  const AccountsRowIcon(this.icon, {super.key, this.color});
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tone = color ?? c.action;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.isDark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: tone.withValues(alpha: 0.22)),
      ),
      child: Icon(icon, size: 18, color: tone),
    );
  }
}

/// Label / value cells in a tinted strip (Amount · Paid · Balance…).
class AccountsAmountStrip extends StatelessWidget {
  const AccountsAmountStrip(this.cells, {super.key});
  final List<(String, String, Color?)> cells;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Row(
        children: [
          for (final (label, value, color) in cells)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: color ?? c.textPrimary),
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

/// Small "View Only" note for rows without actions (web Actions column).
class AccountsViewOnly extends StatelessWidget {
  const AccountsViewOnly({super.key});

  @override
  Widget build(BuildContext context) =>
      Text('View Only', style: AppFonts.panel(size: 11, color: context.panel.textSubtle));
}
