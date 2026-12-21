import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/app_config.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/app_user.dart';
import '../../state/auth_controller.dart';
import '../../state/theme_controller.dart';
import '../../widgets/brand.dart';
import '../../widgets/theme_reveal.dart';
import 'server_settings_sheet.dart';

/// Single sign-in for every account type, styled after the web admin login
/// (Frontend/src/pages/panel/authentication/AdminLogin.jsx): blueprint navy
/// backdrop, glass card, orange gradient CTA, Outfit typography.
///
/// Light and dark themes follow the web login: a white card in light mode, a
/// deep navy card in dark mode, switched by the moon / sun button in the card
/// header. The choice is the app-wide theme setting.
///
/// A two-way switch picks the login: "Customer" (the default) goes to the
/// shopping app; "RPC Login" — staff, agents, vendors and admins — goes to the
/// role-based workspace. "Become a Vendor" pulses gently to draw the eye.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _remember = true;
  bool _submitting = false;
  String? _error;
  bool _errorIsInfo = false;

  /// Customer sign-in was refused: the alert offers to create an account.
  bool _noCustomerAccount = false;

  /// Customer sign-in is the default every time the screen opens.
  SessionType _mode = SessionType.customer;

  bool get _isCustomer => _mode == SessionType.customer;

  /// "Remember this device": the choice, and the email / mobile number of the
  /// last remembered sign-in (filled in next time).
  static const _rememberKey = 'rpc_login_remember';
  static const _identifierKey = 'rpc_login_identifier';

  @override
  void initState() {
    super.initState();
    _loadRemembered();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final msg = context.read<AuthController>().takeSessionMessage();
      if (msg != null && mounted) setState(() => _error = msg);
    });
  }

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadRemembered() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final remember = prefs.getBool(_rememberKey) ?? true;
      final identifier = remember ? prefs.getString(_identifierKey) : null;
      if (!mounted) return;
      setState(() {
        _remember = remember;
        if (identifier != null && _identifier.text.isEmpty) _identifier.text = identifier;
      });
    } catch (_) {}
  }

  /// Saves the "Remember this device" choice after a sign-in; unticked also
  /// forgets the email / mobile number.
  static Future<void> _saveRemembered({required bool remember, required String identifier}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_rememberKey, remember);
      if (remember) {
        await prefs.setString(_identifierKey, identifier);
      } else {
        await prefs.remove(_identifierKey);
      }
    } catch (_) {}
  }

  /// Switches between customer and RPC (staff) sign-in, optionally showing a
  /// blue [notice].
  void _setMode(SessionType mode, {String? notice}) {
    setState(() {
      _mode = mode;
      _error = notice;
      _errorIsInfo = notice != null;
      _noCustomerAccount = false;
    });
  }

  /// Opens customer sign-up, carrying over the email or mobile number typed.
  void _createAccount() {
    final typed = _identifier.text.trim();
    context.push('/register', extra: typed.isEmpty ? null : typed);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
      _errorIsInfo = false;
      _noCustomerAccount = false;
    });
    try {
      // Read before signing in: the screen closes once the user is signed in.
      final remember = _remember;
      final identifier = _identifier.text.trim();
      final auth = context.read<AuthController>()..rememberSession = remember;
      final user = await auth.signIn(identifier, _password.text, as: _mode);
      await _saveRemembered(remember: remember, identifier: identifier);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Welcome back, ${user.fullName.split(' ').first}!')));
      // The router redirect moves us to the right workspace.
    } on WrongAccountTypeException catch (e) {
      if (mounted) _setMode(e.actual, notice: e.message);
    } on ApiException catch (e) {
      // The server answers "Invalid email or password" both for an unknown
      // account and a wrong password, so a refused customer sign-in offers
      // sign-up instead of a bare error.
      final refused = e.isUnauthorized || e.message.toLowerCase().contains('invalid email or password');
      setState(() {
        _noCustomerAccount = _isCustomer && refused;
        _error = _noCustomerAccount
            ? 'No customer account matches these details. Already a customer? Check your password.'
            : e.message;
      });
    } catch (_) {
      setState(() => _error = 'Invalid email or password.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Colours of the current theme, set at the top of [build].
  _LoginColors _c = _LoginColors.light;

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<ThemeController>().isDark;
    _c = dark ? _LoginColors.dark : _LoginColors.light;
    return Scaffold(
      backgroundColor: _c.page,
      body: BlueprintBackground(
        dark: dark,
        child: SafeArea(
          // Sits a little above centre, leaving more of the skyline and road
          // visible below the card.
          child: Align(
            alignment: const Alignment(0, -0.4),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                // The card rises and fades in as the skyline builds behind it.
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 750),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, child) => Opacity(
                    opacity: v,
                    child: Transform.translate(offset: Offset(0, 28 * (1 - v)), child: child),
                  ),
                  child: Column(children: [_buildCard(context), const SizedBox(height: 18), _buildFooter()]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _c.cardBorder),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _c.card,
          stops: const [0, 0.55, 1],
        ),
        boxShadow: _c.cardShadows,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header: brand, theme button and "Secure" pill, as on the web.
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onLongPress: () async {
                      await showServerSettingsSheet(context);
                      if (mounted) setState(() {}); // refresh the server badge
                    },
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        child: BrandWordmark(tagline: 'SECURE SIGN IN', dark: _c.isDark),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ThemeButton(colors: _c),
                const SizedBox(width: 8),
                _securePill(),
              ],
            ),
            const SizedBox(height: 8),
            _modeSwitch(),
            const SizedBox(height: 14),
            Text(
              'Welcome back',
              style: AppFonts.panel(
                size: 24,
                weight: FontWeight.w800,
                letterSpacing: -0.9,
                height: 1.08,
                color: _c.title,
              ),
            ),
            const SizedBox(height: 3),
            // Text(
            //   _isCustomer
            //       ? 'Sign in for live rates, quotes and order tracking.'
            //       : 'For RPC staff, agents, vendors and admins.',
            //   style: AppFonts.panel(size: 12.5, height: 1.35, color: _c.muted),
            // ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              _ErrorAlert(
                message: _error!,
                info: _errorIsInfo,
                dark: _c.isDark,
                title: _noCustomerAccount ? 'Not registered as a customer yet?' : null,
                actionLabel: _noCustomerAccount ? 'Create customer account' : null,
                onAction: _noCustomerAccount && !_submitting ? _createAccount : null,
                onClose: () => setState(() {
                  _error = null;
                  _noCustomerAccount = false;
                }),
              ),
            ],
            const SizedBox(height: 12),
            _label('Email or mobile number'),
            TextFormField(
              controller: _identifier,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username, AutofillHints.email],
              style: _inputStyle,
              decoration: _decoration(hint: 'you@example.com or 10-digit mobile', icon: Icons.person_outline_rounded),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Please enter your email or mobile number' : null,
            ),
            const SizedBox(height: 10),
            _label('Password'),
            TextFormField(
              controller: _password,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _submit(),
              style: _inputStyle,
              decoration: _decoration(
                hint: 'Enter your password',
                icon: Icons.lock_outline_rounded,
                suffix: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    color: _obscure ? _c.icon : _c.link,
                    size: 20,
                  ),
                ),
              ),
              validator: (v) => (v == null || v.isEmpty) ? 'Please enter your password' : null,
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                // The box and its label both toggle it.
                Expanded(
                  child: Semantics(
                    checked: _remember,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _submitting ? null : () => setState(() => _remember = !_remember),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 22,
                              height: 22,
                              child: Checkbox(
                                value: _remember,
                                activeColor: const Color(0xFF2563EB),
                                side: BorderSide(color: _c.checkboxBorder, width: 1.4),
                                onChanged: _submitting ? null : (v) => setState(() => _remember = v ?? true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Remember this device',
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: _c.body),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Protected access',
                  style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: _c.faint),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GradientButton(
              height: 46,
              label: _submitting ? 'Signing in…' : (_isCustomer ? 'Sign in as customer' : 'Sign in to RPC workspace'),
              loading: _submitting,
              onPressed: _submit,
            ),
            if (_isCustomer) ...[
              const SizedBox(height: 2),
              _linkRow('New customer?', 'Create an account', _createAccount),
              const SizedBox(height: 4),
            ] else
              const SizedBox(height: 18),
            Center(
              child: _BlinkingVendorButton(
                dark: _c.isDark,
                onTap: _submitting ? null : () => context.push('/become-vendor'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Two underlined tabs: "Customer" (default) and "RPC Login" for staff,
  /// agents, vendors and admins. An orange bar slides under the choice.
  Widget _modeSwitch() {
    const orange = Color(0xFFEA580C);
    final animate = !MediaQuery.disableAnimationsOf(context);
    final duration = animate ? const Duration(milliseconds: 240) : Duration.zero;
    final onText = _c.isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C);
    Widget tab(SessionType mode, IconData icon, String label) {
      final on = _mode == mode;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _submitting || on ? null : () => _setMode(mode),
            child: SizedBox(
              height: 40,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 17, color: on ? orange : _c.muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: AnimatedDefaultTextStyle(
                      duration: duration,
                      style: AppFonts.panel(
                        size: 13.5,
                        weight: on ? FontWeight.w800 : FontWeight.w600,
                        color: on ? onText : _c.muted,
                      ),
                      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        // The baseline under both tabs.
        Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 1, color: _c.fieldBorder)),
        // The orange bar under the chosen tab.
        Positioned.fill(
          child: AnimatedAlign(
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: _isCustomer ? Alignment.bottomLeft : Alignment.bottomRight,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  height: 3,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    gradient: const LinearGradient(colors: [Color(0xFFEA580C), Color(0xFFF97316)]),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            children: [
              tab(SessionType.customer, Icons.shopping_bag_outlined, 'Customer'),
              tab(SessionType.staff, Icons.badge_outlined, 'RPC Login'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _securePill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: _c.pillBg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _c.pillBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_user_rounded, size: 13, color: _c.pillIcon),
          const SizedBox(width: 5),
          Text(
            'Secure',
            style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: _c.pillText),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final style = AppFonts.panel(size: 10.5, color: _c.footer);
    final footer = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('© ${DateTime.now().year} RPC Builder Supply', style: style),
        Container(
          width: 4,
          height: 4,
          margin: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: _c.footerDot, borderRadius: BorderRadius.circular(99)),
        ),
        Flexible(
          child: Text('Built for the work that matters', style: style, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    if (AppConfig.isProduction) return footer;
    // Not on production: say which server, so test data is never mistaken for live.
    final amber = _c.isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    return Column(
      children: [
        footer,
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0x26F59E0B),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: const Color(0x66F59E0B)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.dns_outlined, size: 12, color: amber),
              const SizedBox(width: 5),
              Text(
                '${AppConfig.serverLabel} server',
                style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: amber),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// "Prompt? **Action**": grey text followed by an orange text link.
  Widget _linkRow(String prompt, String action, VoidCallback onTap) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(prompt, style: AppFonts.panel(size: 13, color: _c.muted)),
        TextButton(
          onPressed: _submitting ? null : onTap,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(0, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: _c.link,
          ),
          child: Text(
            action,
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: _c.link),
          ),
        ),
      ],
    );
  }

  TextStyle get _inputStyle => AppFonts.panel(size: 14.5, weight: FontWeight.w500, color: _c.title);

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(
      text,
      style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: _c.label),
    ),
  );

  InputDecoration _decoration({required String hint, required IconData icon, Widget? suffix}) {
    OutlineInputBorder border(Color color, [double width = 1.5]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color, width: width),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: AppFonts.panel(size: 14, color: _c.hint),
      filled: true,
      fillColor: _c.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      prefixIcon: Icon(icon, color: _c.icon, size: 20),
      suffixIcon: suffix,
      border: border(_c.fieldBorder),
      enabledBorder: border(_c.fieldBorder),
      focusedBorder: border(const Color(0xFFEA580C), 1.8),
      errorBorder: border(const Color(0xFFEF4444)),
      focusedErrorBorder: border(const Color(0xFFEF4444), 1.8),
      errorStyle: AppFonts.panel(size: 12, color: _c.error),
    );
  }
}

/// "Become a Vendor": suppliers and transporters apply to join (the website's
/// /become-vendor application). A small pill that blinks — its orange glow and
/// tint pulse every second — so it catches the eye; still when the device asks
/// for reduced motion.
class _BlinkingVendorButton extends StatefulWidget {
  const _BlinkingVendorButton({required this.dark, required this.onTap});
  final bool dark;
  final VoidCallback? onTap;

  @override
  State<_BlinkingVendorButton> createState() => _BlinkingVendorButtonState();
}

class _BlinkingVendorButtonState extends State<_BlinkingVendorButton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const orange = Color(0xFFEA580C);
    final dark = widget.dark;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_pulse.value);
        return Transform.scale(
          scale: 1 + 0.04 * t,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFF97316).withValues(alpha: 0.45 * t),
                  blurRadius: 6 + 10 * t,
                  spreadRadius: 1 + 2 * t,
                ),
              ],
            ),
            child: Material(
              color: Color.lerp(
                dark ? const Color(0x1AF97316) : const Color(0xFFFFF7ED),
                dark ? const Color(0x40F97316) : const Color(0xFFFFEDD5),
                t,
              ),
              shape: StadiumBorder(
                side: BorderSide(
                  color: Color.lerp(
                    dark ? const Color(0x4DF97316) : const Color(0xFFFED7AA),
                    const Color(0xFFF97316),
                    t,
                  )!,
                  width: 1 + 0.6 * t,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
          ),
        );
      },
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storefront_rounded, size: 16, color: orange),
              const SizedBox(width: 6),
              Text(
                'Become a Vendor',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w800, color: orange),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_forward_rounded, size: 14, color: orange),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorAlert extends StatelessWidget {
  const _ErrorAlert({
    required this.message,
    required this.onClose,
    this.info = false,
    this.dark = false,
    this.title,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final VoidCallback onClose;

  /// Blue notice instead of a red error (e.g. "we switched you to…").
  final bool info;

  /// Dark theme colours (the web login's dark `.admin-login-alert`).
  final bool dark;

  /// Bold first line, above [message].
  final String? title;

  /// A button under the message (e.g. "Create customer account"). With one,
  /// the alert turns a warm orange: it is guidance rather than a failure.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final action = actionLabel != null;
    final (fg, bg, border, icon) = switch ((action, info, dark)) {
      (true, _, false) => (
        const Color(0xFF9A3412),
        const Color(0xFFFFF7ED),
        const Color(0xFFFED7AA),
        const Color(0xFFEA580C),
      ),
      (true, _, true) => (
        const Color(0xFFFDBA74),
        const Color(0x407C2D12),
        const Color(0x66F97316),
        const Color(0xFFFB923C),
      ),
      (false, true, false) => (
        const Color(0xFF1E40AF),
        const Color(0xFFEFF6FF),
        const Color(0xFFBFDBFE),
        const Color(0xFF2563EB),
      ),
      (false, false, false) => (
        const Color(0xFF991B1B),
        const Color(0xFFFEF2F2),
        const Color(0xFFFECACA),
        const Color(0xFFDC2626),
      ),
      (false, true, true) => (
        const Color(0xFF93C5FD),
        const Color(0x401E3A8A),
        const Color(0x4D60A5FA),
        const Color(0xFF60A5FA),
      ),
      (false, false, true) => (
        const Color(0xFFFCA5A5),
        const Color(0x407F1D1D),
        const Color(0x66EF4444),
        const Color(0xFFF87171),
      ),
    };
    final glyph = action
        ? Icons.person_add_alt_1_rounded
        : (info ? Icons.info_rounded : Icons.error_rounded);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(glyph, size: 18, color: icon),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(title!, style: AppFonts.panel(size: 13.5, weight: FontWeight.w800, height: 1.3, color: fg)),
                  const SizedBox(height: 2),
                ],
                Text(message, style: AppFonts.panel(size: 12.5, height: 1.4, color: fg)),
                if (action) ...[
                  const SizedBox(height: 8),
                  Material(
                    color: icon,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: onAction,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                actionLabel!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppFonts.panel(size: 12.5, weight: FontWeight.w800, color: Colors.white),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.arrow_forward_rounded, size: 15, color: Colors.white),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          InkWell(
            onTap: onClose,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.close_rounded, size: 16, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// Moon / sun button from the web login's header: switches between the light
/// and dark themes, the new one spreading out from the button.
class _ThemeButton extends StatelessWidget {
  const _ThemeButton({required this.colors});

  final _LoginColors colors;

  @override
  Widget build(BuildContext context) {
    final dark = colors.isDark;
    return Tooltip(
      message: dark ? 'Switch to light mode' : 'Switch to dark mode',
      child: Material(
        color: colors.toggleBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.toggleBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => ThemeReveal.change(context, () => context.read<ThemeController>().toggle()),
          child: SizedBox(
            width: 38,
            height: 38,
            // Sun and moon spin into each other.
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              transitionBuilder: (child, animation) => RotationTransition(
                turns: Tween(
                  begin: -0.5,
                  end: 0.0,
                ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack)),
                child: ScaleTransition(scale: animation, child: child),
              ),
              child: Icon(
                dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                key: ValueKey(dark),
                size: 18,
                color: colors.toggleIcon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sign-in colours for each theme, from AdminLogin.css (light) and its
/// `data-panel-theme="dark"` rules (dark).
class _LoginColors {
  const _LoginColors({
    required this.isDark,
    required this.page,
    required this.card,
    required this.cardBorder,
    required this.cardShadows,
    required this.title,
    required this.muted,
    required this.label,
    required this.body,
    required this.faint,
    required this.accentText,
    required this.icon,
    required this.hint,
    required this.field,
    required this.fieldBorder,
    required this.checkboxBorder,
    required this.error,
    required this.link,
    required this.pillBg,
    required this.pillBorder,
    required this.pillIcon,
    required this.pillText,
    required this.toggleBg,
    required this.toggleBorder,
    required this.toggleIcon,
    required this.footer,
    required this.footerDot,
  });

  final bool isDark;
  final Color page;
  final List<Color> card;
  final Color cardBorder;
  final List<BoxShadow> cardShadows;
  final Color title;
  final Color muted;
  final Color label;
  final Color body;
  final Color faint;
  final Color accentText;
  final Color icon;
  final Color hint;
  final Color field;
  final Color fieldBorder;
  final Color checkboxBorder;
  final Color error;
  final Color link;
  final Color pillBg;
  final Color pillBorder;
  final Color pillIcon;
  final Color pillText;
  final Color toggleBg;
  final Color toggleBorder;
  final Color toggleIcon;
  final Color footer;
  final Color footerDot;

  // Over the daytime backdrop: a light page, a soft shadow and an outline so
  // the white card still stands out.
  static const light = _LoginColors(
    isDark: false,
    page: Color(0xFFE0F2FE),
    card: [Color(0xFFFFFFFF), Color(0xFFF8FAFC), Color(0xFFF1F5F9)],
    cardBorder: Color(0xFFE2E8F0),
    cardShadows: [
      BoxShadow(color: Color(0x2E0F172A), blurRadius: 60, offset: Offset(0, 24), spreadRadius: -12),
      BoxShadow(color: Color(0x1F2563EB), blurRadius: 30, offset: Offset(0, 12), spreadRadius: -8),
    ],
    title: Color(0xFF0F172A),
    muted: Color(0xFF64748B),
    label: Color(0xFF334155),
    body: Color(0xFF475569),
    faint: Color(0xFF94A3B8),
    accentText: Color(0xFF2563EB),
    icon: Color(0xFF64748B),
    hint: Color(0xFF94A3B8),
    field: Colors.white,
    fieldBorder: Color(0xFFCBD5E1),
    checkboxBorder: Color(0xFFCBD5E1),
    error: Color(0xFFDC2626),
    link: Color(0xFFEA580C),
    pillBg: Color(0x142563EB),
    pillBorder: Color(0x2E2563EB),
    pillIcon: Color(0xFF2563EB),
    pillText: Color(0xFF1E40AF),
    toggleBg: Color(0x0D0F172A),
    toggleBorder: Color(0x1F0F172A),
    toggleIcon: Color(0xFF334155),
    footer: Color(0xFF64748B),
    footerDot: Color(0xFF94A3B8),
  );

  static const dark = _LoginColors(
    isDark: true,
    page: Color(0xFF050A16),
    card: [Color(0xFF091122), Color(0xFF0D172E), Color(0xFF101C38)],
    cardBorder: Color(0x2E38BDF8),
    cardShadows: [
      BoxShadow(color: Color(0xD9000000), blurRadius: 90, offset: Offset(0, 35), spreadRadius: -15),
      BoxShadow(color: Color(0x99000000), blurRadius: 40, offset: Offset(0, 20), spreadRadius: -10),
    ],
    title: Color(0xFFF8FAFC),
    muted: Color(0xFF94A3B8),
    label: Color(0xFFCBD5E1),
    body: Color(0xFFCBD5E1),
    faint: Color(0xFF64748B),
    accentText: Color(0xFF60A5FA),
    icon: Color(0xFF8A9BB5),
    hint: Color(0xFF64748B),
    field: Color(0xFF0D172E),
    fieldBorder: Color(0xFF1E2F4F),
    checkboxBorder: Color(0xFF334155),
    error: Color(0xFFF87171),
    link: Color(0xFFF97316),
    pillBg: Color(0x591E3A8A),
    pillBorder: Color(0x4D60A5FA),
    pillIcon: Color(0xFF60A5FA),
    pillText: Color(0xFF93C5FD),
    toggleBg: Color(0xA60F172A),
    toggleBorder: Color(0x24FFFFFF),
    toggleIcon: Color(0xFFEA580C),
    footer: Color(0xFF64748B),
    footerDot: Color(0xFF334155),
  );
}
