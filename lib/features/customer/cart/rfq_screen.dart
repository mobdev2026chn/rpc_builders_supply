import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../state/quote_cart.dart';
import '../../../widgets/common.dart';
import '../widgets/web_form.dart';
import '../widgets/web_format.dart';
import 'quote_logic.dart';
import '../../../widgets/web_dropdown.dart';

/// "Request a Quote" — the website's /rfq page (`Ibe`): the bill of materials
/// from the cart, then the delivery details form → POST /rfqs (single quotation).
class RfqScreen extends StatefulWidget {
  const RfqScreen({super.key});

  @override
  State<RfqScreen> createState() => _RfqScreenState();
}

class _RfqScreenState extends State<RfqScreen> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _doorNo;
  final _notes = TextEditingController();
  String _location = '';
  Map<String, String> _errors = const {};
  bool _submitting = false;
  Json? _submitted;

  @override
  void initState() {
    super.initState();
    final raw = context.read<AuthController>().user?.raw ?? const <String, dynamic>{};
    _name = TextEditingController(text: str(raw, const ['fullName', 'name']));
    _phone = TextEditingController(text: str(raw, const ['phone']));
    _email = TextEditingController(text: str(raw, const ['email']));
    _doorNo = TextEditingController(text: str(raw, const ['address']));
    _location = initialRfqLocation(str(raw, const ['location']));
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _doorNo, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clearError(String key) {
    if (_errors.containsKey(key)) setState(() => _errors = {..._errors}..remove(key));
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final errors = validateRfqForm(name: _name.text, phone: _phone.text, location: _location, doorNo: _doorNo.text);
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    final cart = context.read<QuoteCart>();
    if (cart.isEmpty) {
      showSnack(context,
          "Your quote cart is empty. Please add items to request a quote, or click 'Request Bulk Quotation' for direct project pricing.");
      return;
    }
    setState(() => _submitting = true);
    try {
      final body = singleRfqBody(
        items: cart.items,
        name: _name.text,
        phone: _phone.text,
        email: _email.text,
        location: _location,
        doorNo: _doorNo.text,
        notes: _notes.text,
      );
      final rfq = await submitRfq(context.read<ApiClient>(), body);
      if (!mounted) return;
      setState(() => _submitted = rfq.isEmpty
          ? {'customerName': _name.text, 'phone': _phone.text, 'rfqNumber': 'PENDING'}
          : rfq);
      cart.clear();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message.isEmpty ? 'Failed to submit quote request. Please try again.' : e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final submitted = _submitted;
    if (submitted != null) return _SubmittedView(rfq: submitted);
    final cart = context.watch<QuoteCart>();
    return Scaffold(
      appBar: AppBar(title: const Text('Request a Quote')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          _BillOfMaterials(cart: cart),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: WebColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('DELIVERY DETAILS',
                    style: AppFonts.mono(size: 11, weight: FontWeight.w700, letterSpacing: 2, color: WebColors.slate400)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text('Tell us where to deliver',
                          style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary)),
                    ),
                    const _SingleQuotationBadge(),
                  ],
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'Submitting cart items as a single quotation. Need whole project volume rates? '),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: GestureDetector(
                        onTap: () => context.push('/bulk-quote'),
                        child: Text('Switch to Bulk Quotation →',
                            style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.safety600)),
                      ),
                    ),
                  ]),
                  style: AppFonts.body(size: 12, color: WebColors.slate500),
                ),
                const SizedBox(height: 22),
                _field('Name', 'name', required: true, child: _input(_name, 'name')),
                _field('Phone Number', 'phone',
                    required: true, child: _input(_phone, 'phone', keyboard: TextInputType.phone)),
                _field('Email Address', 'email',
                    child: _input(_email, 'email', hint: 'name@example.com', keyboard: TextInputType.emailAddress)),
                _field('Location Mapping', 'locationMapping', required: true, child: _locationPicker()),
                _field('Delivery Location — Door No. / Address', 'doorNo',
                    required: true, child: _input(_doorNo, 'doorNo', hint: 'Door no., street, landmark', lines: 2)),
                _field('Special Notes / Requirements (Optional)', 'notes',
                    child: _input(_notes, 'notes', hint: 'e.g. Urgent delivery needed, site crane available')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(
                      width: 52,
                      height: 52,
                      child: OutlinedButton(
                        onPressed: () => context.pop(),
                        style: OutlinedButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
                        child: const Icon(Icons.arrow_back_rounded, size: 18),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _submitting || cart.isEmpty ? null : _submit,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                        iconAlignment: IconAlignment.end,
                        label: Text(_submitting ? 'Submitting…' : 'Submit RFQ'),
                      ),
                    ),
                  ],
                ),
                if (cart.isEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Add at least one product to your quote list before submitting.',
                      style: AppFonts.body(size: 12, color: WebColors.safety600)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, String key, {required Widget child, bool required = false}) {
    final error = _errors[key];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebFieldLabel(label, required: required),
          child,
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(error, style: AppFonts.body(size: 11.5, color: const Color(0xFFDC2626))),
            ),
        ],
      ),
    );
  }

  Widget _input(TextEditingController c, String key, {String? hint, TextInputType? keyboard, int lines = 1}) {
    return TextField(
      controller: c,
      keyboardType: keyboard,
      minLines: lines,
      maxLines: lines,
      style: webInputText,
      onChanged: (_) => _clearError(key),
      decoration: webInputDecoration(hint: hint ?? '').copyWith(
        enabledBorder: _errors.containsKey(key)
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: WebColors.danger))
            : null,
      ),
    );
  }

  Widget _locationPicker() {
    final options = [
      ...tamilNaduDistricts,
      if (_location.isNotEmpty && !tamilNaduDistricts.contains(_location)) _location,
    ];
    return WebDropdownField<String>(
      initialValue: _location.isEmpty ? null : _location,
      isExpanded: true,
      menuMaxHeight: 380,
      style: webInputText,
      decoration: webInputDecoration(hint: 'Select your District in Tamil Nadu'),
      items: [for (final d in options) DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis))],
      onChanged: (v) {
        setState(() => _location = v ?? '');
        _clearError('locationMapping');
      },
    );
  }
}

