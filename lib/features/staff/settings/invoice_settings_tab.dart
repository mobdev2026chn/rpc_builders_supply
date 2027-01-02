import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'settings_repository.dart';

const _numberingFormats = {
  'PREFIX/YYYY/NNNNN': 'PREFIX/YYYY/NNNNN (e.g. RPC/INV/2026/01001)',
  'PREFIX-YYYY-NNNN': 'PREFIX-YYYY-NNNN (e.g. RPC/INV-2026-1001)',
  'PREFIX/NNNNN': 'PREFIX/NNNNN (e.g. RPC/INV/01001)',
  'PREFIX-NNNNNN': 'PREFIX-NNNNNN (e.g. RPC/INV-001001)',
};

const _defaultTerms =
    '1. Goods once sold and delivered will not be accepted back or returned.\n'
    '2. All disputes and settlements subject to Namakkal jurisdiction only.\n'
    "3. Unloading of building materials at buyer's risk and site location.\n"
    '4. Interest @ 18% p.a. applicable on bills unpaid beyond payment due date.';

/// Inline HTML -> markdown markers (`<strong>` -> `**`, `<em>` -> `*`) and
/// entity decoding, keeping user text verbatim without forcing list markers.
String _inlineHtmlToEditor(String html) {
  var s = html;
  s = s.replaceAllMapped(RegExp(r'<strong\b[^>]*>([\s\S]*?)</strong>', caseSensitive: false), (m) => '**${m[1]}**');
  s = s.replaceAllMapped(RegExp(r'<b\b[^>]*>([\s\S]*?)</b>', caseSensitive: false), (m) => '**${m[1]}**');
  s = s.replaceAllMapped(RegExp(r'<em\b[^>]*>([\s\S]*?)</em>', caseSensitive: false), (m) => '*${m[1]}*');
  s = s.replaceAllMapped(RegExp(r'<i\b[^>]*>([\s\S]*?)</i>', caseSensitive: false), (m) => '*${m[1]}*');
  s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  s = s.replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll(RegExp(r'&nbsp;', caseSensitive: false), ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
  return s.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
}

String _inlineEditorToHtml(String s) {
  var out = s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  out = out.replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<strong>${m[1]}</strong>');
  out = out.replaceAllMapped(RegExp(r'\*([^*]+?)\*'), (m) => '<em>${m[1]}</em>');
  return out;
}

/// Converts plain/markdown terms into semantic HTML preserving headings/text
/// as `<p>`, bullet lines (`•`, `-`, `*`) as `<ul><li>`, and numbered lines
/// (`1.`, `2)`) as `<ol><li>`.
String normalizeTermsToHtml(String raw) {
  final plain = stripTermsHtmlToText(raw);
  if (plain.isEmpty) return '';
  if (RegExp(r'<(ol|ul|li|p|h[1-6])\b', caseSensitive: false).hasMatch(raw)) {
    return raw.trim();
  }
  final lines = raw.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.isEmpty) return '';

  final buf = StringBuffer();
  String? openList; // 'ol' | 'ul'
  void closeList() {
    if (openList != null) {
      buf.write('</$openList>');
      openList = null;
    }
  }

  for (final line in lines) {
    final numMatch = RegExp(r'^(\d+[.)])\s+([\s\S]+)$').firstMatch(line);
    final bulletMatch = RegExp(r'^(?:[•\-]|(?:\*(?!\*)))\s+([\s\S]+)$').firstMatch(line);
    if (numMatch != null) {
      if (openList != 'ol') {
        closeList();
        buf.write('<ol>');
        openList = 'ol';
      }
      buf.write('<li><p>${_inlineEditorToHtml(numMatch.group(2)!.trim())}</p></li>');
    } else if (bulletMatch != null) {
      if (openList != 'ul') {
        closeList();
        buf.write('<ul>');
        openList = 'ul';
      }
      buf.write('<li><p>${_inlineEditorToHtml(bulletMatch.group(1)!.trim())}</p></li>');
    } else {
      closeList();
      buf.write('<p>${_inlineEditorToHtml(line)}</p>');
    }
  }
  closeList();
  return buf.toString();
}

