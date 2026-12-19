import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/rpc_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../data/tamil_nadu_districts.dart';
import '../../state/auth_controller.dart';
import '../../widgets/brand.dart';
import '../customer/widgets/web_form.dart';

/// "Create Customer Account" — the signup mode of the website's
/// CustomerAuthModal. Registration also creates a CRM lead on the backend.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, this.prefill});

  /// The email or mobile number typed on the sign-in screen, filled in here.
  final String? prefill;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pincode = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _district;
  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  /// The web form's pincode handler: at 6 digits it looks the PIN up and
  /// fills the district only while none is chosen and the PIN is unchanged.
  Future<void> _onPincodeChanged(String raw) async {
    if (raw.length != 6) return;
    final matched = await lookupDistrictForPincode(raw);
    if (!mounted || matched == null) return;
    if (_pincode.text == raw && (_district == null || _district!.isEmpty)) {
      setState(() => _district = matched);
    }
  }

  @override
  void initState() {
    super.initState();
    final typed = widget.prefill?.trim() ?? '';
    if (typed.contains('@')) {
      _email.text = typed;
    } else if (typed.replaceAll(RegExp(r'[\s\-+()]'), '').contains(RegExp(r'^\d+$'))) {
      _phone.text = typed;
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _pincode, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitting = true);
    try {
      await context.read<AuthController>().registerCustomer(
            fullName: _name.text,
            email: _email.text,
            phone: _phone.text,
            district: _district!,
            pincode: _pincode.text,
            password: _password.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Account created successfully! Granting access...')),
      );
      // Router redirect takes the new customer to the shop.
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.customer(),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _header(context)),
            SliverToBoxAdapter(child: _form()),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 12, 12, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [WebColors.slate900, WebColors.slate800, WebColors.orange950],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: WebColors.safety600,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(color: Color(0x4DEA580C), blurRadius: 10, offset: Offset(0, 4)),
                  ],
                ),
                child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0x33F97316),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.shield_outlined, size: 11, color: WebColors.safety300),
                          const SizedBox(width: 4),
                          Text(
                            'WEBSITE CUSTOMER PORTAL',
                            style: AppFonts.body(
                              size: 9.5,
                              weight: FontWeight.w600,
                              letterSpacing: 0.8,
                              color: WebColors.safety300,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Create Customer Account',
                      style: AppFonts.display(size: 21, weight: FontWeight.w700, color: Colors.white, height: 1.1),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
                icon: const Icon(Icons.close_rounded, color: Color(0xFFCBD5E1)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lock_outline_rounded, size: 14, color: WebColors.safety400),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Register in 30 seconds to unlock full builder pricing & instant quotations.',
                  style: AppFonts.body(size: 12, color: const Color(0xFFCBD5E1), height: 1.4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _form() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[WebAlert.error(_error!), const SizedBox(height: 16)],
            const WebFieldLabel('Full Name', required: true),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: webInputText,
              decoration: webInputDecoration(hint: 'e.g. Ramesh Kumar', icon: Icons.person_outline_rounded),
              validator: (v) => (v?.trim() ?? '').isEmpty ? 'Please enter your full name.' : null,
            ),
            const SizedBox(height: 16),
            const WebFieldLabel('Mobile Number', required: true),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 15,
              style: webInputText,
              decoration: webInputDecoration(hint: '10-digit mobile number', icon: RpcIcons.call)
                  .copyWith(counterText: ''),
              validator: (v) {
                final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                if (digits.isEmpty) return 'Please enter your mobile number.';
                if (digits.length < 10) return 'Please enter a valid 10-digit mobile number.';
                return null;
              },
            ),
            const SizedBox(height: 16),
            const WebFieldLabel('Delivery District (TN)', required: true),
            DistrictDropdown(value: _district, onChanged: (v) => setState(() => _district = v)),
            const SizedBox(height: 16),
            const WebFieldLabel('Pincode'),
            TextFormField(
              controller: _pincode,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: _onPincodeChanged,
              style: AppFonts.mono(size: 14, color: WebColors.slate900, letterSpacing: 1.5),
              decoration: webInputDecoration(hint: '6-digit PIN', icon: Icons.tag_rounded).copyWith(counterText: ''),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isNotEmpty && !RegExp(r'^\d{6}$').hasMatch(t)) {
                  return 'Please enter a valid 6-digit Pincode.';
                }
                return null;
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 16),
              child: Text(
                'Select your site delivery district in Tamil Nadu for live wholesale rates and lead management.',
                style: AppFonts.body(size: 11, color: WebColors.slate500, height: 1.4),
              ),
            ),
            const WebFieldLabel('Email Address', required: true),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              style: webInputText,
              decoration: webInputDecoration(hint: 'customer@example.com', icon: RpcIcons.mail),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return 'Please enter your email address.';
                if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) {
                  return 'Please provide a valid email address.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            const WebFieldLabel('Password', required: true),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              style: webInputText,
              decoration: webInputDecoration(
                hint: 'Minimum 6 characters',
                icon: Icons.lock_outline_rounded,
                suffix: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    size: 18,
                    color: WebColors.slate400,
                  ),
                ),
              ),
              validator: (v) =>
                  (v == null || v.length < 6) ? 'Password must be at least 6 characters.' : null,
            ),
            const SizedBox(height: 24),
            GradientButton(
              label: _submitting ? 'Please wait...' : 'Register as Customer',
              icon: Icons.arrow_forward_rounded,
              loading: _submitting,
              height: 50,
              textStyle: AppFonts.body(size: 14, weight: FontWeight.w700, color: Colors.white),
              onPressed: _submit,
            ),
            const SizedBox(height: 14),
            Text(
              'By registering, our construction support executive can assist your project with tailored quotations.',
              textAlign: TextAlign.center,
              style: AppFonts.body(size: 11, color: WebColors.slate400, height: 1.4),
            ),
            const SizedBox(height: 8),
            // Wraps on narrow phones / large text instead of overflowing.
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Already have an account?', style: AppFonts.body(size: 13, color: WebColors.slate500)),
                TextButton(
                  onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
                  child: Text(
                    'Sign in',
                    style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.safety600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
