import 'package:intl/intl.dart';

/// Number formats used by the public website, so the customer screens print
/// amounts exactly like it does.
class WebFmt {
  WebFmt._();

  static final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  static final _locale = NumberFormat.decimalPattern('en_IN');

  /// `new Intl.NumberFormat('en-IN', {style: 'currency', currency: 'INR',
  /// maximumFractionDigits: 0}).format(v)` — "₹1,23,457" (no paise).
  static String inr(num? value) => _currency.format(value ?? 0);

  /// `v.toLocaleString('en-IN')` — "1,23,456.5" (up to three decimals).
  static String locale(num? value) => _locale.format(value ?? 0);

  /// `` `₹${v.toLocaleString('en-IN')}` `` — the site's other rupee format.
  static String rupees(num? value) => '₹${locale(value)}';
}
