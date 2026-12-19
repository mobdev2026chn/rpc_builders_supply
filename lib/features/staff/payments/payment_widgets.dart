import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';

/// The simple table pager of the web on phones: "1-10 of 23" with previous /
/// next. Hidden when everything fits on one page.
class PaymentPager extends StatelessWidget {
  const PaymentPager({
    super.key,
    required this.page,
    required this.total,
    required this.onPage,
    this.pageSize = 10,
  });

  final int page;
  final int total;
  final int pageSize;
  final ValueChanged<int> onPage;

  static int pages(int total, int pageSize) => (total / pageSize).ceil();

  /// [page] clamped to the available pages.
  static int clampPage(int page, int total, int pageSize) {
    final n = pages(total, pageSize);
    return n == 0 ? 0 : page.clamp(0, n - 1);
  }

  /// The rows of [all] on [page].
  static List<T> slice<T>(List<T> all, int page, {int pageSize = 10}) =>
      all.skip(clampPage(page, all.length, pageSize) * pageSize).take(pageSize).toList();

  @override
  Widget build(BuildContext context) {
    final n = pages(total, pageSize);
    if (n <= 1) return const SizedBox.shrink();
    final c = context.panel;
    final p = clampPage(page, total, pageSize);
    final from = p * pageSize + 1;
    final to = (from + pageSize - 1).clamp(from, total);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text('$from-$to of $total', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary)),
        IconButton(
          tooltip: 'Previous page',
          visualDensity: VisualDensity.compact,
          onPressed: p > 0 ? () => onPage(p - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text('${p + 1} / $n', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
        IconButton(
          tooltip: 'Next page',
          visualDensity: VisualDensity.compact,
          onPressed: p < n - 1 ? () => onPage(p + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// A tab label with the web's count badge ("Activities [3]").
class CountTab extends StatelessWidget {
  const CountTab({super.key, required this.label, required this.count, this.icon});
  final String label;
  final int count;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 6)],
          Text(label),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
            decoration: BoxDecoration(color: c.action, borderRadius: BorderRadius.circular(99)),
            child: Text(
              count > 999 ? '999+' : '$count',
              style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Muted empty state inside a list ("No active excess payments found…").
class PaymentEmpty extends StatelessWidget {
  const PaymentEmpty({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
      child: Column(
        children: [
          Icon(icon, size: 40, color: c.textMuted),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 13.5, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}