class _SingleQuotationBadge extends StatelessWidget {
  const _SingleQuotationBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFCFFAFE),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: const Color(0xFFA5F3FC)),
      ),
      child: Text('Single Quotation',
          style: AppFonts.body(size: 11, weight: FontWeight.w700, color: const Color(0xFF155E75))),
    );
  }
}

/// Left panel of the web page: drawing header, Bill of Materials and the
/// Status / Date / Rev strip.
class _BillOfMaterials extends StatelessWidget {
  const _BillOfMaterials({required this.cart});
  final QuoteCart cart;

  @override
  Widget build(BuildContext context) {
    final items = cart.items;
    final muted = Colors.white.withValues(alpha: 0.45);
    final mono = AppFonts.mono(size: 11, weight: FontWeight.w700, letterSpacing: 2, color: muted);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      decoration: BoxDecoration(color: WebColors.bgHeader, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('DWG NO. RFQ—2026', style: mono),
          const SizedBox(height: 10),
          Text('Build Your\nMaterial List.',
              style: AppFonts.display(size: 30, weight: FontWeight.w700, color: Colors.white, height: 1.05)),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(width: 24, height: 1, color: Colors.white24),
              const SizedBox(width: 10),
              Text('MATERIAL SPECIFICATION REQUEST',
                  style: AppFonts.mono(size: 10, letterSpacing: 2, color: Colors.white.withValues(alpha: 0.4))),
              const SizedBox(width: 10),
              Expanded(child: Container(height: 1, color: Colors.white24)),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(child: Text('BILL OF MATERIALS (SINGLE QUOTATION)', style: mono)),
              Text('${items.length.toString().padLeft(2, '0')} items',
                  style: AppFonts.mono(size: 11, weight: FontWeight.w700, color: muted)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('NEED PROJECT BULK QUOTATION?',
                    style: AppFonts.body(
                        size: 12, weight: FontWeight.w700, letterSpacing: 0.6, color: const Color(0xFFFCD34D))),
                const SizedBox(height: 2),
                Text('Select product category & volume directly without cart addition.',
                    style: AppFonts.body(size: 12, color: Colors.white70)),
                const SizedBox(height: 8),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: () => context.push('/bulk-quote'),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Text('Request Bulk Quote →',
                          style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.slate900)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (items.isEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
              ),
              child: Text('No items yet — add products from the catalogue to build your RFQ.',
                  style: AppFonts.body(size: 13.5, color: Colors.white.withValues(alpha: 0.5))),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: ElevatedButton(
                onPressed: () => context.go('/shop'),
                style: ElevatedButton.styleFrom(backgroundColor: WebColors.safety500, shape: const StadiumBorder()),
                child: const Text('Browse Products'),
              ),
            ),
          ] else ...[
            for (final item in items) _BomLine(item: item),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text('SUBTOTAL (EST.)',
                        style: AppFonts.mono(size: 11, weight: FontWeight.w700, letterSpacing: 1.6, color: muted)),
                  ),
                  Text(WebFmt.rupees(cartTotals(items).subtotal),
                      style: AppFonts.mono(size: 14, weight: FontWeight.w700, color: Colors.white)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          Container(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Colors.white12))),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                for (final (label, value) in const [('Status', 'Draft'), ('Date', '07.2026'), ('Rev', 'A')])
                  Expanded(
                    child: Column(
                      children: [
                        Text(label.toUpperCase(), style: AppFonts.mono(size: 9.5, letterSpacing: 1.6, color: muted)),
                        Text(value, style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: Colors.white)),
                      ],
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

class _BomLine extends StatelessWidget {
  const _BomLine({required this.item});
  final CartItem item;

  @override
  Widget build(BuildContext context) {
    final cart = context.read<QuoteCart>();
    final specs = quoteSpecsText(item);
    Widget btn(IconData icon, VoidCallback onTap) => InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(padding: const EdgeInsets.all(5), child: Icon(icon, size: 12, color: Colors.white60)),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.1)))),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: AppNetworkImage(item.image, width: 36, height: 36, background: Colors.white10),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.body(size: 12, weight: FontWeight.w600, color: Colors.white)),
                if (specs.isNotEmpty)
                  Text(specs,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.body(size: 10.5, color: WebColors.brand200)),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(99)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                btn(Icons.remove_rounded, () => cart.setQuantity(item.id, item.quantity - 1)),
                Text('${item.quantity}', style: AppFonts.mono(size: 11.5, weight: FontWeight.w600, color: Colors.white)),
                btn(Icons.add_rounded, () => cart.setQuantity(item.id, item.quantity + 1)),
              ],
            ),
          ),
          SizedBox(
            width: 74,
            child: Text(WebFmt.rupees(item.price * item.quantity),
                textAlign: TextAlign.right, style: AppFonts.mono(size: 11, color: Colors.white60)),
          ),
          InkWell(
            onTap: () => cart.remove(item.id),
            customBorder: const CircleBorder(),
            child: const Padding(
                padding: EdgeInsets.all(5), child: Icon(Icons.delete_outline_rounded, size: 14, color: Colors.white38)),
          ),
        ],
      ),
    );
  }
}