String stripTermsHtmlToText(String raw) => raw
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll(RegExp(r'&nbsp;', caseSensitive: false), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Converts saved HTML or plain terms into editable lines preserving headings,
/// bullets (`• `) and numbered lists (`1. `) exactly as entered.
String htmlTermsToEditorText(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  if (!RegExp(r'<[a-z/][^>]*>', caseSensitive: false).hasMatch(s)) return s;
  final entries = invoiceTermsEntries(s);
  return [
    for (final e in entries)
      if (e.marker != null) '${e.marker} ${e.text}' else e.text,
  ].join('\n');
}

String _plain(dynamic v) => v is num && v % 1 == 0 ? '${v.toInt()}' : '${v ?? ''}';

/// The form's text values from the saved settings, with the web's fallbacks
/// (`k4e` setFieldsValue). Due days / tax rate fall back only when absent.
Map<String, String> invoiceFormText(Json s) {
  String v(List<String> paths, String fallback) => str(s, paths, fallback);
  final tax = asJson(s['taxDetails']);
  return {
    'companyName': v(const ['companyName'], 'RPC BUILDERS SUPPLY'),
    'tagline': v(const ['tagline'], 'Materials • Logistics • Infrastructure Network'),
    'logoUrl': v(const ['logoUrl'], ''),
    'gstin': v(const ['gstin'], '33AAACR1234F1Z5'),
    'stateCode': v(const ['stateCode'], '33 (Tamil Nadu)'),
    'invoiceTitle': v(const ['invoiceTitle'], 'TAX INVOICE'),
    'invoicePrefix': v(const ['invoicePrefix'], 'RPC/INV'),
    'defaultDueDays': s.containsKey('defaultDueDays') ? _plain(s['defaultDueDays']) : '7',
    'street': v(const ['address.street'], '124, Trichy Main Road'),
    'city': v(const ['address.city'], 'Namakkal'),
    'state': v(const ['address.state'], 'Tamil Nadu'),
    'pincode': v(const ['address.pincode'], '637001'),
    'fullAddress': v(const ['address.fullAddress'], '124, Trichy Main Road, Namakkal, Tamil Nadu - 637001'),
    'phone': v(const ['contact.phone', 'phone'], '+91 98765 43210'),
    'email': v(const ['contact.email', 'email'], 'billing@rpcbuilders.com'),
    'website': v(const ['contact.website', 'website'], 'www.rpcbuilders.com'),
    'bankName': v(const ['bankDetails.bankName'], 'HDFC Bank Ltd'),
    'accountName': v(const ['bankDetails.accountName'], 'RPC Builders Supply Pvt Ltd'),
    'accountNumber': v(const ['bankDetails.accountNumber'], '50200088991122'),
    'ifscCode': v(const ['bankDetails.ifscCode'], 'HDFC0001428'),
    'branch': v(const ['bankDetails.branch'], 'Namakkal'),
    'upiId': v(const ['bankDetails.upiId'], 'rpcbuilders@hdfcbank'),
    'taxRate': tax.containsKey('taxRate') ? _plain(tax['taxRate']) : '18',
    'taxType': v(const ['taxDetails.taxType'], 'GST (9% CGST + 9% SGST)'),
    'footerText': v(const [
      'footerText',
    ], 'Thank you for your business with RPC Builders Supply! This is a computer generated invoice.'),
    'termsAndConditions': htmlTermsToEditorText(v(const ['termsAndConditions'], _defaultTerms)),
  };
}

String _joinAddress(Map<String, String> f) =>
    [f['street'], f['city'], f['state'], f['pincode']].where((s) => (s ?? '').trim().isNotEmpty).join(', ');

/// PUT /settings/invoice body, as the web builds it. `Number(v || 7)` makes a
/// due period of 0 or blank 7; a blank tax rate is 0.
Json invoicePayload(
  Map<String, String> f, {
  required String numbering,
  required bool enableTax,
  required String signature,
}) {
  String t(String key) => (f[key] ?? '').trim();
  num n(String key, num fallback) {
    final v = num.tryParse(t(key));
    return v == null || v == 0 ? fallback : v;
  }

  return {
    'companyName': t('companyName'),
    'tagline': t('tagline'),
    'logoUrl': t('logoUrl'),
    'authorizedSignatureUrl': signature,
    'gstin': t('gstin').toUpperCase(),
    'stateCode': t('stateCode'),
    'invoiceTitle': t('invoiceTitle'),
    'invoicePrefix': t('invoicePrefix'),
    'numberingFormat': numbering,
    'defaultDueDays': n('defaultDueDays', 7),
    'address': {
      'street': t('street'),
      'city': t('city'),
      'state': t('state'),
      'pincode': t('pincode'),
      'fullAddress': t('fullAddress').isNotEmpty ? t('fullAddress') : _joinAddress(f),
    },
    'contact': {'phone': t('phone'), 'email': t('email'), 'website': t('website')},
    'bankDetails': {
      'bankName': t('bankName'),
      'accountName': t('accountName'),
      'accountNumber': t('accountNumber'),
      'ifscCode': t('ifscCode').toUpperCase(),
      'branch': t('branch'),
      'upiId': t('upiId'),
    },
    'taxDetails': {'taxRate': n('taxRate', 0), 'taxType': t('taxType'), 'enableTax': enableTax},
    'footerText': t('footerText'),
    'termsAndConditions': normalizeTermsToHtml(t('termsAndConditions')),
  };
}

/// The web's `m1`: ₹ with Indian grouping, up to 3 decimals; '—' when empty.
String invoiceMoney(num? v) => v == null ? '—' : '₹${NumberFormat.decimalPattern('en_IN').format(v)}';

/// Rupees in words, Indian system (the web's `fQe`).
String amountInWords(num value) {
  final n = value.round();
  if (n <= 0) return 'Zero Rupees Only';
  const ones = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine'];
  const teens = [
    'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen', //
  ];
  const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
  String two(int v) {
    if (v == 0) return '';
    if (v < 10) return ones[v];
    if (v < 20) return teens[v - 10];
    return tens[v ~/ 10] + (v % 10 == 0 ? '' : ' ${ones[v % 10]}');
  }

  String three(int v) {
    final h = v ~/ 100, r = v % 100;
    var out = '';
    if (h > 0) {
      out += '${ones[h]} Hundred';
      if (r > 0) out += ' and ';
    }
    if (r > 0) out += two(r);
    return out;
  }

  final crore = n ~/ 10000000;
  var rest = n % 10000000;
  final lakh = rest ~/ 100000;
  rest %= 100000;
  final thousand = rest ~/ 1000;
  rest %= 1000;
  var words = '';
  if (crore > 0) words += '${three(crore)} Crore ';
  if (lakh > 0) words += '${three(lakh)} Lakh ';
  if (thousand > 0) words += '${three(thousand)} Thousand ';
  if (rest > 0) words += three(rest);
  return '${words.trim()} Rupees Only';
}

/// One parsed Terms & Conditions entry preserving its original structure:
/// [marker] is `'•'` for bullets, `'1.'` / `'2.'` for numbered points, or `null`
/// for headings / plain paragraphs.
typedef InvoiceTermEntry = ({String? marker, String text, bool isHeading});

/// Parses HTML (`<ul>`, `<ol>`, `<p>`, `<h1..6>`) or plain multiline text into
/// structured entries so headings, bullets, and numbered points render on the
/// invoice exactly as entered or pasted.
List<InvoiceTermEntry> invoiceTermsEntries(String terms) {
  final raw = terms.trim().isEmpty ? _defaultTerms : terms.trim();
  final hasHtml = RegExp(r'<(ol|ul|li|p|h[1-6])\b', caseSensitive: false).hasMatch(raw);
  if (!hasHtml) {
    final out = <InvoiceTermEntry>[];
    for (final line in raw.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty)) {
      final numMatch = RegExp(r'^(\d+)[.)]\s+([\s\S]+)$').firstMatch(line);
      final bulletMatch = RegExp(r'^(?:[•\-]|(?:\*(?!\*)))\s+([\s\S]+)$').firstMatch(line);
      if (numMatch != null) {
        out.add((marker: '${numMatch.group(1)}.', text: numMatch.group(2)!.trim(), isHeading: false));
      } else if (bulletMatch != null) {
        out.add((marker: '•', text: bulletMatch.group(1)!.trim(), isHeading: false));
      } else {
        out.add((marker: null, text: line, isHeading: false));
      }
    }
    return out;
  }

  final out = <InvoiceTermEntry>[];
  final topBlocks = RegExp(
    r'<(ol|ul|p|h[1-6])\b[^>]*>([\s\S]*?)</\1>',
    caseSensitive: false,
  ).allMatches(raw);

  for (final m in topBlocks) {
    final tag = (m.group(1) ?? '').toLowerCase();
    final inner = m.group(2) ?? '';
    if (tag == 'ol' || tag == 'ul') {
      final items = RegExp(r'<li\b[^>]*>([\s\S]*?)</li>', caseSensitive: false).allMatches(inner);
      var i = 0;
      for (final li in items) {
        i++;
        final cleaned = _inlineHtmlToEditor(li.group(1) ?? '').replaceFirst(RegExp(r'^\d+[.)]\s*'), '').trim();
        if (cleaned.isNotEmpty) {
          out.add((marker: tag == 'ol' ? '$i.' : '•', text: cleaned, isHeading: false));
        }
      }
    } else {
      final isH = tag.startsWith('h');
      final cleaned = _inlineHtmlToEditor(inner);
      if (cleaned.isNotEmpty) {
        final bulletMatch = RegExp(r'^(?:[•\-]|(?:\*(?!\*)))\s+([\s\S]+)$').firstMatch(cleaned);
        final numMatch = RegExp(r'^(\d+)[.)]\s+([\s\S]+)$').firstMatch(cleaned);
        if (bulletMatch != null) {
          out.add((marker: '•', text: bulletMatch.group(1)!.trim(), isHeading: isH));
        } else if (numMatch != null) {
          out.add((marker: '${numMatch.group(1)}.', text: numMatch.group(2)!.trim(), isHeading: isH));
        } else {
          out.add((marker: null, text: cleaned, isHeading: isH));
        }
      }
    }
  }

  if (out.isNotEmpty) return out;
  return [
    for (final line in stripTermsHtmlToText(raw).split('\n').where((l) => l.trim().isNotEmpty))
      (marker: null, text: line.trim(), isHeading: false),
  ];
}

/// Renders one [InvoiceTermEntry] with its optional bullet / number prefix and
/// inline **bold** / *italic* spans.
Widget buildInvoiceTermLine(
  InvoiceTermEntry entry, {
  required TextStyle style,
}) {
  final spans = <InlineSpan>[];
  var remaining = entry.text;
  final tokenRe = RegExp(r'\*\*(.+?)\*\*|\*([^*]+?)\*');
  var last = 0;
  for (final m in tokenRe.allMatches(remaining)) {
    if (m.start > last) {
      spans.add(TextSpan(text: remaining.substring(last, m.start)));
    }
    if (m.group(1) != null) {
      spans.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
    } else if (m.group(2) != null) {
      spans.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
    }
    last = m.end;
  }
  if (last < remaining.length) spans.add(TextSpan(text: remaining.substring(last)));

  final baseStyle = entry.isHeading ? style.copyWith(fontWeight: FontWeight.w700) : style;
  if (entry.marker == null) {
    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: entry.marker == '•' ? 14 : 24,
        child: Text(entry.marker!, style: baseStyle),
      ),
      Expanded(child: Text.rich(TextSpan(style: baseStyle, children: spans))),
    ],
  );
}

/// Plain-text term lines (without list markers or HTML tags).
List<String> invoiceTermsLines(String terms) =>
    invoiceTermsEntries(terms).map((e) => e.text).where((t) => t.isNotEmpty).toList();

/// Customer invoice template (`k4e`): branding, numbering, tax, address,
/// contacts, bank details, footer, signature and terms.
class InvoiceSettingsTab extends StatefulWidget {
  const InvoiceSettingsTab({super.key});

