import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/map_location_picker.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';
import 'crm_web_fields.dart';
import 'lead_actions.dart';
import 'lead_form_logic.dart';
import '../../../widgets/web_dropdown.dart';

// Add / Edit Lead — live web AddLead.jsx (bundle component `dQ`;
// erp/crm-sales/leads/new, leads/:id/edit). Same fields, option lists, rules,
// messages and request body (POST /leads, PUT /leads/:id); the ported logic is
// in lead_form_logic.dart, the fields shared with Add Customer in
// crm_web_fields.dart.

enum _Lookup { idle, loading, found, error }

class LeadFormScreen extends StatefulWidget {
  const LeadFormScreen({super.key, this.leadId, this.initial});

  /// Null for "Add Lead".
  final String? leadId;
  final CrmLead? initial;

  bool get isEdit => leadId != null;

  @override
  State<LeadFormScreen> createState() => _LeadFormScreenState();
}

class _LeadFormScreenState extends State<LeadFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _leadIdCtrl = TextEditingController();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _locationUrl = TextEditingController();
  final _pincode = TextEditingController();
  final _address = TextEditingController();
  final _requirement = TextEditingController();

  /// The lead being edited (GET /leads/:id).
  Json? _lead;
  Object? _loadError;
  bool _loading = true;
  bool _saving = false;
  bool _submitted = false;
  bool _nextIdLoading = false;

  DateTime _leadDate = DateTime.now();
  DateTime? _dob;
  String _source = 'website';

  /// The hidden `agent` / `agentName` values the web keeps beside the source.
  String? _agent;
  String _agentName = '';
  String _leadType = 'New';
  String _convertToCustomer = 'no';
  String _priority = 'Medium';

  /// Assigned Staff value: a user id (or a name for legacy assignees).
  String? _assignedTo;
  String? _vendor;
  String? _district;
  String _state = leadFormFixedState;
  String _country = leadFormFixedCountry;
  DateTime? _followUp;
  final List<Json> _images = [];
  int _uploading = 0;

  /// Live Marketing: Construction Stage and the uploaded Site Photo url.
  String? _constructionStage;
  String _sitePhoto = '';
  bool _sitePhotoUploading = false;

  /// Company Name (the company's name).
  String? _companyName;
  String? _customerCategory;
  String? _customerType;
  String? _productCategoryType;
  String? _productCategory;
  String? _productSubCategory;
  List<String> _products = [];
  String _stage = 'Untouched';
  final List<CrmContactRow> _contacts = [];

  LeadFormEnums _enums = const LeadFormEnums();
  List<Json> _staffUsers = const [];
  List<Json> _agents = const [];
  List<String> _vendors = const [];
  List<AssignmentRule> _rules = const [];

  /// GET /companies (named ones) and GET /products, loaded beside the form.
  List<Json> _companies = const [];
  bool _companiesLoading = true;
  List<Json> _productDocs = const [];

  String? _phoneError;
  bool _checkingPhone = false;
  Timer? _phoneTimer;
  Timer? _urlTimer;
  String _lastResolvedUrl = '';
  String _lastAutofillUrl = '';
  bool _autofilling = false;
  // What the last link / map pin filled: a new one may replace these, never
  // what was typed or picked by hand.
  String _autoAddress = '';
  String? _autoDistrict;
  _Lookup _lookup = _Lookup.idle;
  String _lookupMessage = '';

  CrmCoreRepository get _repo => CrmCoreRepository.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _phoneTimer?.cancel();
    _urlTimer?.cancel();
    for (final c in [
      _leadIdCtrl,
      _name,
      _mobile,
      _companyCtrl,
      _email,
      _password,
      _confirmPassword,
      _locationUrl,
      _pincode,
      _address,
      _requirement,
    ]) {
      c.dispose();
    }
    for (final r in _contacts) {
      r.dispose();
    }
    super.dispose();
  }

  LeadPerms get _perms => LeadPerms.of(context, listen: false);
  Json get _user => _perms.scope.user.raw;
  bool get _isSuperAdmin => _perms.p.isSuperAdmin;
  String get _userId => _perms.scope.id;

  /// `E` on the web: an active Sales & Purchase user always owns the leads
  /// they save (except referral / agent leads).
  bool get _isSalesStaff => leadFormIsSalesStaff(_user);

  /// `O` on the web: agent logins (never a super admin).
  bool get _isAgentLogin => !_isSuperAdmin && _perms.scope.isAgentLogin;

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final repo = _repo;
    // Option lists load beside the form (the web selects show a spinner).
    unawaited(
      repo
          .leadEnums()
          .then((res) {
            if (mounted) setState(() => _enums = LeadFormEnums.fromJson(res));
          })
          .catchError((_) {}),
    );
    unawaited(
      repo
          .companyOptions()
          .then((list) {
            if (mounted) setState(() => _companies = crmNamedCompanies(list));
          })
          .catchError((_) {})
          .whenComplete(() {
            if (mounted) setState(() => _companiesLoading = false);
          }),
    );
    unawaited(
      repo
          .productDocuments()
          .then((list) {
            if (mounted) setState(() => _productDocs = list);
          })
          .catchError((_) {}),
    );
    if (!widget.isEdit) {
      setState(() => _nextIdLoading = true);
      unawaited(
        repo
            .nextLeadId()
            .then((id) {
              if (mounted && id.isNotEmpty) _leadIdCtrl.text = id;
            })
            .catchError((_) {})
            .whenComplete(() {
              if (mounted) setState(() => _nextIdLoading = false);
            }),
      );
    }
    try {
      Json? lead;
      if (widget.isEdit) lead = (await repo.lead(widget.leadId!)).raw;
      // Assigned Staff options come from GET /users, as on the web.
      final results = await Future.wait<Object>([
        repo.users().catchError((_) => <Json>[]),
        repo.agents().catchError((_) => <CrmAgent>[]),
        repo.vendors().catchError((_) => <Json>[]),
        if (!widget.isEdit) repo.assignmentRules().catchError((_) => <AssignmentRule>[]),
      ]);
      if (!mounted) return;
      final vendors = (results[2] as List<Json>)
          .where((v) {
            final s = str(v, const ['status']);
            return s != 'blocked' && s != 'inactive';
          })
          .map((v) => str(v, const ['companyName', 'name'], 'Vendor'))
          .toSet()
          .toList();
      setState(() {
        _staffUsers = results[0] as List<Json>;
        _agents = (results[1] as List<CrmAgent>).map((a) => a.raw).toList();
        _vendors = vendors;
        if (!widget.isEdit) _rules = results[3] as List<AssignmentRule>;
        _lead = lead;
        if (lead != null) {
          _prefill(lead);
        } else {
          _defaultAgentSource();
        }
        _syncAssignee();
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Agent logins start on their first registered agent.
  void _defaultAgentSource() {
    if (!_isAgentLogin) return;
    final opts = leadFormSourceOptions(
      sources: const [],
      agents: _agents,
      isAgentLogin: true,
      agentIds: _perms.scope.agentIds,
    );
    if (opts.isEmpty || _source.startsWith('agent:')) return;
    final first = opts.first;
    _source = first.value;
    _agent = first.agentId;
    _agentName = first.agentName;
  }

  void _prefill(Json lead) {
    final f = leadFormPrefill(
      lead,
      agentOptions: leadFormAgentOptions(_agents),
      isSalesStaff: _isSalesStaff,
      userId: _userId,
    );
    _leadIdCtrl.text = f.leadId;
    _name.text = f.customerName;
    _dob = f.dob;
    _mobile.text = f.mobile;
    _companyName = f.leadProfession.isEmpty ? null : f.leadProfession;
    _companyCtrl.text = f.leadProfession;
    _email.text = f.email;
    _password.text = '';
    _confirmPassword.text = '';
    _locationUrl.text = f.locationUrl;
    _address.text = f.address;
    _district = f.district;
    _pincode.text = f.pincode;
    _state = f.state;
    _country = f.country;
    _leadDate = f.leadDate;
    _source = f.source;
    _leadType = f.leadType;
    _convertToCustomer = f.convertToCustomer;
    _agent = f.agent;
    _agentName = f.agentName;
    _assignedTo = f.assignedTo;
    _vendor = f.assignedVendor;
    _priority = f.priority;
    _stage = f.status;
    _requirement.text = f.requirement;
    _images
      ..clear()
      ..addAll(f.images);
    _constructionStage = f.constructionStage;
    _sitePhoto = f.sitePhoto;
    _customerCategory = f.customerCategory;
    _customerType = f.customerType;
    _productCategoryType = f.productCategoryType;
    _productCategory = f.productCategory;
    _productSubCategory = f.productSubCategory;
    _products = [...f.products];
    for (final r in _contacts) {
      r.dispose();
    }
    _contacts
      ..clear()
      ..addAll(crmContactRowsFrom(f.additionalContacts));
    // The pincode lookup runs on load only when the saved link has no valid
    // pincode yet.
    final url = f.locationUrl.trim();
    if (url.isNotEmpty && !_restriction.isRestricted) {
      if (RegExp(r'^\d{6}$').hasMatch(f.pincode)) {
        _lastResolvedUrl = url;
      } else {
        _urlTimer = Timer(const Duration(milliseconds: 600), () => _resolveUrl(url));
      }
    }
  }

  // ─── Derived state ─────────────────────────────────────────────────────────

  LeadLocationRestriction get _restriction =>
      widget.isEdit ? leadLocationRestriction(_lead) : const LeadLocationRestriction();

  LeadRuleAssignee? get _rule => leadFormRuleAssignee(
    rules: _rules,
    source: _source,
    district: _district,
    leadType: _leadType,
    isEdit: widget.isEdit,
  );

  /// The lead was saved as a referral / agent lead (`t` in the web's `De`).
  bool get _leadIsAgentOrReferral {
    final l = _lead;
    if (l == null) return false;
    return leadFormIsAgentOrReferralSource(str(l, const ['source'])) ||
        idOf(l['agent']).isNotEmpty ||
        str(l, const ['agentName']).isNotEmpty;
  }

  List<LeadStaffChoice> get _staffChoices => leadFormStaffChoices(
    users: _staffUsers,
    user: _user,
    isSuperAdmin: _isSuperAdmin,
    leadIsAgentOrReferral: _leadIsAgentOrReferral,
    currentAssignedTo: _lead == null ? '' : str(_lead!, const ['assignedTo']),
    currentAssignedToUserId: _lead == null ? '' : idOf(_lead!['assignedToUser']),
    rule: _rule,
  );

  List<LeadSourceOption> get _sourceOptions => leadFormSourceOptions(
    sources: _enums.sources,
    agents: _agents,
    isAgentLogin: _isAgentLogin,
    agentIds: _perms.scope.agentIds,
  );

  /// The web's rule effect: whenever source, district or lead type change, a
  /// matching assignment rule writes its user into Assigned Staff.
  void _applyRule() {
    final rule = _rule;
    if (rule != null && rule.userId.isNotEmpty) _assignedTo = rule.userId;
  }

  /// Rule and self-assignment effects (the latter runs on source changes):
  /// Sales & Purchase staff own their non-referral / non-agent leads.
  void _syncAssignee() {
    _applyRule();
    if (_isSalesStaff && _userId.isNotEmpty && !leadFormIsAgentOrReferralSource(_source)) _assignedTo = _userId;
  }

  void _setSource(LeadSourceOption opt) {
    final t = opt.value.toLowerCase().trim();
    if (t == 'referel' || t == 'referral') _assignedTo = null;
    if (opt.isAgent) {
      _agent = opt.agentId;
      _agentName = opt.agentName;
    } else {
      _agent = null;
      _agentName = '';
    }
    _source = opt.value;
    _syncAssignee();
  }

  String _sourceText(List<LeadSourceOption> opts) {
    for (final o in opts) {
      if (o.value == _source) return o.label.isNotEmpty ? o.label : o.agentName;
    }
    if (_source.startsWith('agent:') && _agentName.isNotEmpty) return _agentName;
    return _source;
  }

  /// [items] with [value] matched case-insensitively (the API lower-cases
  /// stored lead types), or [value] added when it is not an option.
  static String _matchItem(List<String> items, String value) {
    for (final i in items) {
      if (i.toLowerCase() == value.toLowerCase()) return i;
    }
    return value;
  }

  static List<String> _itemsWith(List<String> items, String value) =>
      items.contains(value) ? items : [value, ...items];

  // ─── Location URL → pincode (GET /vendors/resolve-location-url) ───────────

  void _onLocationUrlChanged(String value) {
    _urlTimer?.cancel();
    final url = value.trim();
    if (url.isEmpty) {
      _lastResolvedUrl = '';
      setState(() {
        _lookup = _Lookup.idle;
        _lookupMessage = '';
      });
      return;
    }
    _urlTimer = Timer(const Duration(milliseconds: 600), () {
      if (leadFormIsMapsLink(value) && value != _lastAutofillUrl) _autofill(value);
      if (url != _lastResolvedUrl) _resolveUrl(url);
    });
  }

  /// The web's Google Maps autofill: address and district from the link.
  Future<void> _autofill(String url) async {
    _lastAutofillUrl = url;
    setState(() => _autofilling = true);
    showSnack(context, 'Extracting address details from Google Location URL...');
    try {
      final res = await leadFormMapsAutofill(url);
      if (!mounted || _locationUrl.text != url) return;
      setState(() {
        if (res.address.isNotEmpty) _address.text = _autoAddress = res.address;
        if (res.district != null) {
          _district = _autoDistrict = res.district;
          _applyRule();
        }
      });
      showSnack(context, 'Address and district details auto-filled from Google Location!');
    } catch (_) {
      // The web only logs a warning.
    } finally {
      if (mounted) setState(() => _autofilling = false);
    }
  }

  Future<void> _resolveUrl(String url) async {
    _lastResolvedUrl = url;
    setState(() {
      _lookup = _Lookup.loading;
      _lookupMessage = 'Fetching pincode from the location…';
    });
    try {
      final res = await _repo.resolveLocationUrl(url);
      if (!mounted || _locationUrl.text.trim() != url) return;
      final fill = await linkFillFrom(res);
      if (!mounted || _locationUrl.text.trim() != url) return;
      setState(() {
        if (fill.pincode.isNotEmpty) _pincode.text = fill.pincode;
        final d = fill.district;
        if (d != null && ((_district ?? '').isEmpty || _district == _autoDistrict)) {
          _district = _autoDistrict = d;
          _applyRule();
        }
        if (fill.address.isNotEmpty && (_address.text.trim().isEmpty || _address.text == _autoAddress)) {
          _address.text = _autoAddress = fill.address;
        }
        _lookup = fill.pincode.isNotEmpty ? _Lookup.found : _Lookup.error;
        _lookupMessage = fill.message;
      });
    } catch (e) {
      if (!mounted) return;
      _lastResolvedUrl = '';
      setState(() {
        _lookup = _Lookup.error;
        _lookupMessage = e is ApiException && e.message.isNotEmpty
            ? e.message
            : 'Could not get the pincode from this link. Enter it manually.';
      });
    }
  }

  /// Map pin → its Google Maps link in Location URL, plus the pin's address,
  /// pincode and district (what a pasted link fills); then the pincode lookup.
  Future<void> _pickOnMap() async {
    final picked = await pickLocationOnMap(context, initialUrl: _locationUrl.text, resolve: _repo.resolveLocationUrl);
    if (picked == null || !mounted) return;
    final url = picked.mapsUrl;
    _urlTimer?.cancel();
    // The pin's address is already read; the link needs no second autofill.
    _lastAutofillUrl = url;
    setState(() {
      _locationUrl.text = url;
      if (picked.address.isNotEmpty) _address.text = _autoAddress = picked.address;
      if (picked.pincode.isNotEmpty) _pincode.text = picked.pincode;
      if (picked.district != null) {
        _district = _autoDistrict = picked.district;
        _applyRule();
      }
    });
    _resolveUrl(url);
  }

  // ─── Mobile duplicate check (GET /leads/check-phone) ──────────────────────

  bool get _mobileUnchanged {
    if (!widget.isEdit || _lead == null) return false;
    final digits = str(_lead!, const ['mobile']).replaceAll(RegExp(r'\D'), '');
    final last10 = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
    return last10 == _mobile.text.trim();
  }

  void _onMobileChanged(String v) {
    _phoneTimer?.cancel();
    if (_phoneError != null) setState(() => _phoneError = null);
    if (leadFormMobileError(v) == null && !_mobileUnchanged) {
      _phoneTimer = Timer(const Duration(milliseconds: 500), () => _checkPhone(v));
    }
  }

  /// Returns false when the server blocks the number.
  Future<bool> _checkPhone(String phone) async {
    setState(() => _checkingPhone = true);
    try {
      final res = await _repo.checkPhone(phone, excludeId: _lead == null ? null : str(_lead!, const ['_id', 'id']));
      if (!mounted) return true;
      if (res['blocked'] == true && _mobile.text.trim() == phone) {
        setState(() => _phoneError = str(res, const ['message'], 'This mobile number is already used'));
        return false;
      }
    } catch (_) {
      // The web ignores a failed check; the server checks again on save.
    } finally {
      if (mounted) setState(() => _checkingPhone = false);
    }
    return true;
  }

  // ─── Images (POST /leads/upload-image) ────────────────────────────────────

  Future<void> _addImages(List<PickedUpload> files) async {
    for (final f in files) {
      setState(() => _uploading++);
      try {
        final url = await _repo.uploadLeadImage(f);
        if (!mounted) return;
        setState(() => _images.add({'url': url, 'name': f.name}));
        showSnack(context, '${f.name} uploaded successfully!');
      } catch (e) {
        if (mounted) {
          showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to upload ${f.name}');
        }
      } finally {
        if (mounted) setState(() => _uploading--);
      }
    }
  }

  /// Live Marketing Site Photo (one image, same upload endpoint); a failed
  /// upload clears the photo.
  Future<void> _uploadSitePhoto(PickedUpload f) async {
    setState(() {
      _sitePhotoUploading = true;
      _sitePhoto = '';
    });
    try {
      final url = await _repo.uploadLeadImage(f);
      if (!mounted) return;
      setState(() => _sitePhoto = url);
      showSnack(context, '${f.name} uploaded successfully!');
    } catch (e) {
      if (!mounted) return;
      setState(() => _sitePhoto = '');
      showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to upload ${f.name}');
    } finally {
      if (mounted) setState(() => _sitePhotoUploading = false);
    }
  }

  // ─── Submit ───────────────────────────────────────────────────────────────

  Future<void> _submit() async {
    setState(() => _submitted = true);
    final valid = _formKey.currentState!.validate();
    if (!valid ||
        _followUpError != null ||
        _districtError != null ||
        _companyError != null ||
        _staffError != null ||
        _phoneError != null) {
      showSnack(context, 'Please fix the highlighted fields before saving.');
      return;
    }
    if (_uploading > 0 || _sitePhotoUploading) {
      showSnack(context, 'Please wait until the image upload finishes.');
      return;
    }
    setState(() => _saving = true);
    final edit = widget.isEdit;
    try {
      final phone = _mobile.text.trim();
      if (!_mobileUnchanged && !await _checkPhone(phone)) {
        if (mounted) showSnack(context, 'Please fix the highlighted fields before saving.');
        return;
      }
      final body = _buildBody();
      final repo = _repo;
      final name = _name.text;
      if (edit) {
        final id = _lead == null ? widget.leadId! : str(_lead!, const ['_id', 'id'], widget.leadId!);
        await repo.updateLead(id, body);
        if (!mounted) return;
        showSnack(context, 'Lead "$name" updated successfully!');
      } else {
        await repo.createLead(body);
        if (!mounted) return;
        showSnack(
          context,
          'Lead "$name" created. Follow-up Call task added for '
          '${DateFormat('dd MMM yyyy, hh:mm a').format(_followUp!)}.',
        );
      }
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException && e.message.isNotEmpty
          ? e.message
          : 'Failed to ${edit ? 'update' : 'create'} lead.';
      final lower = msg.toLowerCase();
      if (lower.contains('phone') || lower.contains('already exists')) setState(() => _phoneError = msg);
      showSnack(context, msg);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Json _buildBody() {
    final rule = _rule;
    return buildLeadFormBody(
      v: LeadFormValues(
        customerName: _name.text,
        dob: _dob,
        mobile: _mobile.text,
        leadProfession: _customerCategory == 'Company' ? (_companyName ?? '') : _companyCtrl.text,
        email: _email.text,
        password: _password.text,
        leadDate: _leadDate,
        source: _source,
        leadType: _matchItem(_enums.leadTypes, _leadType),
        convertToCustomer: _convertToCustomer,
        assignedTo: _assignedTo,
        agent: _agent,
        agentName: _agentName,
        assignedVendor: _vendor,
        priority: _matchItem(_enums.priorities, _priority),
        status: _matchItem(_enums.statuses, _stage),
        locationUrl: _locationUrl.text,
        district: _district,
        address: _address.text,
        pincode: _pincode.text,
        state: _state,
        country: _country,
        requirement: _requirement.text,
        images: _images,
        followUp: _followUp,
        constructionStage: _constructionStage,
        sitePhoto: _sitePhoto,
        customerCategory: _customerCategory,
        customerType: _customerType,
        productCategoryType: _productCategoryType,
        productCategory: _productCategory,
        productSubCategory: _productSubCategory,
        products: _products,
        additionalContacts: _contacts,
      ),
      lead: _lead,
      isEdit: widget.isEdit,
      isSalesStaff: _isSalesStaff,
      userId: _userId,
      userName: _perms.scope.name,
      isAgentLogin: _isAgentLogin,
      staffChoices: _staffChoices,
      agentOptions: leadFormAgentOptions(_agents),
      ruleApplied: rule != null,
      restriction: _restriction,
    );
  }

  String? get _followUpError {
    if (widget.isEdit) return null;
    if (_followUp == null && !_submitted) return null;
    return leadFormFollowUpError(_followUp);
  }

  String? get _districtError => _submitted && (_district ?? '').isEmpty ? 'District is required' : null;

  /// Company Name is required only for the Company category.
  String? get _companyError => _submitted && _customerCategory == 'Company' && (_companyName ?? '').isEmpty
      ? 'Please select a company name'
      : null;

  String? get _staffError {
    if (!_submitted || (_assignedTo ?? '').isNotEmpty) return null;
    if (_isSalesStaff && !leadFormIsAgentOrReferralSource(_source)) return null;
    return 'Please select assigned staff';
  }

  /// The Company Name option of the saved name (its "Name (companyId)" label
  /// shows; an unknown name shows as typed).
  Json? get _company =>
      _companyName == null ? null : _companies.where((c) => str(c, const ['name']) == _companyName).firstOrNull;

  // ─── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final edit = widget.isEdit;
    final perms = LeadPerms.of(context);
    final allowed = perms.p.isSuperAdmin || (edit ? perms.canUpdate : perms.canCreate);
    final leadId = _lead == null ? '' : str(_lead!, const ['leadId']);
    final title = edit ? 'Edit Lead${leadId.isNotEmpty ? ' ($leadId)' : ''}' : 'Add Lead';
    if (!allowed) {
      return Scaffold(
        appBar: AppBar(title: LiveTitle(Text(edit ? 'Edit Lead' : 'Add Lead')), flexibleSpace: const AppBarSkyline()),
        body: MessageView(
          icon: Icons.lock_outline_rounded,
          title: 'Access restricted',
          message: edit ? 'You do not have permission to edit leads.' : 'You do not have permission to create leads.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
      bottomNavigationBar: _loading || _loadError != null
          ? null
          : SubmitBar(
              label: edit ? 'Update Lead' : 'Save Lead',
              icon: Icons.save_outlined,
              loading: _saving,
              onPressed: _saving || _uploading > 0 ? null : _submit,
              secondary: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Cancel'),
              ),
            ),
      body: _loading
          ? const LoadingView()
          : _loadError != null
          ? MessageView.error(_loadError!, onRetry: _init)
          : _form(),
    );
  }

  Widget _form() {
    final c = context.panel;
    final rule = _rule;
    final restriction = _restriction;
    final restricted = restriction.isRestricted;
    final company = _company;
    final productCategories = crmProductCategoriesOfType(_productDocs, _productCategoryType);
    final productSubCategories = crmProductSubCategoriesOf(_productDocs, _productCategoryType, _productCategory);
    final productNames = crmProductNamesOfType(
      _productDocs,
      _productCategoryType,
      category: _productCategory,
      subCategory: _productSubCategory,
    );
    final staff = _staffChoices;
    final assignee = leadFormFindStaff(staff, _assignedTo);
    final sources = _sourceOptions;
    final leadTypes = _itemsWith(_enums.leadTypes, _matchItem(_enums.leadTypes, _leadType));
    final priorities = _itemsWith(_enums.priorities, _matchItem(_enums.priorities, _priority));
    final statuses = _itemsWith(_enums.statuses, _matchItem(_enums.statuses, _stage));
    final day = DateFormat('dd-MM-yyyy');
    final lockedDistrict = restriction.original['district'] ?? '';
    // A Column (not a lazy ListView) so every field is built and validated on
    // save, like the web form.
    return Form(
      key: _formKey,
      autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Group(
              children: [
                PanelTextField(
                  controller: _leadIdCtrl,
                  label: 'Lead ID',
                  hint: _nextIdLoading ? 'Generating Lead ID...' : 'Auto-generated upon save',
                  icon: Icons.tag_rounded,
                  readOnly: true,
                  enabled: false,
                ),
                _DateInput(
                  label: 'Lead Created Date',
                  value: _leadDate,
                  format: day,
                  required: true,
                  clearable: false,
                  onChanged: (d) => setState(() => _leadDate = d ?? _leadDate),
                ),
                PanelDropdown<String>(
                  label: 'Customer Category',
                  value: _customerCategory,
                  items: crmCustomerCategories,
                  required: true,
                  requiredMessage: 'Please select customer category',
                  hint: 'Select customer category',
                  icon: Icons.groups_outlined,
                  onChanged: (v) => setState(() {
                    _customerCategory = v;
                    // Clear company & incompatible type when category changes (AddLead.jsx).
                    _companyName = null;
                    _companyCtrl.clear();
                    if (_customerType != null && !crmCustomerTypesFor(v).contains(_customerType)) {
                      _customerType = null;
                    }
                  }),
                ),
                TextFormField(
                  controller: _name,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Customer Name *',
                    hintText: 'Enter customer name',
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter customer name' : null,
                ),
                PanelDropdown<String>(
                  key: ValueKey('ctype-$_customerCategory-$_customerType'),
                  label: 'Customer Type',
                  value: _customerType,
                  items: crmCustomerTypesFor(_customerCategory),
                  required: true,
                  requiredMessage: 'Please select customer type',
                  hint: _customerCategory == null ? 'Select category first' : 'Select customer type',
                  icon: Icons.badge_outlined,
                  onChanged: (v) => setState(() => _customerType = v),
                ),
                if (_customerCategory == 'Company') ...[
                  PickerField(
                    label: 'Company Name',
                    text: company == null ? (_companyName ?? '') : crmCompanyLabel(company),
                    icon: Icons.business_outlined,
                    required: true,
                    errorText: _companyError,
                    onTap: () async {
                      if (_companiesLoading) {
                        showSnack(context, 'Loading companies...');
                        return;
                      }
                      if (_companies.isEmpty) {
                        showSnack(context, 'No companies found');
                        return;
                      }
                      final v = await pickOne<Json>(
                        context,
                        title: 'Select company',
                        options: _companies,
                        selected: company,
                        labelOf: crmCompanyLabel,
                      );
                      if (v != null) setState(() => _companyName = str(v, const ['name']));
                    },
                  ),
                  if ((_companyName ?? '').isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _companyName = null),
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: const Text('Clear'),
                      ),
                    ),
                ] else
                  TextFormField(
                    controller: _companyCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Company Name',
                      hintText: 'Enter company name',
                      prefixIcon: Icon(Icons.business_outlined, size: 20),
                    ),
                  ),
                _DateInput(
                  label: 'Customer Date of Birth',
                  value: _dob,
                  format: day,
                  hint: 'Select date of birth',
                  icon: Icons.cake_outlined,
                  lastDate: DateTime.now(),
                  firstDate: DateTime(1900),
                  onChanged: (d) => setState(() => _dob = d),
                ),
                TextFormField(
                  controller: _mobile,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  onChanged: _onMobileChanged,
                  decoration: InputDecoration(
                    labelText: 'Mobile Number *',
                    hintText: 'Enter 10-digit mobile number',
                    prefixIcon: const Icon(RpcIcons.call, size: 20),
                    errorText: _phoneError,
                    errorMaxLines: 3,
                    suffixIcon: _checkingPhone ? const _Spinner() : null,
                  ),
                  validator: (v) => leadFormMobileError((v ?? '').trim()),
                ),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Lead Email',
                    hintText: 'Enter email address',
                    prefixIcon: Icon(RpcIcons.mail, size: 20),
                    errorMaxLines: 2,
                  ),
                  validator: (v) => leadFormEmailError(v ?? '', _password.text),
                ),
                PanelTextField(
                  controller: _password,
                  label: widget.isEdit ? 'Lead Password (Optional)' : 'Lead Password',
                  hint: widget.isEdit ? 'Leave blank to retain password' : 'Enter portal password',
                  icon: Icons.lock_outline_rounded,
                  obscureText: true,
                  validator: (v) => v.length < 6 ? 'Password must be at least 6 characters' : null,
                ),
                TextFormField(
                  controller: _confirmPassword,
                  obscureText: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Lead Confirm Password',
                    hintText: 'Confirm portal password',
                    prefixIcon: Icon(Icons.lock_outline_rounded, size: 20),
                  ),
                  validator: (v) => leadFormConfirmPasswordError(_password.text, v ?? ''),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _Group(
              children: [
                PickerField(
                  label: 'Lead Source',
                  text: _sourceText(sources),
                  icon: Icons.hub_outlined,
                  required: true,
                  onTap: () async {
                    final v = await pickOne<LeadSourceOption>(
                      context,
                      title: 'Select lead source or agent',
                      options: sources,
                      selected: sources.where((o) => o.value == _source).firstOrNull,
                      labelOf: (o) => o.label.isNotEmpty ? o.label : o.agentName,
                      subtitleOf: (o) => o.isAgent ? '${o.agentName} · ${o.group}' : o.group,
                    );
                    if (v != null) setState(() => _setSource(v));
                  },
                ),
                PanelDropdown<String>(
                  key: ValueKey('type-${leadTypes.join()}'),
                  label: 'Lead Type',
                  value: _matchItem(_enums.leadTypes, _leadType),
                  items: leadTypes,
                  required: true,
                  requiredMessage: 'Select lead type',
                  icon: Icons.category_outlined,
                  itemLabel: leadFormTypeLabel,
                  onChanged: (v) => setState(() {
                    _leadType = v ?? _leadType;
                    _applyRule();
                  }),
                ),
                if (_isAgentLogin)
                  PanelDropdown<String>(
                    label: 'Convert into Customer',
                    value: _convertToCustomer,
                    items: const ['yes', 'no'],
                    itemLabel: (v) => v == 'yes' ? 'Yes' : 'No',
                    onChanged: (v) => setState(() => _convertToCustomer = v ?? 'no'),
                  ),
                if (crmIsLiveMarketing(_source))
                  CrmLiveMarketingFields(
                    stage: _constructionStage,
                    onStage: (v) => setState(() => _constructionStage = v),
                    photoUrl: _sitePhoto,
                    onPhoto: _uploadSitePhoto,
                    onRemovePhoto: () => setState(() => _sitePhoto = ''),
                    uploading: _sitePhotoUploading,
                    enabled: !_saving,
                  ),
                WebDropdownField<String>(
                  key: ValueKey('priority-${priorities.join()}'),
                  initialValue: _matchItem(_enums.priorities, _priority),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Lead Priority *',
                    prefixIcon: Icon(Icons.flag_outlined, size: 20),
                  ),
                  items: [
                    for (final p in priorities)
                      DropdownMenuItem(
                        value: p,
                        child: Row(
                          children: [
                            Icon(Icons.flag_rounded, size: 16, color: _priorityColor(p)),
                            const SizedBox(width: 8),
                            Text(p),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _priority = v ?? _priority),
                  validator: (v) => v == null ? 'Select lead priority' : null,
                ),
                if (!crmIsLiveMarketing(_source)) ...[
                  PanelDropdown<String>(
                    label: 'Product Category Type',
                    value: _productCategoryType,
                    items: crmProductCategoryTypes,
                    itemLabel: crmProductCategoryTypeLabel,
                    hint: 'Select primary / secondary',
                    icon: Icons.category_outlined,
                    onChanged: (v) {
                      if (v == _productCategoryType) return;
                      setState(() {
                        _productCategoryType = v;
                        _productCategory = null;
                        _productSubCategory = null;
                        _products = [];
                      });
                    },
                  ),
                  if (_productCategoryType != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() {
                          _productCategoryType = null;
                          _productCategory = null;
                          _productSubCategory = null;
                          _products = [];
                        }),
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: const Text('Clear'),
                      ),
                    ),
                  PickerField(
                    label: 'Product Category',
                    text: _productCategory ?? '',
                    icon: Icons.folder_outlined,
                    enabled: _productCategoryType != null,
                    helper: _productCategoryType == null ? 'Select product category type first' : null,
                    onTap: () async {
                      if (productCategories.isEmpty) {
                        showSnack(context, 'No categories found');
                        return;
                      }
                      final v = await pickOne<String>(
                        context,
                        title: 'Select product category',
                        options: productCategories,
                        selected: _productCategory,
                        labelOf: (s) => s,
                      );
                      if (v != null && v != _productCategory) {
                        setState(() {
                          _productCategory = v;
                          _productSubCategory = null;
                          _products = [];
                        });
                      }
                    },
                  ),
                  PickerField(
                    label: 'Product Subcategory',
                    text: _productSubCategory ?? '',
                    icon: Icons.subdirectory_arrow_right_rounded,
                    enabled: _productCategory != null && productSubCategories.isNotEmpty,
                    helper: _productCategory == null
                        ? 'Select product category first'
                        : (productSubCategories.isEmpty ? 'No subcategories' : null),
                    onTap: () async {
                      final v = await pickOne<String>(
                        context,
                        title: 'Select product subcategory',
                        options: productSubCategories,
                        selected: _productSubCategory,
                        labelOf: (s) => s,
                      );
                      if (v != null && v != _productSubCategory) {
                        setState(() {
                          _productSubCategory = v;
                          _products = [];
                        });
                      }
                    },
                  ),
                  PickerField(
                    label: 'Products',
                    text: _products.join(', '),
                    icon: Icons.inventory_2_outlined,
                    enabled: _productCategoryType != null,
                    helper: _productCategoryType == null ? 'Select product category type first' : null,
                    onTap: () async {
                      if (productNames.isEmpty) {
                        showSnack(context, 'No data');
                        return;
                      }
                      final v = await pickMany<String>(
                        context,
                        title: 'Select $_productCategoryType products',
                        options: productNames,
                        selected: _products,
                        labelOf: (s) => s,
                      );
                      if (v != null) setState(() => _products = v);
                    },
                  ),
                ],
                PanelDropdown<String>(
                  key: ValueKey('stage-${statuses.join()}'),
                  label: 'Lead Stage',
                  value: _matchItem(_enums.statuses, _stage),
                  items: statuses,
                  required: true,
                  requiredMessage: 'Please select lead stage',
                  icon: Icons.timeline_rounded,
                  onChanged: (v) => setState(() => _stage = v ?? _stage),
                ),
                InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Lead Status',
                    prefixIcon: const Icon(Icons.toggle_on_outlined, size: 20),
                    suffixIcon: const _InfoTip(
                      'Lead status is automatically Active. It becomes inactive automatically when there are '
                      'no activity within the CRM lead inactivity days limit.',
                    ),
                  ),
                  child: Row(
                    children: [
                      Pill('Active', color: c.success, dense: true),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Inactive if no activity within limit days',
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!widget.isEdit)
                  _DateInput(
                    label: 'Follow-up Date',
                    value: _followUp,
                    format: DateFormat('dd/MM/yyyy hh:mm a'),
                    withTime: true,
                    required: true,
                    hint: 'Select follow-up date & time',
                    icon: Icons.alarm_outlined,
                    firstDate: DateUtils.dateOnly(DateTime.now()),
                    errorText: _followUpError,
                    helper: 'Creates a “Follow-up Call” task automatically',
                    tooltip:
                        'A Follow-up Call task is created automatically for this date and time. It shows in '
                        "Activities and in the lead's Tasks tab.",
                    onChanged: (d) => setState(() => _followUp = d),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _Group(
              children: [
                if (restricted) CrmNote(restriction.message, color: c.danger, icon: Icons.lock_outline),
                TextFormField(
                  controller: _locationUrl,
                  keyboardType: TextInputType.url,
                  readOnly: restricted,
                  onChanged: restricted ? null : _onLocationUrlChanged,
                  decoration: InputDecoration(
                    labelText: 'Location URL',
                    hintText: 'https://maps.google.com/?q=... or https://maps.app.goo.gl/...',
                    helperText: restricted
                        ? '(Paste Google Maps link to auto-fill pincode, address & district)'
                        : '(Paste Google Maps link to auto-fill pincode, address & district, or tap Map to pin the spot)',
                    helperMaxLines: 2,
                    prefixIcon: _autofilling
                        ? const _Spinner()
                        : Icon(Icons.location_on_outlined, size: 20, color: c.action),
                    suffixIcon: restricted ? null : MapPickButton(onPressed: _saving ? null : _pickOnMap),
                  ),
                ),
                TextFormField(
                  controller: _pincode,
                  keyboardType: TextInputType.number,
                  readOnly: restricted,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Pincode *',
                    hintText: 'Enter 6-digit pincode',
                    counterText: '',
                    prefixIcon: _lookup == _Lookup.loading
                        ? const _Spinner()
                        : const Icon(Icons.pin_drop_outlined, size: 20),
                    suffixIcon: const _InfoTip(
                      'Paste the Google Maps location above and the pincode is fetched automatically. '
                      'You can also type it.',
                    ),
                    helperText: _lookupMessage.isEmpty ? null : _lookupMessage,
                    helperMaxLines: 2,
                    helperStyle: AppFonts.panel(
                      size: 11.5,
                      color: switch (_lookup) {
                        _Lookup.found => c.success,
                        _Lookup.error => c.danger,
                        _ => c.textMuted,
                      },
                    ),
                  ),
                  validator: (v) => leadFormPincodeError((v ?? '').trim()),
                ),
                InfoRow('Country', _country),
                InfoRow('State', _state),
                PickerField(
                  label: 'District',
                  text: _district ?? '',
                  icon: Icons.location_city_outlined,
                  required: true,
                  enabled: !restricted,
                  errorText: _districtError,
                  onTap: () async {
                    final v = await pickOne<String>(
                      context,
                      title: 'Select district',
                      options: [
                        if (lockedDistrict.isNotEmpty &&
                            !tamilNaduDistricts.any((d) => d.toLowerCase() == lockedDistrict.toLowerCase()))
                          lockedDistrict,
                        ...tamilNaduDistricts,
                      ],
                      selected: _district,
                      labelOf: (d) => d,
                    );
                    if (v != null) {
                      setState(() {
                        _district = v;
                        _applyRule();
                      });
                    }
                  },
                ),
                PanelTextField(
                  controller: _address,
                  label: 'Address',
                  hint: 'Door no., street, area / landmark',
                  icon: Icons.home_outlined,
                  maxLines: 2,
                  required: true,
                  readOnly: restricted,
                ),
                PickerField(
                  label: 'Assigned Staff',
                  text: assignee?.label ?? _assignedTo ?? '',
                  icon: Icons.support_agent_outlined,
                  required: true,
                  errorText: _staffError,
                  enabled: rule == null,
                  helper: rule != null ? 'Frozen by Lead Assignment Rule (${rule.userName})' : null,
                  onTap: () async {
                    if (staff.isEmpty) {
                      showSnack(context, 'No staff found');
                      return;
                    }
                    final v = await pickOne<LeadStaffChoice>(
                      context,
                      title: 'Assign staff',
                      options: staff,
                      selected: assignee,
                      labelOf: (s) => s.label,
                      subtitleOf: (s) => s.email,
                    );
                    if (v != null) setState(() => _assignedTo = v.value);
                  },
                ),
                if ((_assignedTo ?? '').isNotEmpty && rule == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _assignedTo = null),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('Clear'),
                    ),
                  ),
                PickerField(
                  label: 'Assign Vendor',
                  text: _vendor ?? '',
                  icon: Icons.storefront_outlined,
                  onTap: () async {
                    if (_vendors.isEmpty) {
                      showSnack(context, 'No vendors found');
                      return;
                    }
                    final v = await pickOne<String>(
                      context,
                      title: 'Select vendor',
                      options: _vendors,
                      selected: _vendor,
                      labelOf: (s) => s,
                    );
                    if (v != null) setState(() => _vendor = v);
                  },
                ),
                if (_vendor != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _vendor = null),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('Clear'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _Group(
              children: [
                PanelTextField(
                  controller: _requirement,
                  label: 'Detailed Requirements / Notes',
                  hint: 'Enter customer detailed requirements, material specs, or notes...',
                  maxLines: 3,
                ),
                CrmAdditionalContacts(
                  rows: _contacts,
                  onAdd: () => setState(() => _contacts.add(CrmContactRow())),
                  onRemove: (r) {
                    setState(() => _contacts.remove(r));
                    // Its fields leave the tree with this frame.
                    WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
                  },
                  enabled: !_saving,
                ),
                FilePickField(
                  label: 'Image Upload',
                  imagesOnly: true,
                  picked: const [],
                  existingUrls: [
                    for (final i in _images) str(i, const ['url']),
                  ],
                  onRemoveExisting: (url) => setState(() => _images.removeWhere((i) => i['url'] == url)),
                  onPicked: (files) {
                    if (files.isNotEmpty && !_saving) _addImages(files);
                  },
                ),
                Text(
                  '(Upload site photos, drawings, or business cards)',
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
                if (_uploading > 0)
                  Row(
                    children: [
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Uploading $_uploading image${_uploading > 1 ? 's' : ''}... '
                          'Save is disabled until upload completes.',
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Priority option colours of the web select.
  static Color _priorityColor(String p) => switch (p) {
    'Urgent' => const Color(0xFFEF4444),
    'High' => const Color(0xFFEA580C),
    'Medium' => const Color(0xFFEAB308),
    _ => const Color(0xFF10B981),
  };
}

/// Date (and time) input showing the web's format.
class _DateInput extends StatelessWidget {
  const _DateInput({
    required this.label,
    required this.value,
    required this.format,
    required this.onChanged,
    this.icon = Icons.event_outlined,
    this.required = false,
    this.clearable = true,
    this.withTime = false,
    this.hint,
    this.helper,
    this.errorText,
    this.tooltip,
    this.firstDate,
    this.lastDate,
  });

  final String label;
  final DateTime? value;
  final DateFormat format;
  final ValueChanged<DateTime?> onChanged;
  final IconData icon;
  final bool required;
  final bool clearable;
  final bool withTime;
  final String? hint;
  final String? helper;
  final String? errorText;
  final String? tooltip;
  final DateTime? firstDate;
  final DateTime? lastDate;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final first = firstDate ?? DateTime(now.year - 10);
    final last = lastDate ?? DateTime(now.year + 10);
    var initial = value ?? now;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final date = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
    if (date == null || !context.mounted) return;
    if (!withTime) return onChanged(date);
    final time = await showTimePicker(
      context: context,
      initialTime: value == null ? TimeOfDay.now() : TimeOfDay.fromDateTime(value!),
    );
    if (time == null) return;
    onChanged(DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = value == null ? '' : format.format(value!);
    return InkWell(
      onTap: () => _pick(context),
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        isEmpty: text.isEmpty,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          hintText: hint,
          helperText: helper,
          errorText: errorText,
          errorMaxLines: 2,
          prefixIcon: Icon(icon, size: 20),
          suffixIcon: clearable && value != null
              ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null))
              : (tooltip == null ? null : _InfoTip(tooltip!)),
        ),
        child: Text(text, style: AppFonts.panel(size: 14.5, color: c.textPrimary)),
      ),
    );
  }
}

/// The web's (i) tooltip icon; long-press shows the text.
class _InfoTip extends StatelessWidget {
  const _InfoTip(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: message,
    triggerMode: TooltipTriggerMode.tap,
    showDuration: const Duration(seconds: 5),
    child: Icon(Icons.info_outline_rounded, size: 18, color: context.panel.textMuted),
  );
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(14),
    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
  );
}

/// One block of the form's fields. The web form is a single untitled grid, so
/// the mobile blocks carry no headings of their own.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PanelCard(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
      ],
    ),
  );
}
