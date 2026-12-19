import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../permissions.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'user_detail_screen.dart' show otherAccessOptions;
import 'users_models.dart';
import 'users_repository.dart';
import 'users_widgets.dart';
import '../../../widgets/web_dropdown.dart';

/// Everything the Create / Edit User form needs.
class _UserFormData {
  _UserFormData({
    required this.user,
    required this.roles,
    required this.users,
    required this.nextIds,
    required this.vendors,
    required this.agents,
  });

  final StaffUser? user;
  final List<RoleRecord> roles;
  final List<StaffUser> users;
  final Json nextIds;
  final List<Json> vendors;
  final List<Json> agents;
}

/// Name / email / phone / location a vendor or agent record fills in (`fG`).
Map<String, String> linkedUserDetails(Json record, String type) => type == 'agent'
    ? {
        'fullName': str(record, const ['agentName']),
        'email': str(record, const ['agentEmail']),
        'phone': str(record, const ['agentNumber']),
        'location': str(record, const ['agentDistrict', 'agentCompany']),
      }
    : {
        'fullName': str(record, const ['companyName', 'vendorName', 'contactPerson']),
        'email': str(record, const ['email']),
        'phone': str(record, const ['phone', 'mobileNumber1']),
        'location': str(record, const ['district', 'city', 'taluk', 'state']),
      };

/// Whether a field still holds the value fetched from the record (`uRe`):
/// phones compare on their last 10 digits, the rest case-insensitively.
bool sameAsFetched(String field, String current, String fetched) {
  if (field == 'phone') {
    String digits(String v) {
      final d = v.replaceAll(RegExp(r'\D'), '');
      return d.length > 10 ? d.substring(d.length - 10) : d;
    }

    return digits(current).isNotEmpty && digits(current) == digits(fetched);
  }
  return current.trim().toLowerCase() == fetched.trim().toLowerCase();
}

/// Create / edit a staff, vendor or agent login — the web's user modal
/// (`dRe`), as a full screen.
class UserFormScreen extends StatelessWidget {
  const UserFormScreen({super.key, this.userId, this.initialDesignation});

  final String? userId;
  final String? initialDesignation;

  bool get isEdit => userId != null && userId!.isNotEmpty;

  Future<_UserFormData> _load(UsersRepository repo) async {
    Future<T> soft<T>(Future<T> f, T fallback) async {
      try {
        return await f;
      } catch (_) {
        return fallback;
      }
    }

    final results = await Future.wait<Object?>([
      repo.assignableRoles(),
      soft(repo.users(), <StaffUser>[]),
      isEdit ? Future.value(const <String, dynamic>{}) : soft(repo.nextIds(), const <String, dynamic>{}),
      soft(repo.vendors(), <Json>[]),
      soft(repo.agents(), <Json>[]),
    ]);
    final users = results[1] as List<StaffUser>;
    StaffUser? user;
    if (isEdit) {
      for (final u in users) {
        if (u.id == userId) user = u;
      }
      user ??= await repo.user(userId!);
    }
    return _UserFormData(
      user: user,
      roles: results[0] as List<RoleRecord>,
      users: users,
      nextIds: results[2] as Json,
      vendors: results[3] as List<Json>,
      agents: results[4] as List<Json>,
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = isEdit ? 'Edit User Account' : 'Create New User Account';
    final repo = UsersRepository.of(context);
    return AsyncBuilder<_UserFormData>(
      load: () => _load(repo),
      frame: (child) => Scaffold(
        appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: child,
      ),
      builder: (context, data, _) {
        final user = data.user;
        if (user != null) {
          // The web's checks before it opens the edit modal (`St`).
          final perms = UserRolePerms.of(context);
          final denied = !perms.userUpdate
              ? 'You do not have permission to edit users.'
              : user.isSuperAdmin && !perms.isSuperRole
              ? 'Only a SuperAdmin can modify another SuperAdmin account.'
              : !user.isActive
              ? 'Suspended users cannot be edited. Activate the user first.'
              : null;
          if (denied != null) return ActionDenied(title: title, message: denied);
        }
        return _UserForm(data: data, repo: repo, initialDesignation: initialDesignation, title: title);
      },
    );
  }
}

class _UserForm extends StatefulWidget {
  const _UserForm({required this.data, required this.repo, required this.title, this.initialDesignation});