  @override
  State<InvoiceSettingsTab> createState() => _InvoiceSettingsTabState();
}

class _InvoiceSettingsTabState extends State<InvoiceSettingsTab> with AutomaticKeepAliveClientMixin {
  late final SettingsRepository _repo = SettingsRepository.of(context);
  final _form = GlobalKey<FormState>();
  final Map<String, TextEditingController> _c = {
    for (final k in invoiceFormText(const {}).keys) k: TextEditingController(),
  };
  String _numbering = 'PREFIX/YYYY/NNNNN';
  bool _enableTax = true;
  String _signature = '';
  bool _loaded = false;
  Object? _error;
  bool _saving = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _text => {for (final e in _c.entries) e.key: e.value.text};

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final s = await _repo.invoice();
      if (!mounted) return;
      invoiceFormText(s).forEach((k, value) => _c[k]!.text = value);
      final format = str(s, const ['numberingFormat']);
      setState(() {
        _numbering = _numberingFormats.containsKey(format) ? format : 'PREFIX/YYYY/NNNNN';
        _enableTax = pick(s, 'taxDetails.enableTax') != false;
        _signature = str(s, const ['authorizedSignatureUrl']);
        _loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      if (_loaded) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final msg = await _repo.saveInvoice(
        invoicePayload(_text, numbering: _numbering, enableTax: _enableTax, signature: _signature),
      );
      if (!mounted) return;
      showSnack(context, msg);
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickSignature() async {
    final picked = await pickImages();
    if (picked.isEmpty || !mounted) return;
    final file = picked.first;
    if (!file.isImage) {
      showSnack(context, 'Please select a valid image file (PNG, JPG, WebP, SVG).');
      return;
    }
    if (await file.length() > 2 * 1024 * 1024) {
      if (mounted) showSnack(context, 'Signature image must be smaller than 2 MB.');
      return;
    }
    final bytes = await file.file.readAsBytes();
    if (!mounted) return;
    setState(() => _signature = 'data:${mimeTypeFor(file.extension)};base64,${base64Encode(bytes)}');
  }

  void _preview() {
    final f = _text;
    showPanelSheet<void>(
      context,
      title: 'Invoice Template Live Preview',
      builder: (_) => InvoicePreview(
        settings: invoicePreviewSettings(f, numbering: _numbering, enableTax: _enableTax, signature: _signature),
        invoiceNumber: '${f['invoicePrefix']!.isEmpty ? 'RPC/INV' : f['invoicePrefix']}/2026/01042',
        dueDays: num.tryParse(f['defaultDueDays']!.trim()) ?? 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_loaded) {
      return _error != null
          ? MessageView.error(_error!, onRetry: _load)
          : const LoadingView(message: 'Loading invoice settings...');
    }
    final p = staffPermissions(context);
    final canUpdate =
        p.isSuperAdmin ||
        p.hasPermission(SettingsKeys.module, submodule: SettingsKeys.invoice, action: 'update') ||
        p.hasPermission(SettingsKeys.module, action: 'update');
    final c = context.panel;

    // PanelTextField skips its validator on empty input, so required fields
    // carry the web's own messages here.
    Widget field(
      String key,
      String label, {
      IconData? icon,
      String? required,
      int maxLines = 1,
      TextInputType? keyboard,
      String? hint,
      num? max,
    }) => TextFormField(
      controller: _c[key]!,
      enabled: canUpdate,
      maxLines: maxLines,
      keyboardType: keyboard ?? (maxLines > 1 ? TextInputType.multiline : null),
      textInputAction: maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
      decoration: InputDecoration(
        labelText: required == null ? label : '$label *',
        hintText: hint,
        alignLabelWithHint: maxLines > 1,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
      ),
      validator: (v) {
        final value = (v ?? '').trim();
        if (value.isEmpty) return required;
        if (max == null) return null;
        final n = num.tryParse(value);
        return n == null || n < 0 || n > max ? 'Enter a value between 0 and $max' : null;
      },
    );

    Widget help(String text) => Text(text, style: AppFonts.panel(size: 11.5, height: 1.4, color: c.textMuted));

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: Form(
              key: _form,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Invoice Settings & Template Configuration',
                              style: AppFonts.panel(size: 16, weight: FontWeight.w800, color: c.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            help(
                              'Configure your enterprise tax invoice headers, company branding, bank details, and '
                              'multiline Terms & Conditions.',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FormSection(
                    title: 'Company & Legal Branding',
                    icon: Icons.business_rounded,
                    children: [
                      field(
                        'companyName',
                        'Company Name (Header Title)',
                        icon: Icons.business_rounded,
                        required: 'Company name is required',
                        hint: 'e.g. RPC BUILDERS SUPPLY',
                      ),
                      field(
                        'tagline',
                        'Tagline / Business Subtitle',
                        icon: Icons.short_text_rounded,
                        hint: 'e.g. Materials • Logistics • Infrastructure Network',
                      ),
                      field(
                        'logoUrl',
                        'Company Logo URL',
                        icon: Icons.image_outlined,
                        keyboard: TextInputType.url,
                        hint: 'https://example.com/logo.png',
                      ),
                      help('Provide a publicly hosted HTTPS URL or CDN link for your logo image. Leaves default if blank.'),
                      field(
                        'gstin',
                        'GSTIN Number',
                        icon: Icons.verified_outlined,
                        required: 'GSTIN is required',
                        hint: 'e.g. 33AAACR1234F1Z5',
                      ),
                      field('stateCode', 'State & State Code', icon: Icons.map_outlined, hint: 'e.g. 33 (Tamil Nadu)'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FormSection(
                    title: 'Invoice Format & Numbering',
                    icon: Icons.format_list_numbered_rounded,
                    children: [
                      field(
                        'invoiceTitle',
                        'Invoice Document Title',
                        icon: Icons.title_rounded,
                        required: 'Invoice title is required',
                        hint: 'e.g. TAX INVOICE',
                      ),
                      field(
                        'invoicePrefix',
                        'Invoice Number Prefix',
                        icon: Icons.tag_rounded,
                        required: 'Prefix is required',
                        hint: 'e.g. RPC/INV',
                      ),
                      PanelDropdown<String>(
                        key: ValueKey('numbering-$_numbering'),
                        label: 'Invoice Numbering Pattern',
                        value: _numbering,
                        items: _numberingFormats.keys.toList(),
                        itemLabel: (k) => _numberingFormats[k]!,
                        icon: Icons.format_list_numbered_rounded,
                        onChanged: canUpdate ? (v) => setState(() => _numbering = v ?? _numbering) : null,
                      ),
                      field(
                        'defaultDueDays',
                        'Default Due Period (Days)',
                        icon: Icons.event_available_outlined,
                        required: 'Due days is required',
                        keyboard: TextInputType.number,
                        max: 365,
                      ),
                      field(
                        'taxRate',
                        'Default Tax Rate (%)',
                        icon: Icons.percent_rounded,
                        required: 'Tax rate is required',
                        keyboard: const TextInputType.numberWithOptions(decimal: true),
                        max: 100,
                      ),
                      field(
                        'taxType',
                        'Tax Designation',
                        icon: Icons.receipt_outlined,
                        hint: 'e.g. GST (9% CGST + 9% SGST)',
                      ),
                      PanelSwitchTile(
                        label: 'Enable Tax Breakdown',
                        subtitle: _enableTax ? 'Active' : 'Off',
                        value: _enableTax,
                        onChanged: canUpdate ? (v) => setState(() => _enableTax = v) : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FormSection(
                    title: 'Registered Office Address & Contacts',
                    icon: Icons.place_outlined,
                    children: [
                      field('street', 'Street Address', icon: Icons.signpost_outlined, hint: 'e.g. 124, Trichy Main Road'),
                      field('city', 'City', icon: Icons.location_city_rounded, hint: 'e.g. Namakkal'),
                      field('state', 'State', icon: Icons.map_outlined, hint: 'e.g. Tamil Nadu'),
                      field(
                        'pincode',
                        'Pincode',
                        icon: Icons.pin_drop_outlined,
                        keyboard: TextInputType.number,
                        hint: 'e.g. 637001',
                      ),
                      field(
                        'fullAddress',
                        'Full Formatted Address (Header Print)',
                        icon: Icons.notes_rounded,
                        hint: '124, Trichy Main Road, Namakkal, Tamil Nadu - 637001',
                      ),
                      field(
                        'phone',
                        'Billing Phone',
                        icon: RpcIcons.call,
                        keyboard: TextInputType.phone,
                        hint: '+91 98765 43210',
                      ),
                      field(
                        'email',
                        'Billing Email',
                        icon: RpcIcons.mail,
                        keyboard: TextInputType.emailAddress,
                        hint: 'billing@rpcbuilders.com',
                      ),
                      field(
                        'website',
                        'Company Website',
                        icon: Icons.language_rounded,
                        keyboard: TextInputType.url,
                        hint: 'www.rpcbuilders.com',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FormSection(
                    title: 'Official Bank Details for Remittance',
                    icon: Icons.account_balance_outlined,
                    children: [
                      field(
                        'accountName',
                        'Beneficiary / Account Name',
                        icon: Icons.badge_outlined,
                        required: 'Account name is required',
                        hint: 'e.g. RPC Builders Supply Pvt Ltd',
                      ),
                      field(
                        'bankName',
                        'Bank Name',
                        icon: Icons.account_balance_outlined,
                        required: 'Bank name is required',
                        hint: 'e.g. HDFC Bank Ltd',
                      ),
                      field(
                        'accountNumber',
                        'Account Number',
                        icon: Icons.numbers_rounded,
                        required: 'Account number is required',
                        keyboard: TextInputType.number,
                        hint: 'e.g. 50200088991122',
                      ),
                      field(
                        'ifscCode',
                        'IFSC Code',
                        icon: Icons.qr_code_2_rounded,
                        required: 'IFSC is required',
                        hint: 'e.g. HDFC0001428',
                      ),
                      field('branch', 'Branch Name', icon: Icons.store_mall_directory_outlined, hint: 'e.g. Namakkal Branch'),
                      field('upiId', 'UPI ID / VPA (Optional)', icon: Icons.qr_code_rounded, hint: 'e.g. rpcbuilders@hdfcbank'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FormSection(
                    title: 'Invoice Footer & Terms and Conditions',
                    icon: Icons.gavel_rounded,
                    children: [
                      field(
                        'footerText',
                        'Invoice Footer Disclaimer Text',
                        icon: Icons.short_text_rounded,
                        hint: 'e.g. Thank you for your business! This is a computer generated invoice.',
                      ),
                      Text(
                        'Authorized Signature (Image Upload)',
                        style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
                      ),
                      help(
                        'Uploaded signature image appears above Authorized Signatory on generated Customer RFQ & '
                        'Sales invoices.',
                      ),
                      if (canUpdate)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _pickSignature,
                              icon: const Icon(Icons.upload_rounded, size: 18),
                              label: Text(_signature.isEmpty ? 'Upload Signature Image' : 'Change Signature Image'),
                            ),
                            if (_signature.isNotEmpty)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                                onPressed: () => setState(() => _signature = ''),
                                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                label: const Text('Remove Signature'),
                              ),
                          ],
                        ),
                      if (_signature.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 240, maxHeight: 90),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFCBD5E1)),
                            ),
                            child: AppNetworkImage(_signature, fit: BoxFit.contain),
                          ),
                        ),
                      _TermsNumberedEditor(
                        controller: _c['termsAndConditions']!,
                        enabled: canUpdate,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        SubmitBar(
          label: canUpdate ? 'Save' : 'Live Preview',
          icon: canUpdate ? Icons.save_outlined : Icons.visibility_outlined,
          loading: _saving,
          onPressed: canUpdate ? _save : _preview,
          secondary: canUpdate
              ? OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _preview,
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Live Preview', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
                )
              : null,
        ),
      ],
    );
  }
}

/// The settings the web's "Live Preview" renders (`b()` in `k4e`): the form
/// with its fallbacks.
Json invoicePreviewSettings(
  Map<String, String> f, {
  required String numbering,
  required bool enableTax,
  required String signature,
}) {
  String v(String key, String fallback) => (f[key] ?? '').isEmpty ? fallback : f[key]!;
  return {
    'companyName': v('companyName', 'RPC BUILDERS SUPPLY'),
    'tagline': v('tagline', 'Materials • Logistics • Infrastructure Network'),
    'logoUrl': f['logoUrl'] ?? '',
    'authorizedSignatureUrl': signature,
    'gstin': v('gstin', '33AAACR1234F1Z5'),
    'stateCode': v('stateCode', '33 (Tamil Nadu)'),
    'invoiceTitle': v('invoiceTitle', 'TAX INVOICE'),
    'invoicePrefix': v('invoicePrefix', 'RPC/INV'),
    'numberingFormat': numbering,
    'address': {'fullAddress': v('fullAddress', _joinAddress(f))},
    'contact': {
      'phone': v('phone', '+91 98765 43210'),
      'email': v('email', 'billing@rpcbuilders.com'),
      'website': v('website', 'www.rpcbuilders.com'),
    },
    'bankDetails': {
      'bankName': v('bankName', 'HDFC Bank Ltd'),
      'accountName': v('accountName', 'RPC Builders Supply Pvt Ltd'),
      'accountNumber': v('accountNumber', '50200088991122'),
      'ifscCode': v('ifscCode', 'HDFC0001428'),
      'branch': v('branch', 'Namakkal'),
      'upiId': v('upiId', 'rpcbuilders@hdfcbank'),
    },
    'taxDetails': {
      'taxRate': num.tryParse(f['taxRate'] ?? '') ?? 18,
      'taxType': f['taxType'] ?? '',
      'enableTax': enableTax,
    },
    'footerText': v('footerText', 'This is a computer generated invoice'),
    'termsAndConditions': normalizeTermsToHtml(f['termsAndConditions'] ?? ''),
  };
}

/// Normalizes item unit strings to the same display label as `InvoiceTemplate.jsx`.
String formatInvoiceUnitOfMeasure(Json item) {
  final raw = str(item, const ['unitOfMeasure', 'uom', 'unit', 'pricingUnit']).trim();
  if (raw.isEmpty) return 'Piece';
  final stripped = raw.replaceFirst(RegExp(r'^per\s+', caseSensitive: true), '').trim();
  if (stripped.isEmpty) return 'Piece';
  if (RegExp(r'^(piece|pieces|pc|pcs)$', caseSensitive: false).hasMatch(stripped)) return 'Piece';
  return stripped[0].toUpperCase() + stripped.substring(1);
}

class _InvoiceWavePainter extends CustomPainter {
  const _InvoiceWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(w * (200 / 1200), h * (80 / 120), w * (420 / 1200), h * (110 / 120), w * (650 / 1200), h * (60 / 120))
      ..cubicTo(w * (880 / 1200), h * (10 / 120), w * (1050 / 1200), h * (75 / 120), w, h * (30 / 120))
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Shared blue-wave invoice & quotation template matching `InvoiceTemplate.jsx`.
class InvoiceDocumentCard extends StatelessWidget {
  const InvoiceDocumentCard({
    super.key,
    required this.invoice,
    this.customer = const {},
    this.settings,
  });

  final Json invoice;
  final Json customer;
  final Json? settings;

  static num _numVal(Object? v, [num fallback = 0]) {
    if (v is num) return v.isFinite ? v : fallback;
    if (v is String) {
      final parsed = num.tryParse(v.trim());
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return fallback;
  }

  static String _formatDateText(Object? v) {
    final s = v == null ? '' : '$v'.trim();
    if (s.isEmpty) return '';
    if (RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(s)) return s.substring(0, 10);
    return s;
  }

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF0F172A);
    const body = Color(0xFF334155);
    const muted = Color(0xFF64748B);
    const navy = Color(0xFF0B3B60);
    const line = Color(0xFFE2E8F0);
    const tableBorder = Color(0xFFCBD5E1);

    final rawSnapshot = asJson(invoice['settingsSnapshot']);
    final fallbackSettings = settings ?? const <String, dynamic>{};
    final snapshot = <String, dynamic>{...fallbackSettings, ...rawSnapshot};

    String snap(List<String> paths, String fallback) {
      final v = str(snapshot, paths);
      return v.isNotEmpty ? v : fallback;
    }

    TextStyle t(double size, {FontWeight weight = FontWeight.w400, Color color = ink, TextAlign? align}) =>
        AppFonts.panel(size: size, weight: weight, color: color);

    final companyName = snap(const ['companyName'], 'RPC BUILDERS SUPPLY');
    final tagline = snap(const ['tagline'], 'Materials • Logistics • Infrastructure Network');
    final isoNumber = snap(const ['isoNumber'], str(invoice, const ['isoNumber'], 'ISO 9001:2015'));
    final logoUrl = snap(const ['logoUrl'], '');
    final companyAddress = str(snapshot, const ['address.fullAddress']).isNotEmpty
        ? str(snapshot, const ['address.fullAddress'])
        : (snapshot['address'] is String && (snapshot['address'] as String).trim().isNotEmpty
              ? (snapshot['address'] as String).trim()
              : '124, Trichy Main Road, Namakkal, Tamil Nadu - 637001');
    final companyGstin = snap(const ['gstin'], '33AAACR1234F1Z5');
    final stateCode = snap(const ['stateCode'], '33 (Tamil Nadu)');
    final companyPhone = snap(const ['contact.phone', 'phone'], '+91 98765 43210');
    final companyEmail = snap(const ['contact.email', 'email'], 'billing@rpcbuilders.com');
    final companyWebsite = snap(const ['contact.website', 'website'], 'www.rpcbuilders.com');
    final invoiceTitle = str(invoice, const ['invoiceTitle']).isNotEmpty
        ? str(invoice, const ['invoiceTitle'])
        : snap(const ['invoiceTitle'], 'INVOICE');
    final isQuotation = invoiceTitle.toLowerCase().contains('quotation') || invoice['isQuotation'] == true;
    final footerText = snap(const ['footerText'], 'This is a computer generated invoice');
    final authorizedSignatureUrl = [
      str(snapshot, const ['authorizedSignatureUrl']),
      str(fallbackSettings, const ['authorizedSignatureUrl']),
      str(invoice, const ['authorizedSignatureUrl']),
    ].firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final generatedBy = str(invoice, const ['generatedBy']);
    final generatedByPhone = str(invoice, const ['generatedByPhone', 'generatedByMobile']);

    final bankName = snap(const ['bankDetails.bankName'], 'HDFC Bank Ltd');
    final accountName = snap(const ['bankDetails.accountName'], 'RPC Builders Supply Pvt Ltd');
    final accountNumber = snap(const ['bankDetails.accountNumber'], '50200088991122');
    final ifscCode = snap(const ['bankDetails.ifscCode'], 'HDFC0001428');
    final upiId = snap(const ['bankDetails.upiId'], 'rpcbuilders@hdfcbank');

    final invNumber = str(
      invoice,
      const ['invoiceNumber'],
      'INV-${str(customer, const ['customerId', 'id'], '12345-1')}',
    );
    final now = DateTime.now();
    final invDate = [
      _formatDateText(invoice['invoiceDate']),
      _formatDateText(invoice['generatedAt']),
    ].firstWhere((s) => s.isNotEmpty, orElse: () => DateFormat('dd MMM yyyy').format(now));
    final dueDate = [
      _formatDateText(invoice['dueDate']),
    ].firstWhere(
      (s) => s.isNotEmpty,
      orElse: () => DateFormat('dd MMM yyyy').format(now.add(const Duration(days: 7))),
    );

    final custData = invoice['customer'] is Map ? asJson(invoice['customer']) : customer;
    final custName = str(custData, const ['name', 'customerName'], 'Estelle Darcy');
    final custCompany = str(custData, const ['company', 'companyName']);
    final custMobile = str(custData, const ['mobile', 'phone'], '+123-456-7890');
    final custEmail = str(custData, const ['email'], '-');
    final rawCustAddr = str(custData, const ['address', 'deliveryAddress', 'location']);
    final custAddress = rawCustAddr.isNotEmpty
        ? rawCustAddr
        : [
            str(custData, const ['district']),
            str(custData, const ['state']),
            str(custData, const ['pincode']),
          ].where((s) => s.isNotEmpty).join(', ');
    final custGst = str(custData, const ['gst', 'gstin', 'gstNumber']);

    final parsedItems = asJsonList(invoice['items']);
    final items = parsedItems.isNotEmpty
        ? parsedItems
        : <Json>[
            {
              'name': str(customer, const ['product'], 'Construction Material Supply'),
              'specs': str(customer, const ['requirement']),
              'quantity': _numVal(customer['quantity'], 1),
              'unit': 'unit',
              'unitPrice': _numVal(invoice['totalAmount'] ?? customer['totalAmount']),
              'amount': _numVal(invoice['totalAmount'] ?? customer['totalAmount']),
            },
          ];

    final totalAmount = _numVal(invoice['totalAmount'] ?? customer['totalAmount']);
    final paidAmount = _numVal(invoice['paidAmount'] ?? customer['paidAmount']);
    final balanceAmount = (totalAmount - paidAmount) > 0 ? (totalAmount - paidAmount) : 0;

    final subtotal = invoice['subtotal'] != null
        ? _numVal(invoice['subtotal'])
        : (totalAmount / 1.18 * 100).round() / 100;
    final taxAmount = invoice['taxAmount'] != null
        ? _numVal(invoice['taxAmount'])
        : ((totalAmount - subtotal) * 100).round() / 100;
    final cgstAmount = invoice['cgstAmount'] != null
        ? _numVal(invoice['cgstAmount'])
        : (taxAmount / 2 * 100).round() / 100;
    final sgstAmount = invoice['sgstAmount'] != null
        ? _numVal(invoice['sgstAmount'])
        : ((taxAmount - cgstAmount) * 100).round() / 100;
    final freightAmount = _numVal(invoice['freightAmount']);

    final itemGstRates = <num>{
      for (final it in items)
        if ((it['gstPercent'] ?? it['gstRate']) != null && '${it['gstPercent'] ?? it['gstRate']}'.trim().isNotEmpty)
          _numVal(it['gstPercent'] ?? it['gstRate']),
    };
    num? effectiveGstRate;
    if (itemGstRates.length == 1) {
      effectiveGstRate = itemGstRates.first;
    } else if (itemGstRates.isEmpty) {
      if (invoice['taxRate'] != null && '${invoice['taxRate']}'.trim().isNotEmpty) {
        effectiveGstRate = _numVal(invoice['taxRate']);
      } else if (subtotal > 0 && taxAmount > 0) {
        effectiveGstRate = ((taxAmount / subtotal) * 100 * 100).round() / 100;
      } else if (taxAmount > 0) {
        effectiveGstRate = 18;
      } else {
        effectiveGstRate = 0;
      }
    }
    String fmtPct(num v) => v == v.truncateToDouble() ? '${v.toInt()}' : '$v';
    final halfRate = effectiveGstRate == null ? null : ((effectiveGstRate / 2) * 100).round() / 100;
    final cgstLabel = halfRate != null ? 'CGST (${fmtPct(halfRate)}%)' : 'CGST';
    final sgstLabel = halfRate != null ? 'SGST (${fmtPct(halfRate)}%)' : 'SGST';

    final rawTerms = [
      str(snapshot, const ['termsAndConditions']),
      str(invoice, const ['termsAndConditions']),
    ].firstWhere((s) => s.isNotEmpty, orElse: () => _defaultTerms);
    final termEntries = invoiceTermsEntries(rawTerms);

    Widget amountRow(String label, num value, {Color color = const Color(0xFF475569), FontWeight? weight}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: t(12, color: color, weight: weight ?? FontWeight.w400))),
          Text(invoiceMoney(value), style: t(12, color: color, weight: weight ?? FontWeight.w400)),
        ],
      ),
    );

    Widget payRow(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 78, child: Text(label, style: t(11.5, weight: FontWeight.w600, color: body))),
          Expanded(child: Text(value, style: t(11.5, color: const Color(0xFF475569)))),
        ],
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Blue Wave Header Banner
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0B3B60), Color(0xFF084C8D), Color(0xFF00569E)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                    child: LayoutBuilder(
                      builder: (_, constraints) {
                        final wide = constraints.maxWidth >= 460;
                        final brand = Row(
                          mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.95),
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: const [
                                  BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 3)),
                                ],
                              ),
                              child: logoUrl.isEmpty
                                  ? Image.asset('assets/images/logo.png', fit: BoxFit.contain)
                                  : AppNetworkImage(logoUrl, fit: BoxFit.contain),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    invoiceTitle.toUpperCase(),
                                    style: t(19, weight: FontWeight.w900, color: Colors.white),
                                  ),
                                  if (tagline.isNotEmpty)
                                    Text(
                                      tagline,
                                      style: t(10.5, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.85)),
                                    ),
                                  if (isoNumber.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        isoNumber,
                                        style: t(10.5, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.92)),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        );
                        final numberBlock = Column(
                          crossAxisAlignment: wide ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                          children: [
                            Text('NO: $invNumber', style: t(13.5, weight: FontWeight.w800, color: Colors.white)),
                            if (companyGstin.isNotEmpty)
                              Text(
                                'GSTIN: $companyGstin',
                                style: t(10.5, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.82)),
                              ),
                          ],
                        );
                        if (wide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: brand),
                              const SizedBox(width: 12),
                              numberBlock,
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            brand,
                            const SizedBox(height: 10),
                            numberBlock,
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(
                    height: 22,
                    child: CustomPaint(painter: _InvoiceWavePainter()),
                  ),
                ],
              ),
            ),

            // 2. Body Content
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Bill To (Left) & From (Right)
                  LayoutBuilder(
                    builder: (_, constraints) {
                      final billTo = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Bill To:', style: t(13.5, weight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(custName, style: t(13, weight: FontWeight.w700, color: const Color(0xFF1E293B))),
                          if (custCompany.isNotEmpty)
                            Text(custCompany, style: t(11.5, weight: FontWeight.w600, color: const Color(0xFF475569))),
                          Text(custMobile, style: t(11.5, color: muted)),
                          if (custAddress.isNotEmpty) Text(custAddress, style: t(11.5, color: muted)),
                          if (custEmail.isNotEmpty && custEmail != '-') Text(custEmail, style: t(11, color: muted)),
                          if (custGst.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text.rich(
                                TextSpan(
                                  style: t(11, color: const Color(0xFF475569)),
                                  children: [
                                    const TextSpan(text: 'GSTIN: ', style: TextStyle(fontWeight: FontWeight.w700)),
                                    TextSpan(text: custGst),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                      final sideBySide = constraints.maxWidth >= 320;
                      final fromBlock = Column(
                        crossAxisAlignment: sideBySide ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                        children: [
                          Text('From:', style: t(13.5, weight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(
                            companyName,
                            textAlign: sideBySide ? TextAlign.right : TextAlign.left,
                            style: t(13, weight: FontWeight.w700, color: const Color(0xFF1E293B)),
                          ),
                          Text(
                            companyPhone,
                            textAlign: sideBySide ? TextAlign.right : TextAlign.left,
                            style: t(11.5, color: muted),
                          ),
                          Text(
                            companyAddress,
                            textAlign: sideBySide ? TextAlign.right : TextAlign.left,
                            style: t(11.5, color: muted),
                          ),
                          Text(
                            '$companyEmail${companyWebsite.isEmpty ? '' : ' • $companyWebsite'}',
                            textAlign: sideBySide ? TextAlign.right : TextAlign.left,
                            style: t(11, color: muted),
                          ),
                          if (stateCode.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text.rich(
                                textAlign: sideBySide ? TextAlign.right : TextAlign.left,
                                TextSpan(
                                  style: t(11, color: const Color(0xFF475569)),
                                  children: [
                                    const TextSpan(text: 'State: ', style: TextStyle(fontWeight: FontWeight.w700)),
                                    TextSpan(text: stateCode),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                      if (sideBySide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: billTo),
                            const SizedBox(width: 14),
                            Expanded(child: fromBlock),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [billTo, const SizedBox(height: 14), fromBlock],
                      );
                    },
                  ),
                  const Divider(color: line, height: 24),

                  // Date & Due Date Row
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      Text.rich(
                        TextSpan(
                          style: t(12.5, color: body),
                          children: [
                            const TextSpan(text: 'Date: ', style: TextStyle(fontWeight: FontWeight.w700)),
                            TextSpan(text: invDate),
                          ],
                        ),
                      ),
                      if (dueDate.isNotEmpty)
                        Text.rich(
                          TextSpan(
                            style: t(12.5, color: muted),
                            children: [
                              const TextSpan(text: 'Due Date: ', style: TextStyle(fontWeight: FontWeight.w700)),
                              TextSpan(text: dueDate),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Items Table (Description | Qty | Unit of Measure | Price | Total)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: tableBorder),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: LayoutBuilder(
                        builder: (_, constraints) {
                          final tableWidth = constraints.maxWidth > 500 ? constraints.maxWidth : 500.0;
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: tableWidth,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    color: navy,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 4,
                                          child: Text('Description', style: t(11.5, weight: FontWeight.w700, color: Colors.white)),
                                        ),
                                        SizedBox(
                                          width: 48,
                                          child: Text(
                                            'Qty',
                                            textAlign: TextAlign.center,
                                            style: t(11.5, weight: FontWeight.w700, color: Colors.white),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 104,
                                          child: Text(
                                            'Unit of Measure',
                                            textAlign: TextAlign.center,
                                            style: t(11.5, weight: FontWeight.w700, color: Colors.white),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 78,
                                          child: Text(
                                            'Price',
                                            textAlign: TextAlign.right,
                                            style: t(11.5, weight: FontWeight.w700, color: Colors.white),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 84,
                                          child: Text(
                                            'Total',
                                            textAlign: TextAlign.right,
                                            style: t(11.5, weight: FontWeight.w700, color: Colors.white),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  for (var i = 0; i < items.length; i++)
                                    () {
                                      final it = items[i];
                                      final qty = _numVal(it['quantity'], 1);
                                      final unitPrice = _numVal(it['unitPrice'] ?? it['price']);
                                      final lineTotal = _numVal(it['amount']) != 0
                                          ? _numVal(it['amount'])
                                          : unitPrice * (qty == 0 ? 1 : qty);
                                      final specs = str(it, const ['specs', 'specsSummary']);
                                      final orderNum = str(it, const ['orderNumber']);
                                      return Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          border: i == items.length - 1
                                              ? null
                                              : const Border(bottom: BorderSide(color: tableBorder)),
                                        ),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              flex: 4,
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    str(it, const ['name'], 'Material Item'),
                                                    style: t(12, weight: FontWeight.w600),
                                                  ),
                                                  if (specs.isNotEmpty) Text(specs, style: t(10.5, color: muted)),
                                                  if (orderNum.isNotEmpty)
                                                    Text(
                                                      'Order Ref: $orderNum',
                                                      style: t(10.5, weight: FontWeight.w500, color: const Color(0xFF0369A1)),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            SizedBox(
                                              width: 48,
                                              child: Text(
                                                qty == qty.truncateToDouble() ? '${qty.toInt()}' : '$qty',
                                                textAlign: TextAlign.center,
                                                style: t(12, weight: FontWeight.w600, color: body),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 104,
                                              child: Text(
                                                formatInvoiceUnitOfMeasure(it),
                                                textAlign: TextAlign.center,
                                                style: t(12, weight: FontWeight.w500, color: body),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 78,
                                              child: Text(
                                                invoiceMoney(unitPrice > 0 ? unitPrice : 0),
                                                textAlign: TextAlign.right,
                                                style: t(12, color: body),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 84,
                                              child: Text(
                                                invoiceMoney(lineTotal),
                                                textAlign: TextAlign.right,
                                                style: t(12, weight: FontWeight.w700),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }(),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Totals Summary + Navy Grand Total Bar
                  if (cgstAmount > 0 || sgstAmount > 0) ...[
                    amountRow('Taxable Amount', subtotal),
                    if (cgstAmount > 0) amountRow(cgstLabel, cgstAmount),
                    if (sgstAmount > 0) amountRow(sgstLabel, sgstAmount),
                  ],
                  if (freightAmount > 0) amountRow('Freight / Delivery', freightAmount),
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(4)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('Grand Total', style: t(14, weight: FontWeight.w700, color: Colors.white)),
                        ),
                        Text(invoiceMoney(totalAmount), style: t(15.5, weight: FontWeight.w800, color: Colors.white)),
                      ],
                    ),
                  ),
                  if (!isQuotation && (paidAmount > 0 || balanceAmount > 0)) ...[
                    const SizedBox(height: 8),
                    if (paidAmount > 0)
                      amountRow('Amount Paid', paidAmount, color: const Color(0xFF15803D), weight: FontWeight.w600),
                    amountRow(
                      'Balance Due',
                      balanceAmount,
                      color: balanceAmount > 0 ? const Color(0xFFB91C1C) : const Color(0xFF15803D),
                      weight: FontWeight.w800,
                    ),
                  ],
                  const SizedBox(height: 10),

                  // Amount in Words
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: line),
                    ),
                    child: Text.rich(
                      TextSpan(
                        style: t(11.5, color: body),
                        children: [
                          const TextSpan(
                            text: 'Amount in Words: ',
                            style: TextStyle(fontWeight: FontWeight.w700, color: navy),
                          ),
                          TextSpan(text: amountInWords(totalAmount)),
                        ],
                      ),
                    ),
                  ),
                  const Divider(color: line, height: 26),

                  // Terms & Conditions
                  if (termEntries.isNotEmpty) ...[
                    Text('Terms & Conditions:', style: t(13.5, weight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    for (final entry in termEntries)
                      Padding(
                        padding: EdgeInsets.only(bottom: entry.marker == null ? 4 : 3, top: entry.marker == null ? 4 : 0),
                        child: buildInvoiceTermLine(
                          entry,
                          style: t(
                            11,
                            color: entry.marker == null ? body : muted,
                            weight: entry.marker == null ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                  ],

                  // Payment Information
                  Text('Payment Information:', style: t(13.5, weight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  payRow('Bank:', bankName),
                  payRow('No Bank:', '$accountNumber${ifscCode.isEmpty ? '' : ' (IFSC: $ifscCode)'}'),
                  if (accountName.isNotEmpty) payRow('A/C Name:', accountName),
                  if (upiId.isNotEmpty) payRow('UPI ID:', upiId),
                  payRow('Email:', companyEmail),
                  const SizedBox(height: 16),

                  if (generatedBy.isNotEmpty) ...[
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: line),
                        ),
                        child: Column(
                          children: [
                            Text('Generated by: $generatedBy', style: t(11, weight: FontWeight.w700, color: navy)),
                            if (generatedByPhone.isNotEmpty)
                              Text('Contact: $generatedByPhone', style: t(10.5, weight: FontWeight.w600, color: body)),
                          ],
                        ),
                      ),
                    ),
                  ],

                  Text(
                    'Thank You!',
                    textAlign: TextAlign.center,
                    style: t(21, weight: FontWeight.w800, color: navy),
                  ),
                  SizedBox(height: authorizedSignatureUrl.isEmpty ? 34 : 8),
                  if (authorizedSignatureUrl.isNotEmpty)
                    Center(
                      child: SizedBox(
                        width: 170,
                        height: 54,
                        child: AppNetworkImage(authorizedSignatureUrl, fit: BoxFit.contain),
                      ),
                    ),
                  Center(
                    child: Container(
                      width: 200,
                      padding: const EdgeInsets.only(top: 6),
                      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF94A3B8)))),
                      child: Text(
                        'Authorized Signatory',
                        textAlign: TextAlign.center,
                        style: t(11, weight: FontWeight.w600, color: const Color(0xFF475569)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    footerText,
                    textAlign: TextAlign.center,
                    style: t(9.5, color: const Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The web's sample invoice (`w2` with `k4e`'s sample customer and items).
class InvoicePreview extends StatelessWidget {
  const InvoicePreview({super.key, required this.settings, required this.invoiceNumber, required this.dueDays});

  final Json settings;
  final String invoiceNumber;
  final num dueDays;

  static const _items = [
    (
      'Ultratech Super Cement (PPC Grade 53)',
      '50 Kg Bags • IS 1489 Compliant',
      250,
      'bags',
      380,
      95000,
    ),
    ('TMT Steel Rebars Fe 550D (12mm)', 'Tata Tiscon • Primary Billet Make', 2, 'tons', 62500, 125000),
    ('M-Sand Premium Concrete Grade', 'Washed Double-screened • 0-4.75mm', 3, 'loads', 14500, 43500),
  ];
  static const _total = 263500;
  static const _paid = 100000;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final due = now.add(Duration(days: (dueDays == 0 ? 7 : dueDays).toInt()));
    final date = DateFormat('dd MMM yyyy');
    final taxable = (_total / 1.18 * 100).round() / 100;
    final tax = ((_total - taxable) * 100).round() / 100;
    final cgst = (tax / 2 * 100).round() / 100;
    final sgst = ((tax - cgst) * 100).round() / 100;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(alignment: Alignment.centerLeft, child: Pill('Sample Render', color: Color(0xFFEA580C), dense: true)),
        const SizedBox(height: 10),
        InvoiceDocumentCard(
          settings: settings,
          invoice: {
            'invoiceNumber': invoiceNumber,
            'invoiceDate': date.format(now),
            'dueDate': date.format(due),
            'totalAmount': _total,
            'paidAmount': _paid,
            'subtotal': taxable,
            'taxAmount': tax,
            'cgstAmount': cgst,
            'sgstAmount': sgst,
            'taxRate': 18,
            'items': [
              for (final (name, specs, qty, unit, price, amount) in _items)
                {
                  'name': name,
                  'specs': specs,
                  'quantity': qty,
                  'unit': unit,
                  'unitPrice': price,
                  'amount': amount,
                  'orderNumber': 'SO-2026-00108',
                },
            ],
          },
          customer: const {
            'name': 'Sample Construction Ltd',
            'company': 'Sample Infrastructure Ltd',
            'mobile': '+91 94433 22110',
            'address': '45, Industrial Estate, Salem Road, Tamil Nadu - 636004',
            'email': 'accounts@sampleconstruction.in',
            'gst': '33AABCS9988D1Z2',
          },
        ),
      ],
    );
  }
}

/// Web-parity numbered-list terms editor matching `TermsTipTapEditor.jsx`:
/// toolbar (`Numbered List`, `B`, `I`, Undo / Redo) + bordered multiline editor
/// + `"Terms and Conditions are required"` validation below the box.
class _TermsNumberedEditor extends StatefulWidget {
  const _TermsNumberedEditor({required this.controller, required this.enabled});

  final TextEditingController controller;
  final bool enabled;

  @override
  State<_TermsNumberedEditor> createState() => _TermsNumberedEditorState();
}

class _TermsNumberedEditorState extends State<_TermsNumberedEditor> {
  final List<String> _undo = [];
  final List<String> _redo = [];
  late String _lastValue = widget.controller.text;
  bool _internalEdit = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final next = widget.controller.text;
    if (_internalEdit || next == _lastValue) return;
    _undo.add(_lastValue);
    if (_undo.length > 50) _undo.removeAt(0);
    _redo.clear();
    _lastValue = next;
    if (mounted) setState(() {});
  }

  void _applyText(String next, {TextSelection? selection, FormFieldState<String>? field}) {
    _internalEdit = true;
    _undo.add(_lastValue);
    if (_undo.length > 50) _undo.removeAt(0);
    _redo.clear();
    _lastValue = next;
    widget.controller.value = TextEditingValue(
      text: next,
      selection: selection ?? TextSelection.collapsed(offset: next.length),
    );
    _internalEdit = false;
    field?.didChange(next);
    setState(() {});
  }

  bool get _isNumbered {
    final lines = _selectedLinesOrAll();
    return lines.isNotEmpty && lines.every((l) => RegExp(r'^\d+[.)]\s*').hasMatch(l));
  }

  bool get _isBulleted {
    final lines = _selectedLinesOrAll();
    return lines.isNotEmpty && lines.every((l) => RegExp(r'^(?:[•\-]|(?:\*(?!\*)))\s+').hasMatch(l));
  }

  ({int startLine, int endLine, List<String> allLines}) _selectedLineRange() {
    final text = widget.controller.text;
    final lines = text.split('\n');
    final sel = widget.controller.selection;
    if (!sel.isValid) return (startLine: 0, endLine: lines.length - 1, allLines: lines);
    final a = sel.start <= sel.end ? sel.start : sel.end;
    final b = sel.start <= sel.end ? sel.end : sel.start;
    int lineAt(int offset) {
      var pos = 0;
      for (var i = 0; i < lines.length; i++) {
        pos += lines[i].length;
        if (offset <= pos) return i;
        pos += 1; // newline
      }
      return lines.length - 1;
    }

    return (startLine: lineAt(a.clamp(0, text.length)), endLine: lineAt(b.clamp(0, text.length)), allLines: lines);
  }

  List<String> _selectedLinesOrAll() {
    final range = _selectedLineRange();
    final sel = widget.controller.selection;
    final target = (sel.isValid && sel.isCollapsed && range.allLines.length > 1)
        ? [range.allLines[range.startLine]]
        : range.allLines.sublist(range.startLine, range.endLine + 1);
    return target.map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  }

  void _toggleListMode({required bool numbered, required FormFieldState<String> field}) {
    final range = _selectedLineRange();
    final sel = widget.controller.selection;
    final startIdx = sel.isValid ? range.startLine : 0;
    final endIdx = sel.isValid ? range.endLine : range.allLines.length - 1;
    final all = [...range.allLines];
    final targetSlice = [
      for (var i = startIdx; i <= endIdx; i++)
        if (all[i].trim().isNotEmpty) all[i].trim(),
    ];
    final alreadyActive = targetSlice.isNotEmpty &&
        (numbered
            ? targetSlice.every((l) => RegExp(r'^\d+[.)]\s*').hasMatch(l))
            : targetSlice.every((l) => RegExp(r'^(?:[•\-]|(?:\*(?!\*)))\s+').hasMatch(l)));

    var n = 0;
    for (var i = startIdx; i <= endIdx; i++) {
      final t = all[i].trim();
      final stripped = t
          .replaceFirst(RegExp(r'^\d+[.)]\s*'), '')
          .replaceFirst(RegExp(r'^(?:[•\-]|(?:\*(?!\*)))\s+'), '');
      if (t.isEmpty && all.length > 1) continue;
      if (alreadyActive) {
        all[i] = stripped;
      } else if (numbered) {
        n++;
        all[i] = '$n. $stripped';
      } else {
        all[i] = '• $stripped';
      }
    }
    _applyText(all.join('\n'), field: field);
  }

  void _wrapSelection(String marker, FormFieldState<String> field) {
    final sel = widget.controller.selection;
    final text = widget.controller.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final a = start <= end ? start : end;
    final b = start <= end ? end : start;
    final selected = text.substring(a, b);
    final wrapped = selected.startsWith(marker) && selected.endsWith(marker) && selected.length >= marker.length * 2
        ? selected.substring(marker.length, selected.length - marker.length)
        : '$marker$selected$marker';
    final next = text.replaceRange(a, b, wrapped);
    final caret = selected.isEmpty ? a + marker.length : a + wrapped.length;
    _applyText(next, selection: TextSelection.collapsed(offset: caret), field: field);
  }

  void _performUndo(FormFieldState<String> field) {
    if (_undo.isEmpty) return;
    _redo.add(_lastValue);
    final prev = _undo.removeLast();
    _internalEdit = true;
    _lastValue = prev;
    widget.controller.value = TextEditingValue(
      text: prev,
      selection: TextSelection.collapsed(offset: prev.length),
    );
    _internalEdit = false;
    field.didChange(prev);
    setState(() {});
  }

  void _performRedo(FormFieldState<String> field) {
    if (_redo.isEmpty) return;
    _undo.add(_lastValue);
    final next = _redo.removeLast();
    _internalEdit = true;
    _lastValue = next;
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _internalEdit = false;
    field.didChange(next);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FormField<String>(
      initialValue: widget.controller.text,
      validator: (_) => stripTermsHtmlToText(widget.controller.text).isNotEmpty
          ? null
          : 'Terms and Conditions are required',
      builder: (field) {
        final hasErr = field.hasError;
        final numbered = _isNumbered;
        final bulleted = _isBulleted;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Terms and Conditions',
                  style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(
                  '(Supports headings, bullet points, or numbered points as entered.)',
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: c.bgCard,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: hasErr ? c.danger : c.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: c.isDark ? c.bgMuted.withValues(alpha: 0.4) : const Color(0xFFFAFAFA),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                      border: Border(bottom: BorderSide(color: c.borderSubtle)),
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _ToolbarBtn(
                              tooltip: 'Numbered List (1, 2, 3...)',
                              active: numbered,
                              icon: Icons.format_list_numbered_rounded,
                              label: 'Numbered List',
                              onPressed: widget.enabled
                                  ? () => _toggleListMode(numbered: true, field: field)
                                  : null,
                            ),
                            _ToolbarBtn(
                              tooltip: 'Bullet List (•)',
                              active: bulleted,
                              icon: Icons.format_list_bulleted_rounded,
                              label: 'Bullet List',
                              onPressed: widget.enabled
                                  ? () => _toggleListMode(numbered: false, field: field)
                                  : null,
                            ),
                            _ToolbarBtn(
                              tooltip: 'Bold',
                              label: 'B',
                              bold: true,
                              onPressed: widget.enabled ? () => _wrapSelection('**', field) : null,
                            ),
                            _ToolbarBtn(
                              tooltip: 'Italic',
                              label: 'I',
                              italic: true,
                              onPressed: widget.enabled ? () => _wrapSelection('*', field) : null,
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _ToolbarBtn(
                              tooltip: 'Undo',
                              icon: Icons.undo_rounded,
                              onPressed: widget.enabled && _undo.isNotEmpty ? () => _performUndo(field) : null,
                            ),
                            const SizedBox(width: 4),
                            _ToolbarBtn(
                              tooltip: 'Redo',
                              icon: Icons.redo_rounded,
                              onPressed: widget.enabled && _redo.isNotEmpty ? () => _performRedo(field) : null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  TextField(
                    controller: widget.controller,
                    enabled: widget.enabled,
                    maxLines: 6,
                    minLines: 4,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    onChanged: (v) => field.didChange(v),
                    style: AppFonts.panel(size: 13, height: 1.55, color: c.textPrimary),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      hintText: '1. Goods once sold and delivered will not be accepted back or returned.',
                      contentPadding: EdgeInsets.all(12),
                    ),
                  ),
                ],
              ),
            ),
            if (hasErr) ...[
              const SizedBox(height: 6),
              Text(
                field.errorText!,
                style: AppFonts.panel(size: 12, color: c.danger),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ToolbarBtn extends StatelessWidget {
  const _ToolbarBtn({
    required this.tooltip,
    this.icon,
    this.label,
    this.active = false,
    this.bold = false,
    this.italic = false,
    this.onPressed,
  });

  final String tooltip;
  final IconData? icon;
  final String? label;
  final bool active;
  final bool bold;
  final bool italic;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final disabled = onPressed == null;
    final fg = active
        ? Colors.white
        : disabled
        ? c.textSubtle
        : c.textPrimary;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: label != null ? 8 : 6, vertical: 4),
          decoration: BoxDecoration(
            color: active ? c.action : c.bgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: active ? c.action : c.borderSubtle),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 15, color: fg),
              if (icon != null && label != null) const SizedBox(width: 4),
              if (label != null)
                Text(
                  label!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: bold || active ? FontWeight.w700 : FontWeight.w500,
                    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                    color: fg,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
