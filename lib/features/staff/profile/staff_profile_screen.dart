import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/models/app_user.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../permissions.dart';
import '../widgets/staff_widgets.dart';
import '../../../widgets/web_dropdown.dart';

// Staff profile — the web panel's /admin/profile page (oOe): the profile
// header (photo, name, role, "Active Account", contact line), the Security
// Authority box, and the two tabs "Personal & Contact Details" and
// "Security & Password". Fields stay read-only until Edit, as on the web.

/// The role name the web's auth hook exposes (role.name, else roleName, else a
/// role string that isn't an id).
String _roleNameOf(Json raw) {
  final role = raw['role'];
  if (role is Map && str(asJson(role), const ['name']).isNotEmpty) return str(asJson(role), const ['name']);
  final explicit = str(raw, const ['roleName']);
  if (explicit.isNotEmpty) return explicit;
  if (role is String && !RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(role)) return role;
  return '';
}

/// The web's label for the role tag: roleName, else "Super Admin" / "Admin".
String profileRoleLabel(Json raw, {required bool isSuperAdmin}) {
  final name = _roleNameOf(raw);
  return name.isNotEmpty ? name : (isSuperAdmin ? 'Super Admin' : 'Admin');
}

/// The web's display name: fullName || name || username || 'Admin User'.
String profileDisplayName(Json raw) => str(raw, const ['fullName', 'name', 'username'], 'Admin User');

/// PUT /auth/profile body, built like the web's onFinish: `location` takes the
/// district when one is picked; `profileImage` is sent only when the photo
/// was changed or removed ('' removes it).
Json profileUpdatePayload({
  required String fullName,
  required String phone,
  String? district,
  required String location,
  required String pincode,
  required String address,
  String? profileImage,
}) {
  final d = district ?? '';
  return {
    'fullName': fullName.trim(),
    'phone': phone.trim(),
    'district': d,
    'location': d.isNotEmpty ? d : location,
    'pincode': pincode.trim(),
    'address': address.trim(),
    'profileImage': ?profileImage,
  };
}

final _phonePattern = RegExp(r'^[0-9+\-\s]{7,15}$');
final _pincodePattern = RegExp(r'^[0-9]{4,6}$');

class StaffProfileScreen extends StatefulWidget {
  const StaffProfileScreen({super.key});

  @override
  State<StaffProfileScreen> createState() => _StaffProfileScreenState();
}

class _StaffProfileScreenState extends State<StaffProfileScreen> {
  final _profileForm = GlobalKey<FormState>();
  final _passwordForm = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _location = TextEditingController();
  final _pincode = TextEditingController();
  final _address = TextEditingController();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  String? _district;

  /// The photo shown in the avatar ('' = none).
  String _photo = '';

  /// A new photo (data URL) or '' for a removed one, sent on save; null while
  /// the photo is unchanged.
  String? _photoPatch;