  final _UserFormData data;
  final UsersRepository repo;
  final String title;
  final String? initialDesignation;

  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  String _type = 'custom';
  String? _vendorId;
  String? _agentId;
  String? _location;
  String? _designation;
  String? _roleId;
  Set<String> _otherAccess = {};
  bool _active = true;
  bool _hidden = true;
  bool _saving = false;
  bool _vendorMissing = false;
  String? _error;

  StaffUser? get _user => widget.data.user;
  bool get _isEdit => _user != null;
  bool get _superRecord => _user?.isSuperAdmin ?? false;

  @override
  void initState() {
    super.initState();
    final u = _user;
    if (u != null) {
      // The edit form state the web builds (`St`).
      final agent = u.agentRef;
      final vendor = u.vendorRef;
      final designation = u.designation;
      _type = _superRecord
          ? 'custom'
          : str(u.raw, const ['userType']).isNotEmpty
          ? str(u.raw, const ['userType'])
          : agent.isNotEmpty || designation == 'Agent'
          ? 'agent'
          : vendor.isNotEmpty || designation == 'Vendor'
          ? 'vendor'
          : 'custom';
      _vendorId = _superRecord || vendor.isEmpty ? null : vendor;
      _agentId = _superRecord || agent.isEmpty ? null : agent;
      _name.text = str(u.raw, const ['fullName', 'name']);
      _email.text = u.email;
      _phone.text = u.phone;
      _location = u.location.isEmpty ? null : u.location;
      _designation = _type == 'vendor'
          ? 'Vendor'
          : _type == 'agent'
          ? 'Agent'
          : _superRecord
          ? superAdminDesignation
          : (designation.isEmpty ? null : designation);
      _roleId = _resolveRole(u);
      _otherAccess = u.otherAccessIds.toSet();
      _active = u.isActive;
    } else {
      // "Add" on a designation card opens the form preset to it (`xt`).
      final d = (widget.initialDesignation ?? '').trim();
      if (d.isNotEmpty) {
        _type = d == 'Vendor' ? 'vendor' : (d == 'Agent' ? 'agent' : 'custom');
        _designation = d;
        _roleId = _firstRoleWhere((r) => r.designation == d);
      }
    }
  }

