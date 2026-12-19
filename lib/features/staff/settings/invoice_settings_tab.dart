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
    'termsAndConditions': v(const ['termsAndConditions'], _defaultTerms),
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
    'termsAndConditions': t('termsAndConditions'),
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

/// The printed terms: one per line, the typed numbering removed.
List<String> invoiceTermsLines(String terms) => (terms.trim().isEmpty ? _defaultTerms : terms)
    .split('\n')
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .map((l) => l.replaceFirst(RegExp(r'^\d+[.)]\s*'), ''))
    .toList();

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
                      field(
                        'termsAndConditions',
                        'Terms and Conditions (Multiline Organized Field)',
                        icon: Icons.rule_rounded,
                        required: 'Terms and Conditions are required',
                        maxLines: 6,
                      ),
                      help(
                        '(Enter each condition on a separate line. They will be formatted neatly as a numbered list on '
                        'the printed invoice.)',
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
    'termsAndConditions': f['termsAndConditions'] ?? '',
  };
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
    // The invoice is printed on white paper in both themes.
    const ink = Color(0xFF0F172A);
    const body = Color(0xFF334155);
    const muted = Color(0xFF64748B);
    const navy = Color(0xFF0B3B60);
    const line = Color(0xFFE2E8F0);
    TextStyle t(double size, {FontWeight weight = FontWeight.w400, Color color = ink}) =>
        AppFonts.panel(size: size, weight: weight, color: color);
    String s(String path, String fallback) => str(settings, [path], fallback);

    final company = s('companyName', 'RPC BUILDERS SUPPLY');
    final logo = s('logoUrl', '');
    final email = s('contact.email', 'billing@rpcbuilders.com');
    final website = s('contact.website', 'www.rpcbuilders.com');
    final state = s('stateCode', '33 (Tamil Nadu)');
    final signature = s('authorizedSignatureUrl', '');
    final ifsc = s('bankDetails.ifscCode', 'HDFC0001428');
    final upi = s('bankDetails.upiId', 'rpcbuilders@hdfcbank');
    final date = DateFormat('dd MMM yyyy');
    final now = DateTime.now();
    final due = now.add(Duration(days: (dueDays == 0 ? 7 : dueDays).toInt()));

    final taxable = (_total / 1.18 * 100).round() / 100;
    final tax = ((_total - taxable) * 100).round() / 100;
    final cgst = (tax / 2 * 100).round() / 100;
    final sgst = ((tax - cgst) * 100).round() / 100;

    Widget amountRow(String label, num value, {Color color = const Color(0xFF475569), FontWeight? weight}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: t(12, color: color, weight: weight ?? FontWeight.w400))),
          Text(invoiceMoney(value), style: t(12, color: color, weight: weight ?? FontWeight.w400)),
        ],
      ),
    );

    Widget party(String heading, List<Widget> lines) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(heading, style: t(14, weight: FontWeight.w800)),
        const SizedBox(height: 4),
        ...lines,
      ],
    );

    Widget payRow(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 80, child: Text(label, style: t(11.5, weight: FontWeight.w600, color: body))),
          Expanded(child: Text(value, style: t(11.5, color: const Color(0xFF475569)))),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(alignment: Alignment.centerLeft, child: Pill('Sample Render', color: const Color(0xFFEA580C), dense: true)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(colors: [Color(0xFF0B3B60), Color(0xFF084C8D), Color(0xFF00569E)]),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.95),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: logo.isEmpty
                                ? Image.asset('assets/images/logo.png', fit: BoxFit.contain)
                                : AppNetworkImage(logo, fit: BoxFit.contain),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s('invoiceTitle', 'INVOICE').toUpperCase(),
                                  style: t(22, weight: FontWeight.w900, color: Colors.white),
                                ),
                                Text(
                                  s('tagline', ''),
                                  style: t(10.5, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.85)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text('NO: $invoiceNumber', style: t(14, weight: FontWeight.w800, color: Colors.white)),
                      Text(
                        'GSTIN: ${s('gstin', '33AAACR1234F1Z5')}',
                        style: t(11, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.82)),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      party('Bill To:', [
                        Text('Sample Construction Ltd', style: t(13.5, weight: FontWeight.w700)),
                        Text('Sample Infrastructure Ltd', style: t(12, weight: FontWeight.w600, color: const Color(0xFF475569))),
                        Text('+91 94433 22110', style: t(12, color: muted)),
                        Text('45, Industrial Estate, Salem Road, Tamil Nadu - 636004', style: t(12, color: muted)),
                        Text('accounts@sampleconstruction.in', style: t(11.5, color: muted)),
                        Text.rich(
                          TextSpan(
                            style: t(11, color: const Color(0xFF475569)),
                            children: const [
                              TextSpan(text: 'GSTIN: ', style: TextStyle(fontWeight: FontWeight.w700)),
                              TextSpan(text: '33AABCS9988D1Z2'),
                            ],
                          ),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      party('From:', [
                        Text(company, style: t(13.5, weight: FontWeight.w700)),
                        Text(s('contact.phone', '+91 98765 43210'), style: t(12, color: muted)),
                        Text(
                          s('address.fullAddress', '124, Trichy Main Road, Namakkal, Tamil Nadu - 637001'),
                          style: t(12, color: muted),
                        ),
                        Text('$email ${website.isEmpty ? '' : '• $website'}', style: t(11.5, color: muted)),
                        Text.rich(
                          TextSpan(
                            style: t(11, color: const Color(0xFF475569)),
                            children: [
                              const TextSpan(text: 'State: ', style: TextStyle(fontWeight: FontWeight.w700)),
                              TextSpan(text: state),
                            ],
                          ),
                        ),
                      ]),
                      const Divider(color: line, height: 24),
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          Text.rich(
                            TextSpan(
                              style: t(12.5, color: body),
                              children: [
                                const TextSpan(text: 'Date: ', style: TextStyle(fontWeight: FontWeight.w700)),
                                TextSpan(text: date.format(now)),
                              ],
                            ),
                          ),
                          Text.rich(
                            TextSpan(
                              style: t(12.5, color: muted),
                              children: [
                                const TextSpan(text: 'Due Date: ', style: TextStyle(fontWeight: FontWeight.w700)),
                                TextSpan(text: date.format(due)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        color: navy,
                        child: Row(
                          children: [
                            Expanded(child: Text('Description', style: t(12, weight: FontWeight.w700, color: Colors.white))),
                            Text('Total', style: t(12, weight: FontWeight.w700, color: Colors.white)),
                          ],
                        ),
                      ),
                      for (final (name, specs, qty, unit, price, amount) in _items)
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: const BoxDecoration(
                            border: Border(
                              left: BorderSide(color: Color(0xFFCBD5E1)),
                              right: BorderSide(color: Color(0xFFCBD5E1)),
                              bottom: BorderSide(color: Color(0xFFCBD5E1)),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(name, style: t(12.5, weight: FontWeight.w600)),
                                    Text(specs, style: t(11, color: muted)),
                                    Text(
                                      'Order Ref: SO-2026-00108',
                                      style: t(10.5, weight: FontWeight.w500, color: const Color(0xFF0369A1)),
                                    ),
                                    const SizedBox(height: 2),
                                    Text('$qty $unit × ${invoiceMoney(price)}', style: t(11.5, color: body)),
                                  ],
                                ),
                              ),
                              Text(invoiceMoney(amount), style: t(12.5, weight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      const SizedBox(height: 12),
                      amountRow('Taxable Amount', taxable),
                      amountRow('CGST (9%)', cgst),
                      amountRow('SGST (9%)', sgst),
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(4)),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text('Grand Total', style: t(14, weight: FontWeight.w700, color: Colors.white)),
                            ),
                            Text(invoiceMoney(_total), style: t(15.5, weight: FontWeight.w800, color: Colors.white)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      amountRow('Amount Paid', _paid, color: const Color(0xFF15803D), weight: FontWeight.w600),
                      amountRow('Balance Due', _total - _paid, color: const Color(0xFFB91C1C), weight: FontWeight.w800),
                      const SizedBox(height: 8),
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
                              TextSpan(text: amountInWords(_total)),
                            ],
                          ),
                        ),
                      ),
                      const Divider(color: line, height: 28),
                      Text('Terms & Conditions:', style: t(13.5, weight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      for (final term in invoiceTermsLines(s('termsAndConditions', '')))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text('•  $term', style: t(11, color: muted)),
                        ),
                      const SizedBox(height: 14),
                      Text('Payment Information:', style: t(13.5, weight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      payRow('Bank:', s('bankDetails.bankName', 'HDFC Bank Ltd')),
                      payRow(
                        'No Bank:',
                        '${s('bankDetails.accountNumber', '50200088991122')} ${ifsc.isEmpty ? '' : '(IFSC: $ifsc)'}',
                      ),
                      payRow('A/C Name:', s('bankDetails.accountName', 'RPC Builders Supply Pvt Ltd')),
                      if (upi.isNotEmpty) payRow('UPI ID:', upi),
                      payRow('Email:', email),
                      const SizedBox(height: 18),
                      Text(
                        'Thank You!',
                        textAlign: TextAlign.center,
                        style: t(22, weight: FontWeight.w800, color: navy),
                      ),
                      SizedBox(height: signature.isEmpty ? 40 : 8),
                      if (signature.isNotEmpty)
                        Center(
                          child: SizedBox(width: 170, height: 54, child: AppNetworkImage(signature, fit: BoxFit.contain)),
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
                        s('footerText', 'This is a computer generated invoice'),
                        textAlign: TextAlign.center,
                        style: t(9.5, color: const Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