  /// Edit mode — the web's `x`: the forms are read-only until Edit.
  bool _editing = false;
  int _tab = 0;
  bool _saving = false;
  bool _changingPassword = false;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _fillFromUser();
    // The web refetches the profile (GET /auth/panel/me) every time it opens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh(silent: true));
  }

  @override
  void dispose() {
    for (final c in [_fullName, _phone, _email, _location, _pincode, _address, _current, _new, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Json get _raw => context.read<AuthController>().user?.raw ?? const {};

  /// The web's setFieldsValue from the saved profile.
  void _fillFromUser() {
    final d = _raw;
    _fullName.text = str(d, const ['fullName', 'name']);
    _phone.text = str(d, const ['phone']);
    _email.text = str(d, const ['email']);
    final district = str(d, const ['district', 'location']);
    _district = district.isEmpty ? null : district;
    _location.text = str(d, const ['location']);
    _pincode.text = str(d, const ['pincode']);
    _address.text = str(d, const ['address']);
    _photo = str(d, const ['profileImage']);
    _photoPatch = null;
  }

  Future<void> _refresh({bool silent = false}) async {
    setState(() => _refreshing = true);
    try {
      await context.read<AuthController>().refreshProfile(silent: silent);
      if (!mounted) return;
      // A refetch refills the form unless the user is editing it.
      if (!_editing) setState(_fillFromUser);
    } catch (e) {
      if (mounted && !silent) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _pickPhoto() async {
    final files = await pickImages();
    if (files.isEmpty || !mounted) return;
    final file = files.first;
    if (!const {'png', 'jpg', 'jpeg', 'webp'}.contains(file.extension)) {
      showSnack(context, 'Please choose a valid image file (PNG, JPG, or WEBP).');
      return;
    }
    final bytes = await file.file.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 5 * 1024 * 1024) {
      showSnack(context, 'Image file size must be less than 5MB.');
      return;
    }
    final url = 'data:${mimeTypeFor(file.extension)};base64,${base64Encode(bytes)}';
    setState(() {
      _photo = url;
      _photoPatch = url;
    });
    showSnack(context, 'Photo selected. Click "Save Profile Changes" below to save.');
  }

  void _removePhoto() {
    setState(() {
      _photo = '';
      _photoPatch = '';
    });
    showSnack(context, 'Photo removed from preview. Click "Save Profile Changes" below to apply.');
  }

  /// "Reset Changes" — back to the saved values, still editing.
  void _reset({bool silent = false}) {
    setState(_fillFromUser);
    if (!silent) showSnack(context, 'Form reverted to current saved profile values.');
  }

  /// "Cancel" — reverts both forms and leaves edit mode.
  void _cancel() {
    _reset(silent: true);
    _current.clear();
    _new.clear();
    _confirm.clear();
    setState(() => _editing = false);
  }

  Future<void> _saveProfile() async {
    if (!_profileForm.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await context.read<AuthController>().updateProfile(
        profileUpdatePayload(
          fullName: _fullName.text,
          phone: _phone.text,
          district: _district,
          location: _location.text,
          pincode: _pincode.text,
          address: _address.text,
          profileImage: _photoPatch,
        ),
      );
      if (!mounted) return;
      setState(() {
        _photoPatch = null;
        _editing = false;
      });
      showSnack(context, 'Your profile details have been updated successfully!');
      _refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message.isEmpty ? 'Failed to update profile details.' : e.message);
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to update profile details.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changePassword() async {
    if (!_passwordForm.currentState!.validate()) return;
    setState(() => _changingPassword = true);
    try {
      final res = await context.read<ApiClient>().put(
        '/auth/change-password',
        body: {'currentPassword': _current.text, 'newPassword': _new.text, 'confirmPassword': _confirm.text},
      );
      if (!mounted) return;
      final message = str(asJson(res), const ['message']);
      showSnack(context, message.isEmpty ? 'Password changed successfully!' : message);
      _current.clear();
      _new.clear();
      _confirm.clear();
      setState(() => _editing = false);
    } on ApiException catch (e) {
      if (mounted) {
        showSnack(
          context,
          e.message.isEmpty ? 'Failed to change password. Please check your current password.' : e.message,
        );
      }
    } catch (_) {
      if (mounted) showSnack(context, 'Failed to change password. Please check your current password.');
    } finally {
      if (mounted) setState(() => _changingPassword = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user ?? AppUser.signedOut(SessionType.staff);
    final p = Permissions.of(user);
    final raw = user.raw;
    final name = profileDisplayName(raw);
    final role = profileRoleLabel(raw, isSuperAdmin: p.isSuperAdmin);
    return Scaffold(
      appBar: AppBar(
        title: const LiveTitle(Text('My Profile')),
flexibleSpace: const AppBarSkyline(),
        bottom: _refreshing
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            _header(raw, name, role),
            const SizedBox(height: 12),
            _authority(role, p.isSuperAdmin),
            const SizedBox(height: 12),
            _tabsCard(),
          ],
        ),
      ),
    );
  }

  // ─── Header card ────────────────────────────────────────────────────────────

  Widget _header(Json raw, String name, String role) {
    final c = context.panel;
    final email = str(raw, const ['email'], 'admin@rpcbuild.com');
    final phone = str(raw, const ['phone']);
    final place = str(raw, const ['district', 'location']);
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: const Color(0xFF94A3B8)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(text, style: AppFonts.panel(size: 13, color: c.textMuted)),
          ),
        ],
      ),
    );
    return PanelCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 96,
                height: 96,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: _photo.isEmpty
                      ? const LinearGradient(colors: [Color(0xFFEA580C), Color(0xFFF97316)])
                      : null,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 3),
                ),
                child: _photo.isNotEmpty
                    ? AppNetworkImage(_photo)
                    : Center(
                        child: Text(
                          (name.isEmpty ? 'A' : name[0]).toUpperCase(),
                          style: AppFonts.panel(size: 36, weight: FontWeight.w700, color: Colors.white),
                        ),
                      ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Tooltip(
                  message: _editing ? 'Upload new photo' : 'Click Edit to change profile photo',
                  child: Opacity(
                    opacity: _editing ? 1 : 0.65,
                    child: Material(
                      color: const Color(0xFFEA580C),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _editing && !_saving ? _pickPhoto : null,
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.photo_camera_outlined, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            name,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 20, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              Pill(role, color: const Color(0xFFEA580C)),
              const Pill('Active Account', color: Color(0xFF16A34A)),
            ],
          ),
          const SizedBox(height: 6),
          line(RpcIcons.mail, email),
          if (phone.isNotEmpty) line(RpcIcons.call, phone),
          if (place.isNotEmpty) line(Icons.location_on_outlined, place),
          const SizedBox(height: 8),
          if (_editing && _photo.isNotEmpty)
            TextButton.icon(
              onPressed: _removePhoto,
              icon: Icon(Icons.delete_outline_rounded, size: 17, color: c.danger),
              label: Text('Remove Photo', style: AppFonts.panel(size: 12.5, color: c.danger)),
            ),
          Text(
            _editing
                ? 'Click camera badge on avatar to upload. PNG, JPG or WEBP up to 5MB.'
                : 'Click Edit below to update profile photo, personal details, or password.',
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
        ],
      ),
    );
  }

  /// The "Security Authority" box beside the web header.
  Widget _authority(String role, bool isSuperAdmin) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SECURITY AUTHORITY',
            style: AppFonts.panel(size: 11, weight: FontWeight.w600, letterSpacing: 0.5, color: c.textMuted),
          ),
          const SizedBox(height: 4),
          Text(
            isSuperAdmin ? 'Full System Root' : '$role Console',
            style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text('Verified Staff Operator', style: AppFonts.panel(size: 11, color: c.textMuted)),
        ],
      ),
    );
  }

  // ─── Tabs ───────────────────────────────────────────────────────────────────

  Widget _tabsCard() {
    final c = context.panel;
    Widget tab(int index, IconData icon, String label) {
      final on = _tab == index;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tab = index),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: on ? c.action : Colors.transparent, width: 2)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: on ? c.action : c.textMuted),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: on ? c.action : c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: _editing
                ? OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      textStyle: AppFonts.panel(size: 12.5, weight: FontWeight.w600),
                    ),
                    onPressed: _saving || _changingPassword ? null : _cancel,
                    icon: const Icon(Icons.close_rounded, size: 15),
                    label: const Text('Cancel'),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEA580C),
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      textStyle: AppFonts.panel(size: 12.5, weight: FontWeight.w600),
                    ),
                    onPressed: () => setState(() => _editing = true),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Edit'),
                  ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              tab(0, Icons.person_outline_rounded, 'Personal & Contact Details'),
              tab(1, Icons.lock_outline_rounded, 'Security & Password'),
            ],
          ),
          Divider(height: 1, color: c.borderSubtle),
          const SizedBox(height: 14),
          if (_tab == 0) _detailsTab() else _securityTab(),
        ],
      ),
    );
  }

  Widget _intro(String title, String text) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary)),
          const SizedBox(height: 4),
          Text(text, style: AppFonts.panel(size: 13, color: c.textMuted)),
        ],
      ),
    );
  }

  InputDecoration _deco(String label, {IconData? icon, String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, size: 20, color: const Color(0xFF94A3B8)),
  );

  Widget _detailsTab() {
    final district = _district;
    // A saved district outside the list still shows, as in the web's select.
    final districts = [
      if (district != null && !tamilNaduDistricts.contains(district)) district,
      ...tamilNaduDistricts,
    ];
    const gap = SizedBox(height: 12);
    return Form(
      key: _profileForm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _intro(
            'Profile Information',
            'Update your personal identity details, active contact phone, and operating address below.',
          ),
          TextFormField(
            controller: _fullName,
            enabled: _editing,
            decoration: _deco('Full Name', icon: Icons.person_outline_rounded, hint: 'e.g. John Doe'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter your full name' : null,
          ),
          gap,
          TextFormField(
            controller: _phone,
            enabled: _editing,
            keyboardType: TextInputType.phone,
            decoration: _deco('Mobile / Phone Number', icon: RpcIcons.call, hint: 'e.g. 9876543210'),
            validator: (v) =>
                (v ?? '').isNotEmpty && !_phonePattern.hasMatch(v!) ? 'Please enter a valid phone number' : null,
          ),
          gap,
          TextFormField(
            controller: _email,
            enabled: false,
            decoration: _deco('Email Address', icon: RpcIcons.mail).copyWith(
              suffixIcon: const Tooltip(
                triggerMode: TooltipTriggerMode.tap,
                message: 'Email address is tied to your login authentication credentials and cannot be edited '
                    'directly.',
                child: Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFF94A3B8)),
              ),
            ),
          ),
          gap,
          WebDropdownField<String>(
            key: ValueKey('district-$district'),
            initialValue: district,
            isExpanded: true,
            decoration: _deco('District / Operational Region', hint: 'Select your district').copyWith(
              suffixIcon: _editing && district != null
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => setState(() => _district = null),
                    )
                  : null,
            ),
            items: [
              for (final d in districts) DropdownMenuItem(value: d, child: Text(d)),
            ],
            onChanged: _editing ? (v) => setState(() => _district = v) : null,
          ),
          gap,
          TextFormField(
            controller: _location,
            enabled: _editing,
            decoration: _deco('City / Town / Area', icon: Icons.location_on_outlined, hint: 'e.g. Gandhipuram'),
          ),
          gap,
          TextFormField(
            controller: _pincode,
            enabled: _editing,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: _deco('Postal Pincode', icon: Icons.location_on_outlined, hint: 'e.g. 641012'),
            validator: (v) =>
                (v ?? '').isNotEmpty && !_pincodePattern.hasMatch(v!) ? 'Please enter a valid postal pincode' : null,
          ),
          gap,
          TextFormField(
            controller: _address,
            enabled: _editing,
            minLines: 3,
            maxLines: 3,
            decoration: _deco(
              'Complete Postal Address',
              hint: 'Enter your complete street address, door no, building, landmark...',
            ),
          ),
          if (_editing) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEA580C)),
              onPressed: _saving ? null : _saveProfile,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined, size: 18),
              label: const Text('Save Profile Changes'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : _reset,
                    child: const Text('Reset Changes'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : _cancel,
                    child: const Text('Cancel'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _securityTab() {
    final c = context.panel;
    const gap = SizedBox(height: 12);
    const guidelines = [
      (
        'Password Strength Recommendation',
        'Use at least 6 characters (8+ recommended). Combine uppercase letters, lowercase letters, numbers, and '
            'special symbols for stronger protection.',
      ),
      (
        'Current Password Verification',
        'You must verify your current active password before applying a new one to prevent unauthorized '
            'credential alterations.',
      ),
      (
        'Salted Hashing & Storage',
        'Passwords are one-way hashed using salted bcrypt algorithms prior to storage. No plaintext credentials are '
            'ever maintained.',
      ),
      (
        'Identity Recovery',
        'If you lose access or forget your current password, contact a Super Administrator to trigger an '
            'authorized identity reset.',
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _intro(
          'Change Account Password',
          'To protect your administrative account, ensure your password is unique and at least 6 characters long.',
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: c.isDark ? 0.16 : 0.07),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.primary.withValues(alpha: 0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: c.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Password Security Tip',
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'You must provide your current password to confirm your identity before setting a new password.',
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Form(
          key: _passwordForm,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _current,
                enabled: _editing,
                obscureText: true,
                decoration: _deco(
                  'Current Password',
                  icon: Icons.key_outlined,
                  hint: 'Enter your current password',
                ),
                validator: (v) => (v ?? '').isEmpty ? 'Please enter your current password' : null,
              ),
              gap,
              TextFormField(
                controller: _new,
                enabled: _editing,
                obscureText: true,
                decoration: _deco('New Password', icon: Icons.lock_outline_rounded, hint: 'Enter at least 6 characters'),
                validator: (v) {
                  if ((v ?? '').isEmpty) return 'Please enter your new password';
                  if (v!.length < 6) return 'New password must be at least 6 characters';
                  return null;
                },
              ),
              gap,
              TextFormField(
                controller: _confirm,
                enabled: _editing,
                obscureText: true,
                decoration: _deco(
                  'Confirm New Password',
                  icon: Icons.lock_outline_rounded,
                  hint: 'Re-enter your new password',
                ),
                validator: (v) {
                  if ((v ?? '').isEmpty) return 'Please confirm your new password';
                  if (v != _new.text) return 'The two passwords do not match';
                  return null;
                },
              ),
              if (_editing) ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEA580C)),
                        onPressed: _changingPassword ? null : _changePassword,
                        icon: _changingPassword
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.lock_outline_rounded, size: 18),
                        label: const Text('Update Password'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: _changingPassword ? null : _cancel,
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        // "Password Security Guidelines" panel.
        Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.borderCard),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.key_outlined, size: 18, color: Color(0xFFEA580C)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Password Security Guidelines',
                          style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Text(
                          'Standard operating protocol for administrative accounts',
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Divider(height: 28, color: c.borderSubtle),
              for (final (title, text) in guidelines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF10B981)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(text, style: AppFonts.panel(size: 12, color: c.textMuted, height: 1.5)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFEA580C).withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 15, color: Color(0xFFEA580C)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'All administrative security events and password updates are tracked in system audit logs.',
                        style: AppFonts.panel(size: 11.5, color: c.textMuted, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