  /// The user's role id, matched by id or by name.
  String? _resolveRole(StaffUser u) {
    final raw = u.raw['role'];
    var id = u.roleId;
    for (final r in widget.data.roles) {
      if (r.id == id || (raw is String && r.name.toLowerCase() == raw.toLowerCase())) {
        id = r.id;
        break;
      }
    }
    return id.isEmpty ? null : id;
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  // ─── Options ─────────────────────────────────────────────────────────────

  bool _isSuperRole(RoleRecord r) => r.isSystem;

  String? _firstRoleWhere(bool Function(RoleRecord r) test) {
    for (final r in widget.data.roles) {
      if (r.isActive && !_isSuperRole(r) && test(r)) return r.id;
    }
    return null;
  }

  /// Fixed designations that have at least one active non-SuperAdmin role (`me`).
  List<String> get _designations {
    final active = {
      for (final r in widget.data.roles)
        if (r.isActive && !_isSuperRole(r) && r.designation.trim().isNotEmpty) r.designation.trim(),
    };
    final own = str(_user?.raw ?? const {}, const ['designation']).trim();
    if (own.isNotEmpty) active.add(own);
    final ordered = Designations.fixed.where(active.contains).toList();
    for (final d in active) {
      if (!ordered.contains(d) && d != superAdminDesignation) ordered.add(d);
    }
    return ordered;
  }

  /// Roles of the picked designation, plus the user's current role (`he`).
  List<RoleRecord> get _roles {
    final roles = widget.data.roles;
    if (_superRecord) return roles.where(_isSuperRole).toList();
    final target = _type == 'vendor' ? 'Vendor' : (_type == 'agent' ? 'Agent' : _designation);
    if (target == null || target.isEmpty) return const [];
    final current = _user?.roleId ?? '';
    return roles.where((r) {
      final isCurrent = current.isNotEmpty && r.id == current;
      final match = r.designation.trim().toLowerCase() == target.trim().toLowerCase();
      return !_isSuperRole(r) && (((r.isActive || isCurrent) && match) || isCurrent);
    }).toList();
  }

  RoleRecord? get _pickedRole {
    for (final r in widget.data.roles) {
      if (r.id == _roleId) return r;
    }
    return null;
  }

  /// The Subordinates field: SuperAdmins editing a custom, non-SuperAdmin user.
  bool get _showSubordinates {
    final role = _pickedRole;
    return UserRolePerms.of(context, listen: false).isSuperRole &&
        _type == 'custom' &&
        !_superRecord &&
        !(role != null && _isSuperRole(role));
  }

  Json? get _linkedRecord {
    if (_type == 'vendor' && _vendorId != null) return _find(widget.data.vendors, _vendorId!);
    if (_type == 'agent' && _agentId != null) return _find(widget.data.agents, _agentId!);
    return null;
  }

  static Json? _find(List<Json> list, String id) {
    for (final r in list) {
      if (idOf(r) == id) return r;
    }
    return null;
  }

  Map<String, String> get _currentDetails => {
    'fullName': _name.text,
    'email': _email.text,
    'phone': _phone.text,
    'location': _location ?? '',
  };

  /// A field is locked while it still holds the value fetched from the record.
  bool _locked(String field) {
    final rec = _linkedRecord;
    if (rec == null) return false;
    final fromRecord = linkedUserDetails(rec, _type)[field] ?? '';
    if (fromRecord.isEmpty) return false;
    return sameAsFetched(field, _currentDetails[field] ?? '', fromRecord);
  }

  /// Districts, with the user's saved location (and for vendor / agent
  /// logins the fetched one) added when missing.
  List<String> get _locationOptions {
    final list = [...tamilNaduDistricts];
    final extras = [
      _user?.location,
      if (_type != 'custom' && _linkedRecord != null) linkedUserDetails(_linkedRecord!, _type)['location'],
    ];
    for (final extra in extras) {
      if (extra != null && extra.isNotEmpty && !list.any((d) => d.toLowerCase() == extra.toLowerCase())) {
        list.insert(0, extra);
      }
    }
    if (_location != null && !list.contains(_location)) list.insert(0, _location!);
    return list;
  }

  // ─── Changes ─────────────────────────────────────────────────────────────

  void _clearFetched() {
    if (_locked('fullName')) _name.clear();
    if (_locked('email')) _email.clear();
    if (_locked('phone')) _phone.clear();
    if (_locked('location')) _location = null;
  }

  /// `ge`: switching the user type clears the details and presets the role.
  void _changeType(String type) {
    setState(() {
      _type = type;
      _vendorId = null;
      _agentId = null;
      _vendorMissing = false;
      _name.clear();
      _email.clear();
      _phone.clear();
      _location = null;
      if (type == 'vendor') {
        _designation = 'Vendor';
        _roleId = _firstRoleWhere((r) => r.designation == 'Vendor');
      } else if (type == 'agent') {
        _designation = 'Agent';
        _roleId = _firstRoleWhere((r) => r.designation.trim().toLowerCase() == 'agent');
      } else {
        _designation = null;
        _roleId = null;
      }
    });
  }

  /// `ve` / `ye`: picking a vendor or agent fills its details and role.
  void _selectLinked(String? id) {
    setState(() {
      _clearFetched();
      if (_type == 'vendor') {
        _vendorId = id;
        _vendorMissing = false;
      } else {
        _agentId = id;
      }
      final rec = _linkedRecord;
      if (rec == null) return;
      final d = linkedUserDetails(rec, _type);
      _name.text = d['fullName']!;
      _email.text = d['email']!;
      _phone.text = d['phone']!;
      _location = d['location']!.isEmpty ? null : d['location'];
      if (_type == 'vendor') {
        _designation = 'Vendor';
        _roleId = _firstRoleWhere((r) => r.designation == 'Vendor') ?? _roleId;
      } else {
        _designation = 'Agent';
        _roleId = _firstRoleWhere((r) => r.designation.trim().toLowerCase() == 'agent');
      }
    });
  }

  Future<void> _pickLinked() async {
    final isVendor = _type == 'vendor';
    final records = [...(isVendor ? widget.data.vendors : widget.data.agents)];
    final loc = (_location ?? '').toLowerCase().trim();
    bool inLocation(Json v) {
      if (loc.isEmpty) return false;
      final d = str(v, const ['district', 'city', 'location']).toLowerCase().trim();
      return d == loc || d.contains(loc) || loc.contains(d);
    }

    // Vendors in the picked district first (★), then by company name.
    if (isVendor) {
      records.sort((a, b) {
        final am = inLocation(a), bm = inLocation(b);
        if (am != bm) return am ? -1 : 1;
        return str(a, const ['companyName', 'vendorName']).compareTo(str(b, const ['companyName', 'vendorName']));
      });
    }
    String vendorLabel(Json r) {
      final name = str(r, const ['companyName', 'vendorName', 'contactPerson'], 'Vendor');
      final contact = str(r, const ['email', 'phone', 'mobileNumber1'], 'No contact');
      final category = str(r, const ['vendorCategory', 'vendorType']);
      final district = str(r, const ['district', 'city']);
      return '${inLocation(r) ? '★ ' : ''}$name${district.isEmpty ? '' : ' [$district]'} ($contact)'
          '${category.isEmpty ? '' : ' • $category'}';
    }

    final picked = await showSearchPicker(
      context,
      title: isVendor ? 'Select existing vendor' : 'Select agent (or leave blank)...',
      empty: isVendor ? 'No vendors registered' : 'No agents registered',
      options: [
        for (final r in records)
          PickerOption(id: idOf(r), title: isVendor ? vendorLabel(r) : str(r, const ['agentName'], 'Agent')),
      ],
      allowClear: (isVendor ? _vendorId : _agentId) != null,
    );
    if (picked == null) return;
    _selectLinked(picked.isEmpty ? null : picked);
  }

  Future<void> _pickSubordinates() async {
    final result = await showMultiPicker(
      context,
      title: 'Subordinates',
      hint:
          "Selected users' leads, customers, vendors, and RFQs will be visible to this user. Each user can only be "
          'assigned once.',
      options: [
        for (final u in otherAccessOptions(_user?.id ?? '', widget.data.users))
          PickerOption(id: u.id, title: _subordinateLabel(u)),
      ],
      selected: _otherAccess,
    );
    if (result != null) setState(() => _otherAccess = result);
  }

  /// `name (designation)`.
  static String _subordinateLabel(StaffUser u) {
    final name = str(u.raw, const ['fullName', 'name', 'email'], 'Staff');
    final designation = str(u.raw, const ['designation']);
    return designation.isEmpty ? name : '$name ($designation)';
  }

  // ─── Save ────────────────────────────────────────────────────────────────

  Future<void> _save() async {
    setState(() {
      _error = null;
      _vendorMissing = _type == 'vendor' && _vendorId == null;
    });
    final valid = _form.currentState!.validate();
    if (!valid || _vendorMissing) return;
    final designation = _superRecord
        ? superAdminDesignation
        : _type == 'vendor'
        ? 'Vendor'
        : _type == 'agent'
        ? 'Agent'
        : _designation;
    final role = _pickedRole;
    final body = <String, dynamic>{
      'userType': _type,
      'vendorId': _type == 'vendor' ? _vendorId : null,
      if (_type == 'vendor') 'assignedVendors': [?_vendorId] else if (!_isEdit) 'assignedVendors': <String>[],
      'agentId': _type == 'agent' ? _agentId : null,
      if (_type == 'agent') 'assignedAgents': [?_agentId] else if (!_isEdit) 'assignedAgents': <String>[],
      // The web resends the user's own products when editing; leaving them
      // out keeps them unchanged.
      if (!_isEdit) 'assignedProducts': <String>[],
      'fullName': _name.text.trim(),
      'email': _email.text.trim().toLowerCase(),
      'designation': designation,
      'role': _roleId,
      'phone': _phone.text.trim(),
      'location': (_location ?? '').trim(),
      if (UserRolePerms.of(context, listen: false).isSuperRole &&
          _type == 'custom' &&
          !_superRecord &&
          !(role != null && _isSuperRole(role)))
        'otherAccessUsers': _otherAccess.toList(),
      'isActive': _active,
    };
    final password = _password.text.trim();
    if (!_isEdit) {
      body['password'] = _password.text;
      body['confirmPassword'] = _confirm.text;
    } else if (password.isNotEmpty) {
      body['password'] = password;
      body['confirmPassword'] = _confirm.text.trim();
    }
    setState(() => _saving = true);
    try {
      if (_isEdit) {
        await widget.repo.updateUser(_user!.id, body);
      } else {
        await widget.repo.createUser(body);
      }
      if (!mounted) return;
      final typeLabel = _type == 'vendor' ? 'Vendor' : (_type == 'agent' ? 'Agent' : 'Custom');
      showSnack(
        context,
        _isEdit
            ? 'User "${_name.text}" updated successfully!'
            : 'New $typeLabel user "${_name.text}" created successfully!',
      );
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message.isEmpty ? 'Failed to save user.' : e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to save user.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ─── UI ──────────────────────────────────────────────────────────────────

  Widget _readOnlyId(String label, String value, String placeholder, {String? helper}) {
    final c = context.panel;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.badge_outlined, size: 20),
        helperText: helper == null || helper.isEmpty ? null : helper,
        helperMaxLines: 3,
        filled: true,
        fillColor: c.bgMuted,
      ),
      child: Text(
        value.isEmpty ? placeholder : value,
        style: AppFonts.panel(
          size: 14,
          weight: FontWeight.w600,
          color: value.isEmpty ? c.textSubtle : c.textPrimary,
        ),
      ),
    );
  }

