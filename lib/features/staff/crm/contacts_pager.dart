import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';

// Ant Design table pagination for the Contacts and Agents pages: a summary
// text (the web's showTotal), ‹ page › and the page-size changer.

/// Number of pages for [total] rows at [size] per page (at least 1).
int contactPageCount(int total, int size) => total <= 0 ? 1 : (total + size - 1) ~/ size;

/// The rows of [all] on 1-based [page] (clamped to the last page).
List<T> contactPageSlice<T>(List<T> all, int page, int size) {
  final p = page.clamp(1, contactPageCount(all.length, size));
  final start = (p - 1) * size;
  return all.sublist(start.clamp(0, all.length), (start + size).clamp(0, all.length));
}

/// "1-10 of 42 contacts" (Contacts.jsx showTotal).
String contactRangeText(int total, int page, int size, String noun) {
  if (total <= 0) return '0 of 0 $noun';
  final p = page.clamp(1, contactPageCount(total, size));
  final end = (p * size).clamp(0, total);
  return '${(p - 1) * size + 1}-$end of $total $noun';
}

class ContactsPager extends StatelessWidget {
  const ContactsPager({
    super.key,
    required this.summary,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.onPage,
    required this.onPageSize,
    this.sizes = const [10, 20, 50, 100],
  });

  final String summary;
  final int total;
  final int page;
  final int pageSize;
  final ValueChanged<int> onPage;
  final ValueChanged<int> onPageSize;
  final List<int> sizes;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final count = contactPageCount(total, pageSize);
    final p = page.clamp(1, count);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(summary, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          ),
          IconButton(
            tooltip: 'Previous page',
            visualDensity: VisualDensity.compact,
            onPressed: p > 1 ? () => onPage(p - 1) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text(
            '$p / $count',
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
          ),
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
            itemBuilder: (_) => [for (final s in sizes) PopupMenuItem(value: s, child: Text('$s / page'))],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(
                '$pageSize / page',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.action),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