/// Success state of the web page after the RFQ is logged.
class _SubmittedView extends StatelessWidget {
  const _SubmittedView({required this.rfq});
  final Json rfq;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Request a Quote')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 48, 20, 28),
        children: [
          Center(
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF34D399), width: 2),
              ),
              child: const Icon(Icons.check_circle_outline_rounded, size: 36, color: Color(0xFF059669)),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(color: WebColors.safety100, borderRadius: BorderRadius.circular(99)),
                child: Text('RFQ Reference: ${str(rfq, const ['rfqNumber'])}',
                    style: AppFonts.body(size: 12, weight: FontWeight.w700, color: const Color(0xFF9A3412))),
              ),
              const _SingleQuotationBadge(),
            ],
          ),
          const SizedBox(height: 16),
          Text('Quote Request Submitted!',
              textAlign: TextAlign.center,
              style: AppFonts.display(size: 28, weight: FontWeight.w700, color: WebColors.textPrimary)),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Thank you, '),
              TextSpan(
                  text: str(rfq, const ['customerName']),
                  style: const TextStyle(fontWeight: FontWeight.w600, color: WebColors.textPrimary)),
              const TextSpan(
                  text: '. Your request has been logged in our system. Our quote specialist will review the requested '
                      'materials and contact you at '),
              TextSpan(
                  text: str(rfq, const ['phone']),
                  style: const TextStyle(fontWeight: FontWeight.w600, color: WebColors.textPrimary)),
              const TextSpan(text: '.'),
            ]),
            textAlign: TextAlign.center,
            style: AppFonts.body(size: 14, color: WebColors.textMuted, height: 1.55),
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              OutlinedButton(onPressed: () => context.go('/shop'), child: const Text('Browse More Materials')),
              TextButton(onPressed: () => context.go('/home'), child: const Text('Back to Home')),
            ],
          ),
        ],
      ),
    );
  }
}