  /// Tooltip of a locked field.
  String? _lockedHint(String field) => _locked(field)
      ? 'Fetched from the selected ${_type == 'agent' ? 'agent' : 'vendor'} — update it in '
            '${_type == 'agent' ? 'Agent' : 'Vendor'} Management'
      : null;

  Widget _text({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    String? helper,
    bool enabled = true,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboardType,
    List<TextInputFormatter>? formatters,
    int? maxLength,
    required String? Function(String value) validator,
  }) {
    final c = context.panel;
    return TextFormField(
      controller: controller,
      enabled: enabled,
      obscureText: obscure,
      keyboardType: keyboardType,
      inputFormatters: formatters,
      maxLength: maxLength,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        counterText: maxLength == null ? null : '',
        prefixIcon: Icon(icon, size: 20),
        suffixIcon: suffix,
        filled: !enabled,
        fillColor: enabled ? null : c.bgMuted,
      ),
      validator: (v) => validator(v ?? ''),
    );
  }

  Widget _select({
    required String label,
    required String? value,
    required List<String> items,
    required IconData icon,
    String Function(String id)? labelOf,
    String? hint,
    String? helper,
    ValueChanged<String?>? onChanged,
    bool clearable = false,
    String? Function(String? value)? validator,
  }) {
    final current = items.contains(value) ? value : null;
    return WebDropdownField<String>(
      key: ValueKey('$label-$current-${onChanged == null}-${items.length}'),
      initialValue: current,
      isExpanded: true,
      hint: hint == null ? null : Text(hint),
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        prefixIcon: Icon(icon, size: 20),
        suffixIcon: clearable && current != null && onChanged != null
            ? IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => onChanged(null),
              )
            : null,
      ),
      items: [
        for (final item in items)
          DropdownMenuItem<String>(
            value: item,
            child: Text(labelOf?.call(item) ?? item, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
      validator: validator,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final user = _user;
    final linked = _linkedRecord;
    final linkedName = linked == null ? null : linkedUserDetails(linked, _type)['fullName'];
    final designations = _designations;
    final roles = _roles;
    final subordinateNames = {
      for (final u in widget.data.users) u.id: _subordinateLabel(u),
      for (final o in user?.otherAccessUsers ?? const <Json>[]) idOf(o): str(o, const ['fullName', 'email']),
    };
    final passwordToggle = IconButton(
      tooltip: _hidden ? 'Show password' : 'Hide password',
      icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
      onPressed: () => setState(() => _hidden = !_hidden),
    );
    final isVendor = _type == 'vendor';
    final isAgent = _type == 'agent';
    final noDesignation = (_designation ?? '').isEmpty && !_superRecord && !isVendor && !isAgent;

    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(widget.title)), flexibleSpace: const AppBarSkyline()),
      bottomNavigationBar: SubmitBar(
        label: _isEdit
            ? 'Save Changes'
            : isVendor
            ? 'Create Vendor User'
            : isAgent
            ? 'Create Agent User'
            : 'Create User',
        icon: _isEdit ? Icons.save_outlined : Icons.person_add_alt_1_rounded,
        loading: _saving,
        onPressed: _save,
        secondary: OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            if (_error != null) ...[FormErrorBanner(_error!), const SizedBox(height: 12)],
            PanelCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final field in <Widget>[
                    if (_type == 'custom' || _superRecord)
                      _readOnlyId(
                        _superRecord ? 'Super Admin ID' : 'Emp ID',
                        _isEdit
                            ? user!.employeeId
                            : str(widget.data.nextIds, const ['employeeId', 'data.employeeId']),
                        'Auto-generated upon save',
                        helper: _isEdit
                            ? 'Employee ID cannot be changed'
                            : 'Generated automatically — the final ID is assigned when you save',
                      ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'User Type',
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
                        ),
                        const SizedBox(height: 6),
                        if (_superRecord)
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'custom',
                                label: Text('Super Admin'),
                                icon: Icon(Icons.workspace_premium_outlined),
                              ),
                            ],
                            selected: const {'custom'},
                            showSelectedIcon: false,
                            onSelectionChanged: null,
                          )
                        else
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'custom',
                                label: Text('Custom User'),
                                icon: Icon(Icons.person_outline_rounded),
                              ),
                              ButtonSegment(
                                value: 'vendor',
                                label: Text('Vendor'),
                                icon: Icon(Icons.storefront_outlined),
                              ),
                              ButtonSegment(
                                value: 'agent',
                                label: Text('Agent'),
                                icon: Icon(Icons.support_agent_rounded),
                              ),
                            ],
                            selected: {_type},
                            showSelectedIcon: false,
                            onSelectionChanged: _isEdit ? null : (s) => _changeType(s.first),
                          ),
                      ],
                    ),
                    if (isVendor)
                      _LinkPickerField(
                        label: 'Existing Vendor',
                        value: linkedName,
                        placeholder: 'Select existing vendor',
                        icon: Icons.storefront_outlined,
                        onTap: _pickLinked,
                        helper: linked != null
                            ? 'Details fetched from this vendor are locked'
                            : 'Vendor not listed? Create it in Vendor Management first.',
                        errorText: _vendorMissing ? 'Please select an existing vendor' : null,
                      ),
                    if (isAgent)
                      _LinkPickerField(
                        label: 'Existing Agent',
                        value: linkedName,
                        placeholder: 'Select agent (or leave blank)...',
                        icon: Icons.support_agent_rounded,
                        onTap: _pickLinked,
                        helper: linked != null ? 'Details fetched from this agent are locked' : null,
                      ),
                    if ((isVendor || isAgent) && !_superRecord) _linkedId(isVendor, linked),
                    _text(
                      controller: _name,
                      label: 'Full Name *',
                      icon: Icons.person_outline_rounded,
                      hint: isVendor ? 'e.g. Acme Supplies' : (isAgent ? 'e.g. John Agent' : 'e.g. John Doe'),
                      helper: _lockedHint('fullName'),
                      enabled: !_locked('fullName'),
                      formatters: _locked('fullName')
                          ? null
                          : [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z\s]'))],
                      validator: (v) {
                        if (v.trim().isEmpty) return 'Please enter the user full name';
                        if (v.length < 2) return 'Name must be at least 2 characters';
                        if (!_locked('fullName') && !RegExp(r'^[a-zA-Z\s]+$').hasMatch(v)) {
                          return 'Full name must contain text/letters only';
                        }
                        return null;
                      },
                    ),
                    _text(
                      controller: _phone,
                      label: 'Phone Number',
                      icon: RpcIcons.call,
                      hint: 'e.g. 9876543210',
                      helper: _lockedHint('phone'),
                      enabled: !_locked('phone'),
                      keyboardType: TextInputType.number,
                      maxLength: _locked('phone') ? null : 10,
                      formatters: _locked('phone') ? null : [FilteringTextInputFormatter.digitsOnly],
                      validator: (v) => v.isEmpty || _locked('phone') || RegExp(r'^\d{10}$').hasMatch(v)
                          ? null
                          : 'Phone number must be exactly 10 numeric digits',
                    ),
                    _text(
                      controller: _email,
                      label: 'Email Address *',
                      icon: RpcIcons.mail,
                      hint: 'e.g. user@example.com',
                      helper: _lockedHint('email') ?? 'Will be used as the portal login username',
                      enabled: !_locked('email'),
                      keyboardType: TextInputType.emailAddress,
                      validator: (v) {
                        if (v.trim().isEmpty) return 'Please enter an email address';
                        return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())
                            ? null
                            : 'Please enter a valid email address';
                      },
                    ),
                    _text(
                      controller: _password,
                      label: _isEdit ? 'Password (Leave blank to keep)' : 'Portal Password *',
                      icon: Icons.lock_outline_rounded,
                      hint: 'Enter password (min 6 chars)',
                      obscure: _hidden,
                      suffix: passwordToggle,
                      validator: (v) {
                        if (v.isEmpty) return _isEdit ? null : 'Password is required for login';
                        return v.length < 6 ? 'Password must be at least 6 characters' : null;
                      },
                    ),
                    _text(
                      controller: _confirm,
                      label: _isEdit ? 'Confirm New Password' : 'Confirm Password',
                      icon: Icons.lock_outline_rounded,
                      hint: 'Re-enter password',
                      obscure: _hidden,
                      validator: (v) {
                        final pw = _password.text;
                        if (pw.isEmpty && v.isEmpty) return _isEdit ? null : 'Please confirm the password';
                        if (pw.isEmpty) return 'Enter the new password first';
                        if (v.isEmpty) return 'Please confirm the password';
                        return pw == v ? null : 'Passwords do not match';
                      },
                    ),
                    _select(
                      label: 'Fixed Designation${_superRecord || isVendor || isAgent ? '' : ' *'}',
                      value: _designation,
                      items: _superRecord
                          ? const [superAdminDesignation]
                          : isVendor
                          ? const ['Vendor']
                          : isAgent
                          ? const ['Agent']
                          : designations,
                      icon: Icons.work_outline_rounded,
                      hint: 'Select fixed designation',
                      onChanged: _superRecord || isVendor || isAgent
                          ? null
                          : (v) => setState(() {
                              _designation = v;
                              _roleId = null;
                            }),
                      validator: (v) => !_superRecord && !isVendor && !isAgent && v == null
                          ? 'Please select a designation'
                          : null,
                    ),
                    _select(
                      label: 'Assigned Dynamic Role *',
                      value: _roleId,
                      items: [for (final r in roles) r.id],
                      labelOf: (id) {
                        final r = roles.firstWhere((r) => r.id == id);
                        return [
                          r.name,
                          if (_isSuperRole(r)) '(SuperAdmin)',
                          if (!r.isActive) '(Inactive)',
                        ].join(' ');
                      },
                      icon: Icons.admin_panel_settings_outlined,
                      hint: noDesignation ? 'Select a designation first' : 'Select dynamic role',
                      helper: 'Roles created under the selected designation in Role Creation',
                      onChanged: _superRecord || noDesignation ? null : (v) => setState(() => _roleId = v),
                      validator: (v) => v == null ? 'Please select a dynamic role' : null,
                    ),
                    _select(
                      label: 'Location / District',
                      value: _location,
                      items: _locationOptions,
                      icon: Icons.place_outlined,
                      hint: 'Select district',
                      helper: _lockedHint('location'),
                      clearable: true,
                      onChanged: _locked('location') ? null : (v) => setState(() => _location = v),
                    ),
                    if (_showSubordinates) ...[
                      _LinkPickerField(
                        label: 'Subordinates',
                        // The picked staff show as removable tags below, as in the web select.
                        value: null,
                        placeholder: 'Select staff users',
                        icon: Icons.group_add_outlined,
                        onTap: _pickSubordinates,
                      ),
                      if (_otherAccess.isNotEmpty)
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final id in _otherAccess)
                              InputChip(
                                label: Text(
                                  subordinateNames[id]?.isNotEmpty == true ? subordinateNames[id]! : 'Staff',
                                ),
                                onDeleted: () => setState(() => _otherAccess = {..._otherAccess}..remove(id)),
                              ),
                          ],
                        ),
                    ],
                    PanelSwitchTile(
                      label: 'Account Active Status',
                      subtitle: _active ? 'Active' : 'Suspended',
                      value: _active,
                      onChanged: _superRecord ? null : (v) => setState(() => _active = v),
                    ),
                  ]) ...[field, const SizedBox(height: 14)],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Vendor ID / Agent ID of the linked record (or the next agent ID).
  Widget _linkedId(bool isVendor, Json? linked) {
    final picked = isVendor ? _vendorId : _agentId;
    final newAgent = picked == null && !_isEdit && !isVendor;
    final value = picked != null
        ? (linked == null ? '' : str(linked, [isVendor ? 'vendorCode' : 'agentId']))
        : (newAgent ? str(widget.data.nextIds, const ['agentId', 'data.agentId']) : '');
    return _readOnlyId(
      isVendor ? 'Vendor ID' : 'Agent ID',
      value,
      isVendor ? (picked != null ? '—' : 'Select a vendor') : (picked != null ? '—' : 'Auto-generated upon save'),
      helper: picked != null ? 'Existing ${isVendor ? 'vendor' : 'agent'}' : (newAgent ? 'New agent — ID generated' : null),
    );
  }
}

