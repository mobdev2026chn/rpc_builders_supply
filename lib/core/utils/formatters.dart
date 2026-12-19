import 'package:intl/intl.dart';

class Fmt {
  Fmt._();

  static final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  static final _inr2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  static final _compact = NumberFormat.compact(locale: 'en_IN');
  static final _num = NumberFormat.decimalPattern('en_IN');

  /// ₹1,23,456 (keeps paise only when present), matching formatINR on the web.
  static String inr(num? value) {
    if (value == null) return '—';
    final hasPaise = value % 1 != 0;
    return (hasPaise ? _inr2 : _inr).format(value);
  }

  /// ₹1.2L style compact amount for KPI tiles.
  static String inrCompact(num? value) {
    if (value == null) return '—';
    final v = value.abs();
    final sign = value < 0 ? '-' : '';
    if (v >= 10000000) return '$sign₹${(v / 10000000).toStringAsFixed(v >= 100000000 ? 0 : 1)}Cr';
    if (v >= 100000) return '$sign₹${(v / 100000).toStringAsFixed(v >= 1000000 ? 0 : 1)}L';
    if (v >= 1000) return '$sign₹${(v / 1000).toStringAsFixed(v >= 10000 ? 0 : 1)}K';
    return '$sign₹${v.toStringAsFixed(0)}';
  }

  static String number(num? value) => value == null ? '—' : _num.format(value);

  static String compact(num? value) => value == null ? '—' : _compact.format(value);

  static String date(DateTime? d) => d == null ? '—' : DateFormat('dd MMM yyyy').format(d);

  static String dateTime(DateTime? d) =>
      d == null ? '—' : DateFormat('dd MMM yyyy, hh:mm a').format(d);

  static String time(DateTime? d) => d == null ? '—' : DateFormat('hh:mm a').format(d);

  /// "2h ago", "3d ago" — used in notification and activity lists.
  static String relative(DateTime? d) {
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return date(d);
  }

  /// "IN_PROGRESS" / "in-progress" / "inProgress" → "In Progress".
  static String label(String raw) {
    if (raw.trim().isEmpty) return '—';
    final spaced = raw
        .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
        .replaceAll(RegExp(r'[_\-]+'), ' ')
        .trim();
    return spaced
        .split(RegExp(r'\s+'))
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }
}
