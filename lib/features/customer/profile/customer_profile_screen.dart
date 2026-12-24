import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../calculator/material_calculator_screen.dart';
import '../widgets/web_form.dart';
import '../../../widgets/web_dropdown.dart';

/// Validation of the profile form (`zbe`), or null when it can be saved.
String? validateProfileForm({required String fullName, required String phone}) {
  if (fullName.trim().isEmpty) return 'Please enter your full name.';
  if (phone.isNotEmpty && phone.replaceAll(RegExp(r'\D'), '').length < 10) {
    return 'Please enter a valid 10-digit mobile number.';
  }
  return null;
}

/// Validation of the password form (`zbe`), or null when it can be sent.
String? validatePasswordForm({required String newPassword, required String confirmPassword}) {
  if (newPassword.isEmpty) return 'Please enter a new password.';
  if (newPassword.length < 6) return 'New password must be at least 6 characters.';
  if (newPassword != confirmPassword) return 'New passwords do not match.';
  return null;
}

/// The avatar text: the first two characters of the name, upper-cased.
String profileAvatarText(String name) {
  final s = name.isEmpty ? 'C' : name;
  return (s.length > 2 ? s.substring(0, 2) : s).toUpperCase();
}

/// Account tab — the website's profile page (`zbe`): account card with
/// customer services, then "Profile Information" and "Security & Password".
class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({super.key});

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _current = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirm = TextEditingController();
  final _email = TextEditingController();
  String _location = '';
  String _profileImage = '';
  bool _security = false;
  bool _saving = false;
  bool _showCurrent = false, _showNew = false, _showConfirm = false;

  @override
  void initState() {
    super.initState();
    _fill();
    final auth = context.read<AuthController>();
    auth.refreshProfile(silent: true).then((_) {
      if (mounted) setState(_fill);
    }).catchError((_) {});
  }

  void _fill() {
    final raw = context.read<AuthController>().user?.raw ?? const {};
    _name.text = str(raw, const ['fullName', 'name']);
    _phone.text = str(raw, const ['phone']);
    _location = str(raw, const ['district', 'location']);
    _address.text = str(raw, const ['address']);
    _profileImage = str(raw, const ['profileImage']);
    _email.text = str(raw, const ['email']);
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _current, _newPassword, _confirm, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final files = await pickImages();
    if (files.isEmpty || !mounted) return;
    final file = files.first;
    final mime = mimeTypeFor(file.extension);
    if (!mime.startsWith('image/')) {
      showSnack(context, 'Please choose a valid image file (PNG, JPG, WEBP).');
      return;
    }
    final bytes = await file.file.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 5 * 1024 * 1024) {
      showSnack(context, 'Image size must be less than 5MB.');
      return;
    }
    setState(() => _profileImage = 'data:$mime;base64,${base64Encode(bytes)}');
    showSnack(context, 'Image chosen! Click "Save Profile" to apply.');
  }

  Future<void> _saveProfile() async {
    final error = validateProfileForm(fullName: _name.text, phone: _phone.text);
    if (error != null) return showSnack(context, error);
    final location = _location.trim();
    setState(() => _saving = true);
    try {
      await context.read<AuthController>().updateProfile({
        'fullName': _name.text.trim(),
        'phone': _phone.text.trim(),
        'location': location,
        'district': location,
        'deliveryDistrict': location,
        'address': _address.text.trim(),
        'profileImage': _profileImage,
      });
      if (mounted) showSnack(context, 'Your profile details have been saved successfully!');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message.isEmpty ? 'Failed to update profile.' : e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePassword() async {
    final error = validatePasswordForm(newPassword: _newPassword.text, confirmPassword: _confirm.text);
    if (error != null) return showSnack(context, error);
    setState(() => _saving = true);
    try {
      await context.read<AuthController>().updateProfile({
        'currentPassword': _current.text,
        'password': _newPassword.text,
      });
      if (!mounted) return;
      showSnack(context, 'Password updated successfully!');
      _current.clear();
      _newPassword.clear();
      _confirm.clear();
      setState(() => _security = false);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message.isEmpty ? 'Failed to change password.' : e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Sign Out',
          style: AppFonts.display(size: 18, weight: FontWeight.w700, color: WebColors.textPrimary),
        ),
        content: Text(
          'Are you sure you want to sign out of your account?',
          style: AppFonts.body(size: 14, color: WebColors.textSecondary, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: WebColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await context.read<AuthController>().signOut();
    messenger.showSnackBar(const SnackBar(content: Text('You have signed out safely.')));
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    if (user == null) return const SizedBox.shrink();
    final raw = user.raw;
    final email = str(raw, const ['email']);
    final shownName = _name.text.isNotEmpty ? _name.text : str(raw, const ['fullName', 'name'], 'Valued Customer');
    final avatar = profileAvatarText(
      _name.text.isNotEmpty ? _name.text : str(raw, const ['fullName', 'name', 'email'], 'C'),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('My Profile')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          _header(context),
          const SizedBox(height: 12),
          _Card(
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      clipBehavior: Clip.antiAlias,
                      decoration: const BoxDecoration(color: WebColors.safety600, shape: BoxShape.circle),
                      child: _profileImage.isEmpty
                          ? Center(
                              child: Text(
                                avatar,
                                style: AppFonts.display(size: 28, weight: FontWeight.w700, color: Colors.white),
                              ),
                            )
                          : _profileImage.startsWith('data:')
                          ? Image.memory(base64Decode(_profileImage.split(',').last), fit: BoxFit.cover)
                          : AppNetworkImage(_profileImage),
                    ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Material(
                        color: WebColors.slate900,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Change Profile Picture',
                          visualDensity: VisualDensity.compact,
                          onPressed: _saving ? null : _pickPhoto,
                          icon: const Icon(Icons.photo_camera_outlined, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  shownName,
                  textAlign: TextAlign.center,
                  style: AppFonts.display(size: 19, weight: FontWeight.w700, color: WebColors.textPrimary),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    'Verified Customer',
                    style: AppFonts.body(size: 11, weight: FontWeight.w700, color: const Color(0xFF047857)),
                  ),
                ),
                const SizedBox(height: 12),
                _info(Icons.mail_outline_rounded, email.isEmpty ? 'No email registered' : email),
                if (_phone.text.isNotEmpty) _info(Icons.call_outlined, _phone.text),
                if (_location.isNotEmpty) _info(Icons.location_on_outlined, '$_location, Tamil Nadu'),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _signOut,
                    icon: const Icon(Icons.logout_rounded, size: 17, color: WebColors.danger),
                    label: const Text('Sign Out', style: TextStyle(color: WebColors.danger)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Customer Services',
                  style: AppFonts.display(size: 15, weight: FontWeight.w700, color: WebColors.textPrimary),
                ),
                const SizedBox(height: 4),
                _link(Icons.inventory_2_outlined, 'My Orders & Shipments', () => context.go('/orders')),
                _link(Icons.calculate_outlined, 'Material Volume Calculator', () => openMaterialCalculator(context)),
                _link(Icons.shopping_cart_outlined, 'Active Quotation Cart', () => context.go('/cart')),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.person_outline_rounded), label: Text('Profile Information')),
                    ButtonSegment(value: true, icon: Icon(Icons.shield_outlined), label: Text('Security & Password')),
                  ],
                  selected: {_security},
                  onSelectionChanged: (s) => setState(() => _security = s.first),
                ),
                const SizedBox(height: 16),
                if (_security) ..._securityForm() else ..._detailsForm(email),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.verified_user_outlined, size: 15, color: WebColors.safety600),
            const SizedBox(width: 4),
            Text(
              'Customer Account',
              style: AppFonts.body(size: 12, weight: FontWeight.w700, color: WebColors.safety600),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'My Profile & Preferences',
          style: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary),
        ),
        const SizedBox(height: 2),
        // Text(
        //   'Manage your personal information, delivery location and login security.',
        //   style: AppFonts.body(size: 12.5, color: WebColors.textSecondary, height: 1.4),
        // ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => context.go('/orders'),
              icon: const Icon(Icons.inventory_2_outlined, size: 16),
              label: const Text('My Orders'),
            ),
            OutlinedButton.icon(
              onPressed: () => openMaterialCalculator(context),
              icon: const Icon(Icons.calculate_outlined, size: 16),
              label: const Text('Material Calculator'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _info(IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, size: 17, color: WebColors.textMuted),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: AppFonts.body(size: 13, color: WebColors.textBody))),
      ],
    ),
  );

  Widget _link(IconData icon, String label, VoidCallback onTap) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Icon(icon, size: 19, color: WebColors.safety500),
    title: Text(label, style: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.textPrimary)),
    trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: WebColors.textSubtle),
    onTap: onTap,
  );

  List<Widget> _detailsForm(String email) {
    final districts = [...tamilNaduDistricts, if (_location.isNotEmpty && !tamilNaduDistricts.contains(_location)) _location];
    return [
      const WebFieldLabel('Full Name', required: true),
      TextField(
        controller: _name,
        onChanged: (_) => setState(() {}),
        style: webInputText,
        decoration: webInputDecoration(hint: 'Your full name', icon: Icons.person_outline_rounded),
      ),
      const SizedBox(height: 14),
      const WebFieldLabel('Mobile Phone Number'),
      TextField(
        controller: _phone,
        onChanged: (_) => setState(() {}),
        keyboardType: TextInputType.phone,
        style: webInputText,
        decoration: webInputDecoration(hint: '10-digit mobile number', icon: Icons.call_outlined),
      ),
      const SizedBox(height: 14),
      const WebFieldLabel('Email Address (primary login)'),
      TextField(
        controller: _email,
        enabled: false,
        style: webInputText,
        decoration: webInputDecoration(
          hint: '',
          icon: Icons.mail_outline_rounded,
          suffix: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_rounded, size: 14, color: Color(0xFF059669)),
                const SizedBox(width: 3),
                Text(
                  'Verified',
                  style: AppFonts.body(size: 11, weight: FontWeight.w700, color: const Color(0xFF059669)),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      const WebFieldLabel('Delivery District (Tamil Nadu)'),
      WebDropdownField<String>(
        key: ValueKey('district-$_location'),
        initialValue: _location,
        isExpanded: true,
        menuMaxHeight: 380,
        style: webInputText,
        decoration: webInputDecoration(hint: 'Select District...', icon: Icons.location_on_outlined),
        items: [
          const DropdownMenuItem(value: '', child: Text('Select District...')),
          for (final d in districts) DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => _location = v ?? ''),
      ),
      const SizedBox(height: 4),
      // Text(
      //   'Selecting your district configures regional delivery timelines and transport rate calculations.',
      //   style: AppFonts.body(size: 11, color: WebColors.slate500, height: 1.4),
      // ),
      const SizedBox(height: 14),
      const WebFieldLabel('Delivery Site Address / Landmark'),
      TextField(
        controller: _address,
        minLines: 3,
        maxLines: 3,
        style: webInputText,
        decoration: webInputDecoration(
          hint: 'e.g. Construction Site #4, Near Ring Road, Salem...',
          icon: Icons.home_work_outlined,
        ),
      ),
      const SizedBox(height: 14),
      // Text(
      //   'Save whenever you update your contact or address.',
      //   style: AppFonts.body(size: 11.5, color: WebColors.slate500),
      // ),
      const SizedBox(height: 8),
      ElevatedButton.icon(
        onPressed: _saving ? null : _saveProfile,
        icon: _saving
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.save_outlined, size: 18),
        label: Text(_saving ? 'Saving...' : 'Save Changes'),
      ),
    ];
  }

  List<Widget> _securityForm() {
    Widget password(
      String label,
      bool required,
      TextEditingController c,
      String hint,
      bool visible,
      VoidCallback toggle,
    ) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WebFieldLabel(label, required: required),
            TextField(
              controller: c,
              obscureText: !visible,
              style: webInputText,
              decoration: webInputDecoration(
                hint: hint,
                icon: Icons.lock_outline_rounded,
                suffix: IconButton(
                  onPressed: toggle,
                  icon: Icon(visible ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return [
      Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(color: WebColors.safety50, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.shield_outlined, size: 20, color: WebColors.safety600),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Keep Your Account Secure',
                    style: AppFonts.body(size: 13, weight: FontWeight.w700, color: WebColors.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Never share your RPC Builders login password. Ensure your password is at least 6 characters.',
                    style: AppFonts.body(size: 12, color: WebColors.textSecondary, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      password(
        'Current Password (Optional if newly registered)',
        false,
        _current,
        'Enter current password',
        _showCurrent,
        () => setState(() => _showCurrent = !_showCurrent),
      ),
      password(
        'New Password',
        true,
        _newPassword,
        'Min. 6 characters',
        _showNew,
        () => setState(() => _showNew = !_showNew),
      ),
      password(
        'Confirm New Password',
        true,
        _confirm,
        'Re-enter new password',
        _showConfirm,
        () => setState(() => _showConfirm = !_showConfirm),
      ),
      ElevatedButton.icon(
        onPressed: _saving ? null : _savePassword,
        icon: _saving
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.lock_outline_rounded, size: 18),
        label: Text(_saving ? 'Updating Password...' : 'Update Password'),
      ),
    ];
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: WebColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }
}