/// Read-only field that opens a picker.
class _LinkPickerField extends StatelessWidget {
  const _LinkPickerField({
    required this.label,
    required this.value,
    required this.placeholder,
    required this.icon,
    required this.onTap,
    this.helper,
    this.errorText,
  });

  final String label;
  final String? value;
  final String placeholder;
  final IconData icon;
  final VoidCallback onTap;
  final String? helper;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          prefixIcon: Icon(icon, size: 20),
          suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
          errorText: errorText,
        ),
        child: Text(
          value ?? placeholder,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.panel(size: 14, color: value == null ? c.textSubtle : c.textPrimary),
        ),
      ),
    );
  }
}

// ─── Pickers ────────────────────────────────────────────────────────────────

class PickerOption {
  const PickerOption({required this.id, required this.title, this.subtitle = ''});
  final String id;
  final String title;
  final String subtitle;
}

/// Searchable single-choice sheet. Returns the chosen id, '' to clear, or
/// null when dismissed.
Future<String?> showSearchPicker(
  BuildContext context, {
  required String title,
  required List<PickerOption> options,
  bool allowClear = false,
  String empty = 'No data',
}) {
  return showPanelSheet<String>(
    context,
    title: title,
    builder: (ctx) => _PickerBody(options: options, allowClear: allowClear, empty: empty),
  );
}

class _PickerBody extends StatefulWidget {
  const _PickerBody({required this.options, required this.allowClear, required this.empty});
  final List<PickerOption> options;
  final bool allowClear;
  final String empty;

  @override
  State<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends State<_PickerBody> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final list = widget.options
        .where((o) => q.isEmpty || o.title.toLowerCase().contains(q) || o.subtitle.toLowerCase().contains(q))
        .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSearchField(onChanged: (v) => setState(() => _q = v), debounce: Duration.zero),
        if (widget.allowClear)
          TextButton.icon(
            onPressed: () => Navigator.pop(context, ''),
            icon: const Icon(Icons.clear_rounded, size: 18),
            label: const Text('Clear'),
          ),
        const SizedBox(height: 8),
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.5,
          child: list.isEmpty
              ? MessageView(icon: Icons.search_off_rounded, title: widget.options.isEmpty ? widget.empty : 'No data')
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: c.borderSubtle),
                  itemBuilder: (_, i) {
                    final o = list[i];
                    return ListTile(
                      dense: true,
                      title: Text(
                        o.title,
                        style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      subtitle: o.subtitle.isEmpty
                          ? null
                          : Text(o.subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                      onTap: () => Navigator.pop(context, o.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Searchable multi-select sheet. Returns the new selection or null.
Future<Set<String>?> showMultiPicker(
  BuildContext context, {
  required String title,
  required List<PickerOption> options,
  required Set<String> selected,
  String? hint,
}) {
  return showPanelSheet<Set<String>>(
    context,
    title: title,
    builder: (ctx) => _MultiPickerBody(options: options, initial: selected, hint: hint),
  );
}

class _MultiPickerBody extends StatefulWidget {
  const _MultiPickerBody({required this.options, required this.initial, this.hint});
  final List<PickerOption> options;
  final Set<String> initial;
  final String? hint;

  @override
  State<_MultiPickerBody> createState() => _MultiPickerBodyState();
}

class _MultiPickerBodyState extends State<_MultiPickerBody> {
  late final Set<String> _selected = {...widget.initial};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final list = widget.options
        .where((o) => q.isEmpty || o.title.toLowerCase().contains(q) || o.subtitle.toLowerCase().contains(q))
        .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.hint != null) ...[
          Text(widget.hint!, style: AppFonts.panel(size: 12, height: 1.4, color: c.textMuted)),
          const SizedBox(height: 10),
        ],
        PanelSearchField(onChanged: (v) => setState(() => _q = v), debounce: Duration.zero),
        const SizedBox(height: 6),
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.45,
          child: list.isEmpty
              ? const MessageView(icon: Icons.group_off_outlined, title: 'No data')
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final o = list[i];
                    return CheckboxListTile(
                      dense: true,
                      value: _selected.contains(o.id),
                      activeColor: c.action,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        o.title,
                        style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      subtitle: o.subtitle.isEmpty
                          ? null
                          : Text(o.subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                      onChanged: (on) =>
                          setState(() => on == true ? _selected.add(o.id) : _selected.remove(o.id)),
                    );
                  },
                ),
        ),
        const SizedBox(height: 10),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.action, minimumSize: const Size.fromHeight(46)),
          onPressed: () => Navigator.pop(context, _selected),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
